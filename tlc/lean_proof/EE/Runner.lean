import EE.Writer
import EE.Stream

namespace EE.Runner

variable {C A : Type}

/-- Each property has its own tuple domain, slot layout and semantic context. -/
structure Property (C : Type) where
  name : String
  H : Type
  V : Type
  src : Source C H V

def Property.Holds (p : Property C) (G : Graph C A) :=
  ∀ x, Behavior G x → ∃ c : Clock, ∃ z y, c.Projects x z ∧ p.src.body.On p.src.layout z y

/-- Non-implications and malformed implications have no candidate.
The right hand side must have a leading temporal existential. -/
inductive Statement (C : Type) where
  | other
  | implication (lhs : String) (arity : Nat) (rhs : Option (Property C))

def selectTheorem (spec : String) : Statement C → Option (Property C)
  | .implication lhs 0 rhs => if spec != "" && lhs == spec then rhs else none
  | _ => none

theorem selected_iff (spec : String) (s : Statement C) (p : Property C) :
    selectTheorem spec s = some p ↔
    spec ≠ "" ∧ s = .implication spec 0 (some p) := by
  cases s with
  | other => simp [selectTheorem]
  | implication lhs arity rhs =>
    cases arity <;> simp [selectTheorem] <;> grind

/-- A denotes the action together with its name in the ordinary temporal pass. -/
structure Config (C A : Type) where
  spec : String
  theorems : List (Statement C)
  properties : List (Sum A (Property C))
  writer : Option Nat

def selected (cfg : Config C A) :=
  cfg.theorems.filterMap (selectTheorem cfg.spec) ++ cfg.properties.filterMap Sum.getRight?

def ordinary (cfg : Config C A) := cfg.properties.filterMap Sum.getLeft?

structure Mode where
  simulate : Bool
  dfid : Bool
  checkpoint : Bool
  stopAfter : Bool
  timeBound : Bool
  debugger : Bool
  probabilistic : Bool
  symmetry : Bool
  view : Bool
  temporals : Bool
  hasActions : Bool

def allowed (m : Mode) :=
  !(m.simulate || m.dfid || m.checkpoint || m.stopAfter || m.timeBound ||
    m.debugger || m.probabilistic || m.symmetry || m.view || m.temporals) && m.hasActions

def Supported (p : Property C) := ∃ v, compile p.src = some v

inductive Setup (C A : Type) where
  | bypass (original : Config C A)
  | reject
  | install (saved : Config C A) (retained : List A) (checks : List (Property C))

noncomputable def prepare (flag : Bool) (m : Mode) (cfg : Config C A) : Setup C A := by
  classical
  exact if flag then
    if allowed m ∧ selected cfg ≠ [] ∧ ∀ p ∈ selected cfg, Supported p then
      .install cfg (ordinary cfg) (selected cfg)
    else .reject
  else .bypass cfg

theorem disabled (m : Mode) (cfg : Config C A) : prepare false m cfg = .bypass cfg := rfl

def restored (original : Config C A) : Setup C A → Config C A
  | .reject => original
  | .bypass cfg | .install cfg _ _ => cfg

theorem restore (flag : Bool) (m : Mode) (cfg : Config C A) :
    restored cfg (prepare flag m cfg) = cfg := by
  unfold prepare
  split
  · split <;> rfl
  · rfl

theorem installed (m : Mode) (cfg : Config C A) (saved kept ps) :
    prepare true m cfg = .install saved kept ps ↔
      allowed m ∧ selected cfg ≠ [] ∧ (∀ p ∈ selected cfg, Supported p) ∧
      cfg = saved ∧ ordinary cfg = kept ∧ selected cfg = ps := by
  simp only [prepare,ite_true]
  split <;> simp_all <;> grind

/-- The evaluator and the fingerprint function are supplied separately for
each successfully compiled property. -/
structure Ready (C : Type) where
  p : Property C
  small : Small p.H
  f : Fingerprint C p.H
  plan : Compiled p.src
  compiled : compile p.src = some plan
  calls : Calls plan

def Search (j : Ready C) (G : Graph C A) (r : Result (Node C j.p.H A)) :=
  letI := j.small
  j.calls.generator.Search j.f G r

inductive Report (C A : Type) where
  | success
  | violation (name : String) (trace : Trace C A)

inductive Checks (G : Graph C A) : List (Ready C) → Report C A → Prop where
  | done : Checks G [] .success
  | pass {j js out visited} : Search j G (.ok visited) → Checks G js out → Checks G (j :: js) out
  | fail {j js n} : Search j G (.fail n) → Checks G (j :: js) (.violation j.p.name n.trace)

