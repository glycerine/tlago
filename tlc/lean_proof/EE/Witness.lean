import EE.Key

namespace EE

/-- H is the *joint* assignment of all private variables. The semantics is
relational and does not mention queues, sets of candidates, or fingerprints.
The extra h = k in Square follows from the private slots in the subscript. -/
structure Spec (C H : Type) where
  init : C → H → Prop
  next : C → H → C → H → Prop
  inv : C → H → Prop
  same : C → H → C → Prop
  refl : ∀ c h, same c h c

namespace Spec
variable {C H : Type} (s : Spec C H)

def Square (c : C) (h : H) (d : C) (k : H) :=
  s.next c h d k ∨ (h = k ∧ s.same c h d)

/-- Zero or more inserted transitions with the complete concrete state
fixed. Every intermediate state is subject to all boxed predicates. -/
inductive Silent (c : C) (start : H) : H → Prop where
  | stay : Silent c start start
  | more : Silent c start h → s.next c h c k → s.inv c k → Silent c start k

def Start (c : C) (h : H) := ∃ i, s.init c i ∧ s.inv c i ∧ s.Silent c i h

def Move (c : C) (h : H) (d : C) (k : H) :=
  ∃ i, s.Square c h d i ∧ s.inv d i ∧ s.Silent d i k

theorem Silent.valid {c i h} (e : s.Silent c i h) (v : s.inv c i) : s.inv c h := by
  cases e <;> assumption

theorem Start.valid {c h} (a : s.Start c h) : s.inv c h := by
  obtain ⟨_,_,v,e⟩ := a
  exact e.valid s v

theorem Move.valid {c h d k} (a : s.Move c h d k) : s.inv d k := by
  obtain ⟨_,_,v,e⟩ := a
  exact e.valid s v

theorem stutter {c h} (v : s.inv c h) : s.Move c h c h :=
  ⟨h,.inr ⟨rfl,s.refl c h⟩,v,.stay⟩

end Spec

/-- Contract of successful GetInitStatesForPredicate and
GetNextStatesForPredicate calls on pre-bound states. Rows can have duplicates
and arbitrary order. No assumption about refinement or reachability. -/
structure Generator {C H : Type} (s : Spec C H) where
  initial : C → List H
  successors : Bool → C → H → C → List H
  keep : C → H → Bool
  init_exact : ∀ c h, h ∈ initial c ↔ s.init c h
  next_exact : ∀ c h d k, k ∈ successors false c h d ↔ s.next c h d k
  square_exact : ∀ c h d k, k ∈ successors true c h d ↔ s.Square c h d k
  inv_exact : ∀ c h, keep c h = true ↔ s.inv c h

namespace Generator
variable {C H : Type} {s : Spec C H} (g : Generator s) (f : Fingerprint C H)

def start (c : C) := (g.initial c).filter (g.keep c)
def step (stutter : Bool) (c : C) (h : H) (d : C) :=
  (g.successors stutter c h d).filter (g.keep d)

def inner (c : C) : Machine H UInt64 :=
  ⟨f.fp c, fun h => g.step false c h c, fun _ => false⟩

theorem innerCompatible (c : C) : (g.inner f c).Compatible where
  bad := by intros; rfl
  next := by
    intro x y e _ z hz
    have eq : x = y := (f.faithful e).2
    subst y
    exact ⟨z,hz,rfl⟩

variable [Small H]

def closes (c : C) (xs : List H) :
    {ys // (g.inner f c).Exec [] [] xs (.ok ys)} := by
  let b : (g.inner f c).Bound := ⟨Small.all.map (f.fp c),
    fun x => List.mem_map_of_mem (Small.covers x)⟩
  obtain ⟨r,e⟩ := (g.inner f c).execute b [] [] xs (by simp)
  cases r with
  | ok l => exact ⟨l,e⟩
  | fail =>
    exfalso
    obtain ⟨_,absurd⟩ := (e.correct (g.innerCompatible f c)).mpr (fun _ _ => rfl)
    contradiction

/-- Unique output of the terminating FIFO loop. The accumulated list
is exactly the growing slice processed by the index i in graph.search. -/
def close (c : C) (xs : List H) := (g.closes f c xs).val

theorem close_exec (c : C) (xs : List H) :
    (g.inner f c).Exec [] [] xs (.ok (g.close f c xs)) :=
  (g.closes f c xs).property

theorem close_exact {c : C} {xs : List H} {k : H} :
    k ∈ g.close f c xs ↔ ∃ i ∈ xs, s.Silent c i k := by
  have e := g.close_exec f c xs
  have exactReach : k ∈ g.close f c xs ↔ (g.inner f c).Reach xs k := by
    constructor
    · have sound : ∀ h ∈ g.close f c xs, (g.inner f c).Reach xs h ∧
          (g.inner f c).bad h = false := e.sound (by simp) (fun _ h => .root h)
      exact fun hk => (sound k hk).1
    · intro hk
      obtain ⟨y,hy,eq,_⟩ := e.complete (g.innerCompatible f c) k hk
      exact (f.faithful eq).2 ▸ hy
  rw [exactReach]
  clear exactReach
  constructor
  · intro hk
    induction hk with
    | root h => exact ⟨_,h,.stay⟩
    | edge _ h ih =>
      obtain ⟨i,hi,r⟩ := ih
      obtain ⟨a,b⟩ := List.mem_filter.mp h
      exact ⟨i,hi,.more r ((g.next_exact ..).mp a) ((g.inv_exact ..).mp b)⟩
  · rintro ⟨i,hi,e'⟩
    induction e' with
    | stay => exact .root hi
    | more _ a b ih =>
      exact .edge ih (List.mem_filter.mpr ⟨(g.next_exact ..).mpr a,(g.inv_exact ..).mpr b⟩)

/-- The Go early empty-set check can precede silent closure. -/
theorem close_empty {c : C} {xs : List H} : g.close f c xs = [] ↔ xs = [] := by
  rw [List.eq_nil_iff_forall_not_mem, List.eq_nil_iff_forall_not_mem]
  constructor
  · exact fun h i hi => h i ((g.close_exact f).mpr ⟨i,hi,.stay⟩)
  · intro h i hi
    obtain ⟨j,hj,_⟩ := (g.close_exact f).mp hi
    exact h j hj

def seed (c : C) := g.close f c (g.start c)
def advance (c : C) (xs : List H) (d : C) :=
  g.close f d (xs.flatMap fun h => g.step true c h d)

theorem seed_exact {c h} : h ∈ g.seed f c ↔ s.Start c h := by
  simp only [seed, close_exact, start, List.mem_filter, g.init_exact, g.inv_exact, Spec.Start,
    and_assoc]

theorem advance_exact {c xs d k} :
    k ∈ g.advance f c xs d ↔ ∃ h ∈ xs, s.Move c h d k := by
  simp only [advance,close_exact,List.mem_flatMap,step,List.mem_filter,
    g.square_exact,g.inv_exact,Spec.Move]
  constructor
  · rintro ⟨i,⟨h,hh,a,b⟩,r⟩
    exact ⟨h,hh,i,a,b,r⟩
  · rintro ⟨h,hh,i,a,b,r⟩
    exact ⟨i,⟨h,hh,a,b⟩,r⟩

end Generator
end EE
