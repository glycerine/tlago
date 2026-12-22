import EE.Callbacks

namespace EE.Writer

variable {C A : Type}

inductive Status where
  | unseen | seen | excluded

/-- Successful writer callbacks in mutex acquisition order. The payloads
denote the immutable snapshots at the time of the callbacks. -/
inductive Event (C A : Type) where
  | init (c : C)
  | transition (fromState : C) (a : A) (toState : C) (status : Status)

/-- The actual indexed storage, prior to decoding vertices. -/
structure Table (C A : Type) where
  initial : List UInt64
  states : UInt64 → Option C
  edges : UInt64 → List (A × UInt64)

def empty : Table C A := ⟨[],fun _ => none,fun _ => []⟩

structure Index (C : Type) where
  fp : C → UInt64
  faithful : ∀ {x y}, fp x = fp y → x = y

variable (i : Index C)

def save (t : Table C A) (c : C) (k : UInt64) :=
  if k = i.fp c then some c else t.states k

def record (t : Table C A) : Event C A → Table C A
  | .init c => { t with initial := t.initial ++ [i.fp c], states := save i t c }
  | .transition _ _ _ .excluded => t
  | .transition c a d status =>
    { t with
      states := match status with
        | .unseen => save i t d
        | _ => t.states
      edges := fun k => if k = i.fp c then t.edges k ++ [(a,i.fp d)] else t.edges k }

def records (es : List (Event C A)) := es.foldl (record i) empty

def EdgeEvent (c : C) (a : A) (d : C) (es : List (Event C A)) :=
  Event.transition c a d .unseen ∈ es ∨ Event.transition c a d .seen ∈ es

def Saved (d : C) (es : List (Event C A)) :=
  Event.init d ∈ es ∨ ∃ c a, Event.transition c a d .unseen ∈ es

theorem eq_id {c d : C} : i.fp c = i.fp d ↔ c = d := ⟨i.faithful,congrArg i.fp⟩

@[elab_as_elim] private theorem snocInd {α : Type} {motive : List α → Prop} (xs : List α)
    (nil : motive []) (append_singleton : ∀ l a, motive l → motive (l ++ [a])) : motive xs := by
  suffices ∀ ys, motive (List.reverse ys) by simpa using this xs.reverse
  intro ys
  induction ys with
  | nil => exact nil
  | cons a ys ih => rw [List.reverse_cons]; exact append_singleton _ _ ih

theorem recorded_initial (es : List (Event C A)) (c : C) :
    i.fp c ∈ (records i es).initial ↔ Event.init c ∈ es := by
  induction es using snocInd with
  | nil => simp [records,empty]
  | append_singleton es e ih =>
    cases e with
    | init => simp [records,List.foldl_append,record,eq_id] at ih ⊢; rw [ih]
    | transition _ _ _ status =>
      cases status <;> simpa [records,List.foldl_append,record] using ih

theorem recorded_edge (es : List (Event C A)) (c : C) (a : A) (d : C) :
    (a,i.fp d) ∈ (records i es).edges (i.fp c) ↔ EdgeEvent c a d es := by
  induction es using snocInd with
  | nil => simp [records,empty,EdgeEvent]
  | append_singleton es e ih =>
    have app : records i (es ++ [e]) = record i (records i es) e := by
      simp [records,List.foldl_append]
    rw [app]
    cases e with
    | init => simpa [record,EdgeEvent] using ih
    | transition x b y status =>
      by_cases eq : c = x <;> cases status <;> simp [record,eq_id,EdgeEvent,eq] at ih ⊢ <;> grind

open Classical in
theorem lookup (es : List (Event C A)) (c : C) :
    (records i es).states (i.fp c) = if Saved c es then some c else none := by
  classical
  induction es using snocInd with
  | nil => simp [records,empty,Saved]
  | append_singleton es e ih =>
    have app : records i (es ++ [e]) = record i (records i es) e := by
      simp [records,List.foldl_append]
    rw [app]
    cases e with
    | init => simp [record,save,eq_id,Saved] at ih ⊢; grind
    | transition x a d status =>
      cases status <;> simp [record,save,eq_id,Saved] at ih ⊢ <;> grind

/-- The existing BFS must emit a complete journal. Seen edges need no earlier
snapshot in the journal, only a snapshot by the time all workers join. -/
structure Complete (G : Graph C A) (es : List (Event C A)) : Prop where
  snapshots : ∀ c a d, Event.transition c a d .seen ∈ es → Saved d es
  roots : ∀ c, Event.init c ∈ es ↔ c ∈ G.initial
  edges : ∀ c a d, EdgeEvent c a d es ↔ (a,d) ∈ G.edges c

def decode (t : Table C A) : Graph C A where
  initial := t.initial.filterMap t.states
  edges c := (t.edges (i.fp c)).filterMap fun e => (t.states e.2).map (e.1, ·)

theorem no_missing {es : List (Event C A)} {c} (ok : Saved c es) :
    (records i es).states (i.fp c) = some c := by
  classical
  rw [lookup,ite_eq_left ok]

theorem origin (es : List (Event C A)) (k : UInt64) (c : C)
    (h : (records i es).states k = some c) : k = i.fp c := by
  induction es using snocInd with
  | nil => simp [records,empty] at h
  | append_singleton es e ih =>
    have app : records i (es ++ [e]) = record i (records i es) e := by
      simp [records,List.foldl_append]
    rw [app] at h
    cases e with
    | init => simp [record,save] at h; split at h <;> grind
    | transition _ _ _ status =>
      cases status <;> simp [record,save] at h <;> grind

variable {G : Graph C A} {es : List (Event C A)}

theorem roots (ok : Complete G es) (c : C) :
    c ∈ (decode i (records i es)).initial ↔ c ∈ G.initial := by
  rw [← ok.roots,← recorded_initial i]
  constructor
  · intro mem
    obtain ⟨k,hk,eq⟩ := List.mem_filterMap.mp mem
    exact origin i es k c eq ▸ hk
  · intro h
    exact List.mem_filterMap.mpr ⟨_,h,no_missing i (.inl ((recorded_initial i es c).mp h))⟩

theorem edges (ok : Complete G es) (c : C) (a : A) (d : C) :
    (a,d) ∈ (decode i (records i es)).edges c ↔ (a,d) ∈ G.edges c := by
  rw [← ok.edges,← recorded_edge i]
  constructor
  · intro mem
    obtain ⟨⟨b,k⟩,hk,eq⟩ := List.mem_filterMap.mp mem
    simp only [Option.map_eq_some_iff,Prod.mk.injEq] at eq
    obtain ⟨_,h,rfl,rfl⟩ := eq
    rw [← origin i es k _ h]
    exact hk
  · intro h
    have saved : Saved d es := by
      rcases (recorded_edge i es c a d).mp h with new | seen
      · exact .inr ⟨_,_,new⟩
      · exact ok.snapshots c a d seen
    exact List.mem_filterMap.mpr ⟨_,h,by simp [no_missing i saved]⟩

theorem behavior (ok : Complete G es) (x : Nat → C) :
    Behavior (decode i (records i es)) x ↔ Behavior G x := by
  simp only [Behavior,roots i ok,edges i ok]

theorem valid (ok : Complete G es) (t : Trace C A) :
    t.Valid (decode i (records i es)) ↔ t.Valid G := by
  induction t <;> simp_all only [Trace.Valid,roots i ok,edges i ok]

end EE.Writer
