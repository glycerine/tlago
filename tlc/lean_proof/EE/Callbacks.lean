import EE.Compiler

namespace EE

variable {C H V A : Type} {src : Source C H V}

/-- Boundary with the existing TLC evaluator. Only ordinary Init, plain
Next, and evaluation of a *fully bound* subscript are primitives here.
In particular, the generator contract for [Next]_vars is derived below. -/
structure Calls (v : Compiled src) where
  initial : C → List H
  next : C → H → C → List H
  unchanged : C → H → C → Bool
  init_ok : ∀ c h, h ∈ initial c ↔ ∀ p ∈ src.body.decompose.inits, p c h = true
  next_ok : ∀ c h d k, k ∈ next c h d ↔ v.box.next c h d k
  unchanged_ok : ∀ c h d, unchanged c h d = true ↔ v.box.Unchanged src.layout c h d h

namespace Calls
variable {v : Compiled src} (a : Calls v)

/-- First enumerate Next with private slots unbound. Only on real graph
edges append the unique stuttering candidate if its equality check succeeds. -/
def generate (allow : Bool) (c : C) (h : H) (d : C) :=
  a.next c h d ++ if allow && a.unchanged c h d then [h] else []

theorem generate_square (c h d k) :
    k ∈ a.generate true c h d ↔ v.box.next c h d k ∨ v.box.Unchanged src.layout c h d k := by
  rw [v.box.unique_stutter src.layout v.covers]
  simp only [generate,List.mem_append,a.next_ok,Bool.true_and,← a.unchanged_ok]
  split <;> simp_all <;> grind

def generator : Generator v.spec where
  initial := a.initial
  successors := a.generate
  keep c h := src.body.decompose.invs.all (fun p => p c h)
  init_exact := a.init_ok
  next_exact := by simp [generate,a.next_ok,Compiled.spec]
  square_exact := fun c h d k => (a.generate_square c h d k).trans (v.square c h d k).symm
  inv_exact := by simp [Compiled.spec]

/-- The main theorem for one compiled property, including the repaired
stuttering branch and the original formula's semantics. -/
theorem correct [Small H] {G : Graph C A} {f : Fingerprint C H} {r}
    (e : a.generator.Search f G r) :
    (∃ l, r = .ok l) ↔ ∀ x, Behavior G x → ∃ b, src.body.Holds src.layout x b := by
  simp only [v.semantics]
  exact search_iff_hiding e

end Calls

/-- Errors are a third outcome. A generator callback on a partial assignment
cannot be treated as an empty witness set, even if the invariant rejects it. -/
inductive Fault where
  | incomplete | evaluation | cancelled | missingState | unsupported | writer
  deriving DecidableEq

def accept (keep : H → Bool) : List (Option H) → Except Fault (List H)
  | [] => .ok []
  | none :: _ => .error .incomplete
  | some h :: rest => do
    let tail ← accept keep rest
    return if keep h then h :: tail else tail

theorem accept_total (keep : H → Bool) (xs : List H) :
    accept keep (xs.map some) = .ok (xs.filter keep) := by
  induction xs with
  | nil => rfl
  | cons h xs ih =>
    simp only [List.map_cons,accept,ih,List.filter_cons]
    rfl

theorem accept_partial (keep : H → Bool) (xs : List (Option H)) (h : none ∈ xs) :
    accept keep xs = .error .incomplete := by
  induction xs with
  | nil => contradiction
  | cons a xs ih =>
    cases a with
    | none => rfl
    | some =>
      simp at h
      rw [accept,ih h]
      rfl

end EE