def check [Small C] (G : Graph C A) (jobs : List (Ready C)) :
    {r // Checks G jobs r} := by
  cases jobs with
  | nil => exact ⟨_,.done⟩
  | cons j js =>
    letI := j.small
    obtain ⟨r,h⟩ := j.calls.generator.search j.f G
    cases r with
    | ok =>
      obtain ⟨_,rest⟩ := check G js
      exact ⟨_,.pass h rest⟩
    | fail => exact ⟨_,.fail h⟩

theorem single {G : Graph C A} {j : Ready C} {r} (e : Search j G r) :
    (∃ l, r = .ok l) ↔ j.p.Holds G := by
  letI := j.small
  simpa only [Property.Holds,j.plan.stream] using j.calls.correct e

theorem success_iff {G : Graph C A} {jobs out} (e : Checks G jobs out) :
    out = .success ↔ ∀ p ∈ jobs.map Ready.p, p.Holds G := by
  induction e with
  | done => simp
  | pass h _ ih =>
    have ok := (single h).mp ⟨_,rfl⟩
    simp [ok,ih]
  | fail h =>
    have bad := single h
    simp at bad
    simp [bad]

/-- The first unsuccessful property has a genuine finite counterexample.
A singleton is an initial violation. A longer spine is an action violation. -/
theorem first_failure {G : Graph C A} {jobs name t}
    (e : Checks G jobs (.violation name t)) :
    ∃ before j after, jobs = before ++ j :: after ∧
      (∀ k ∈ before, k.p.Holds G) ∧ j.p.name = name ∧
      t.Valid G ∧ (¬ ∃ h, t.Matches j.plan.spec h) ∧ t.backwards.reverse = t.forwards := by
  generalize eq : Report.violation name t = out at e
  induction e with
  | done => contradiction
  | @pass j js out _ h _ ih =>
    obtain ⟨before,k,after,rfl,good,bad⟩ := ih eq
    exact ⟨j :: before,k,after,rfl,by simp [(single h).mp ⟨_,rfl⟩]; exact good,bad⟩
  | @fail j js n h =>
    cases eq
    letI := j.small
    exact ⟨[],j,js,rfl,by simp,rfl,j.calls.generator.counterexample j.f G h⟩

/-- After successful BFS and ordinary liveness checks, the refinement phase
succeeds exactly for temporal hiding of every selected source formula. -/
theorem correct {P : Type} {G : Graph C A} {es} (i : Writer.Index C) (journal : Writer.Complete G es)
    {cfg saved : Config C P} {m kept} {jobs : List (Ready C)} {out}
    (setup : prepare true m cfg = .install saved kept (jobs.map Ready.p))
    (run : Checks (Writer.decode i (Writer.records i es)) jobs out) :
    out = .success ↔ ∀ p ∈ selected cfg, p.Holds G := by
  have chosen := ((installed ..).mp setup).2.2.2.2.2
  simp only [success_iff run,chosen,Property.Holds,Writer.behavior i journal]

/-- Executable search over the graph built by the writer, with no fuel
parameter. The finite-domain bounds are used only to prove termination. -/
def run [Small C] (i : Writer.Index C) (es : List (Writer.Event C A)) (jobs : List (Ready C)) :=
  (check (Writer.decode i (Writer.records i es)) jobs).val

theorem run_correct [Small C] {P : Type} {G : Graph C A} {es}
    (i : Writer.Index C) (journal : Writer.Complete G es)
    {cfg saved : Config C P} {m kept} {jobs : List (Ready C)}
    (setup : prepare true m cfg = .install saved kept (jobs.map Ready.p)) :
    run i es jobs = .success ↔ ∀ p ∈ selected cfg, p.Holds G :=
  correct i journal setup (check _ jobs).property

theorem run_failure [Small C] {G : Graph C A} {es} (i : Writer.Index C)
    (journal : Writer.Complete G es) {jobs : List (Ready C)} {name t}
    (failure : run i es jobs = .violation name t) :
    ∃ before j after, jobs = before ++ j :: after ∧
      (∀ k ∈ before, k.p.Holds G) ∧ j.p.name = name ∧
      t.Valid G ∧ (¬ ∃ h, t.Matches j.plan.spec h) ∧ t.backwards.reverse = t.forwards := by
  have h : Checks (Writer.decode i (Writer.records i es)) jobs (run i es jobs) :=
    (check _ jobs).property
  rw [failure] at h
  simpa only [Property.Holds,Writer.behavior i journal,Writer.valid i journal] using first_failure h

end EE.Runner
