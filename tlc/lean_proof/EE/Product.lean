import EE.Antichain

namespace EE.Cycles
open Fairness Profile

/-- Input to the fair-cycle phase, after safety and silent closure.
V indexes reachable (concrete state, witness set) pairs. H names hidden
assignments. Each 'post' edge includes the optional hidden tail.
The two bit domains need not have the same size. -/
structure Product (V I H B : Type) where
  edge : Paths V I
  post : V → V → Paths H B
  rank : V → Nat
  impl : Bits I
  abs : Bits B
  /-- No freshly invented hidden source. Every member of the destination
  set was generated from the source set, for every incoming edge. -/
  chain : ∀ {a b c u t x y h k e f}, edge a b u t → edge b c x y →
    post b c h k e f → ∃ z g l, post a b z h g l

namespace Product
variable {V I H B : Type} (g : Product V I H B)

def steps (v : Nat → V) : Steps H B := fun j => g.post (v j) (v (j+1))

def legal (r : Run V I) := ∀ i, follows (fun _ => g.edge) r i

def refines := ∀ r, g.legal r → fair g.impl r.m → live (g.steps r.v) g.abs

theorem linkedSteps {r} (h : g.legal r) : linked (g.steps r.v) :=
  fun i _ _ _ _ e => g.chain (h i) (h (i+1)) e

def allowed (a b : V) :=
  g.rank a ≤ g.rank b ∧ same (summarize g.edge) a b

/-- Nonempty path with every vertex in the start SCC and no smaller
vertex. The exact relation is a ghost value; Go keeps its summary. -/
def path (a z : V) (m : Mark I) (p : Paths H B) :=
  ∃ (r : Run V I) (n : Nat), 0 < n ∧ valid (fun _ => g.edge) r 0 n ∧
    r.v 0 = a ∧ r.v n = z ∧ (∀ i ≤ n, g.allowed a (r.v i)) ∧
    accum r.m 0 n = m ∧ span (g.steps r.v) 0 n = p

variable [Small H] [Small B]

def fails := ∃ a m p, g.path a a m p ∧ accepts g.impl m ∧ ¬check g.abs (summarize p)

/-- Repeat a rejected path. A fair hidden run would compress to a fair
run of its single profile, contradicting the component test. -/
theorem repeat_bad (bad : g.fails) : ¬g.refines := by
  rintro ref
  obtain ⟨a,m,p,⟨r,n,pos,v,st,fin,_,rfl,rfl⟩,fairLoop,no⟩ := bad
  obtain ⟨z,ok,eq⟩ := repeat_run pos v (fin.trans st.symm)
  have full := ref z ok (repeat_fair (r := r) pos (fun i j d => (eq i j d).2) fairLoop)
  have align (i j) (l : j ≤ n) : z.v (i*n+j) = r.v j := by
    by_cases d : j < n
    · exact (eq i j d).1
    · rw [show j=n by omega,← Nat.succ_mul,← Nat.add_zero ((i+1)*n),
        (eq (i+1) 0 pos).1,fin,st]
  have block (i) : span (g.steps z.v) (i*n) ((i+1)*n) = span (g.steps r.v) 0 n := by
    rw [Nat.succ_mul,← span_shift]
    apply span_congr
    intro j _ l
    simp only [steps,Nat.add_assoc,align i j (Nat.le_of_lt l),align i (j+1) l]
  apply no
  apply check_exact.mpr
  have compressed := (blocking (g.steps z.v) g.abs (multiples pos)).mp (by simpa using full)
  simpa only [block] using compressed

/-- No omega-regularity assumption. Thin the offending infinite walk at
its lowest recurrent vertex until the exact interval colors agree.
A successful check on one interval would give a run across all intervals,
which can be extended backward through the finite stem. -/
theorem find_bad [Small V] [Small I] (no : ¬g.refines) : g.fails := by
  simp only [refines,Classical.not_forall] at no
  obtain ⟨r,h,f,fail⟩ := no
  obtain ⟨a,recurs,t,bottomAt⟩ := bottom g.rank r.v
  have many : Often (fun i => r.v i = a ∧ t ≤ i) := by
    intro k
    obtain ⟨j,hj,e⟩ := recurs (max t k)
    exact ⟨j,by omega,e,by omega⟩
  obtain ⟨c,rise,mem,⟨m,p⟩,color⟩ := homogeneous
    (fun i j => (accum r.m i j,span (g.steps r.v) i j)) _ many
  have impl (i) : accum r.m (c i) (c (i+1)) = m := congrArg Prod.fst (color i)
  have abs (i) : span (g.steps r.v) (c i) (c (i+1)) = p := congrArg Prod.snd (color i)
  refine ⟨a,m,p,?_,?_,?_⟩
  · let n := c 1 - c 0
    have lt : c 0 < c 1 := rise 0
    have last : c 0 + n = c 1 := by unfold n; omega
    let q : Run V I := ⟨fun i => r.v (c 0+i),fun i => r.m (c 0+i)⟩
    have v : valid (fun _ => g.edge) q 0 n := fun i _ _ => h (c 0+i)
    have start : q.v 0 = a := (mem 0).1
    have finish : q.v n = a := by simpa only [q,last] using (mem 1).1
    refine ⟨q,n,by unfold n; omega,v,start,finish,?_,?_,?_⟩
    · intro i l
      have fwd := projReach v (Sub.refl _) (Nat.zero_le i) l
      have back := projReach v (Sub.refl _) l (Nat.le_refl n)
      rw [start] at fwd
      rw [finish] at back
      exact ⟨bottomAt (c 0+i) (Nat.le_trans (mem 0).2 (Nat.le_add_right _ _)),fwd,back⟩
    · have e : accum q.m 0 n = accum r.m (c 0) (c 1) := by
        apply Prod.ext <;> funext b <;> apply propext <;> simp only [accum,q] <;>
          constructor <;> rintro ⟨j,l,u,e⟩
        all_goals
          first
          | exact ⟨c 0+j,by omega,by omega,e⟩
          | refine ⟨j-c 0,by omega,by omega,?_⟩; rwa [Nat.add_sub_cancel' l]
      exact e.trans (impl 0)
    · exact (span_shift (g.steps r.v) (c 0) n).trans (by rw [last]; exact abs 0)
  · have ff := (blockFair rise _ _).mp f
    simp only [impl] at ff
    exact fair_const.mp ff
  · intro ok
    apply fail
    apply rewind (g.linkedSteps h) (i := c 0)
    apply (blocking _ _ rise).mpr
    simpa only [abs] using check_exact.mp ok

end Product
end EE.Cycles
