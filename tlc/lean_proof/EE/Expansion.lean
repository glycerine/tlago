import EE.Stream
import EE.ProfileSearch

namespace EE.Cycles
open Fairness Profile

variable {V I H B : Type}

def block (d silent : Paths H B) (n : Nat) : Paths H B :=
  concat d (span (fun _ => silent) 0 n)

/-- One actual transition followed by an arbitrary finite hidden tail. -/
def move (d silent : Paths H B) : Paths H B :=
  fun a b u t => ∃ n, block d silent n a b u t

/-- The graph supplied by the successful safety phase. An edge always
includes its true enabledness and action events. The source and destination
sets are the reachable joint assignments at the corresponding prefixes. -/
structure Input (V I H B : Type) where
  edge : Paths V I
  direct : V → V → Paths H B
  member : V → H → Prop
  rank : V → Nat
  impl : Bits I
  abs : Bits B
  src : ∀ {a b x y u t}, direct a b x y u t → member a x
  dst : ∀ {a b x y u t}, direct a b x y u t → member b y
  covered : ∀ {a b u t}, edge a b u t → ∀ y, member b y →
    ∃ x e f, move (direct a b) (direct b b) x y e f

namespace Input
variable (g : Input V I H B)

def product : Product V I H B where
  edge := g.edge
  rank := g.rank
  impl := g.impl
  abs := g.abs
  post a b := move (g.direct a b) (g.direct b b)
  chain := by
    rintro a b c u t x y h k e f ab _ ⟨_,_,_,_,_,_,step,_⟩
    exact g.covered ab h (g.src step)

/-- At the first position of each block take the concrete step.
All subsequent positions keep its destination fixed. -/
def expand (v : Nat → V) (c : Clock) : Steps H B :=
  fun j =>
    let i := c.index j
    if j = c.cut i then g.direct (v i) (v (i+1))
    else g.direct (v (i+1)) (v (i+1))

/-- Independent stream semantics. The hidden run is evaluated at every
step of the expansion, including the inserted steps. -/
def holds :=
  ∀ r : Run V I, (∀ j, follows (fun _ => g.edge) r j) → fair g.impl r.m →
    ∃ c : Clock, live (g.expand r.v c) g.abs

theorem interval (v : Nat → V) (c : Clock) (i) :
    span (g.expand v c) (c.cut i) (c.cut (i+1)) =
    block (g.direct (v i) (v (i+1))) (g.direct (v (i+1)) (v (i+1)))
      (c.cut (i+1) - (c.cut i + 1)) := by
  have pos := c.progress i
  rw [span_split _ (Nat.le_succ _) pos,span_one,block]
  have start : c.index (c.cut i) = i := c.index_eq ⟨Nat.le_refl _,pos⟩
  have first : g.expand v c (c.cut i) = g.direct (v i) (v (i+1)) := by
    simp [expand,start]
  rw [first]
  congr 1
  have eq : span (g.expand v c) (c.cut i + 1) (c.cut (i+1)) =
      span (fun _ => g.direct (v (i+1)) (v (i+1))) (c.cut i + 1) (c.cut (i+1)) := by
    apply span_congr
    intro j l u
    have e : c.index j = i := c.index_eq ⟨by omega,u⟩
    simp [expand,e,show j ≠ c.cut i by omega]
  rw [eq]
  exact (by simpa only [Nat.add_sub_cancel' pos] using
    (span_shift (fun _ => g.direct (v (i+1)) (v (i+1))) (c.cut i+1)
      (c.cut (i+1) - (c.cut i+1))).symm)

theorem perRun (r : Run V I) :
    live (g.product.steps r.v) g.abs ↔ ∃ c : Clock, live (g.expand r.v c) g.abs := by
  constructor
  · intro ref
    obtain ⟨z,v,ok⟩ := ref
    have step (i) : ∃ n, block (g.direct (r.v i) (r.v (i+1)))
        (g.direct (r.v (i+1)) (r.v (i+1))) n (z.v i) (z.v (i+1))
        (z.m i).1 (z.m i).2 := v i (Nat.zero_le _)
    let cut := Nat.rec (motive := fun _ => Nat) 0 (fun i j => j+1+(step i).choose)
    have rise : Rising cut := fun i => Nat.le_add_right (cut i+1) _
    let c : Clock := ⟨cut,rfl,rise⟩
    refine ⟨c,(blocking _ _ rise).mpr ⟨z,?_,ok⟩⟩
    intro i _
    change span _ (c.cut i) (c.cut (i+1)) _ _ _ _
    rw [g.interval]
    have len : c.cut (i+1) - (c.cut i + 1) = (step i).choose :=
      Nat.add_sub_cancel_left _ _
    rw [len]
    exact (step i).choose_spec
  · intro ref
    obtain ⟨c,run⟩ := ref
    obtain ⟨z,v,ok⟩ := (blocking (g.expand r.v c) g.abs (show Rising c.cut from c.progress)).mp
      (by rwa [c.zero])
    refine ⟨z,?_,ok⟩
    intro i le
    have e := v i le
    simp only [follows] at e
    rw [g.interval] at e
    exact ⟨_,e⟩

theorem semantics : g.product.refines ↔ g.holds :=
  ⟨fun h r v f => (g.perRun r).mp (h r v f),fun h r v f => (g.perRun r).mpr (h r v f)⟩

theorem complete [Small V] [Small I] [Small H] [Small B] :
    g.product.rejected = false ↔ g.holds :=
  g.product.complete.trans g.semantics

end Input
end EE.Cycles
