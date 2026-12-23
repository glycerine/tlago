import EE.Initial

namespace EE.Cycles
open Fairness Profile
open scoped Classical

variable {V I H B : Type}

/-- ENABLED and the nonstuttering taken predicate, before bit encoding.
The domains of the two sides can be different. -/
structure Actions (X B : Type) where
  enabled : X → B → Prop
  taken : X → X → B → Prop
  irreflexive : ∀ x b, ¬taken x x b

namespace Actions
variable {X : Type} (a : Actions X B) (w : Bits B)

def mark (x y : X) : Mark B :=
  (fun b => ¬w b ∧ a.enabled x b,
   fun b => (w b ∧ ¬a.enabled x b) ∨ a.taken x y b)

def satisfies (x y : Nat → X) :=
  ∀ b, Obligation (if w b then false else true)
    (fun i => a.enabled (x i) b) (fun i => a.taken (x i) (y i) b)

theorem disj (p q : Nat → Prop) :
    Often (fun i => p i ∨ q i) ↔ Often p ∨ Often q := by
  constructor
  · intro h
    by_cases l : Often p
    · exact .inl l
    simp only [Often,Classical.not_forall,not_exists,not_and] at l
    obtain ⟨t,no⟩ := l
    right
    intro k
    obtain ⟨j,le,r⟩ := h (max k t)
    exact ⟨j,by omega,r.resolve_left (no _ (by omega))⟩
  · rintro (l|r) k
    · obtain ⟨j,u,h⟩ := l k; exact ⟨j,u,.inl h⟩
    · obtain ⟨j,u,h⟩ := r k; exact ⟨j,u,.inr h⟩

theorem encoding (x y : Nat → X) :
    fair w (fun i => a.mark w (x i) (y i)) ↔ a.satisfies w x y := by
  apply forall_congr'
  intro b
  by_cases h : w b <;> simp [mark,h,Obligation,disj]

end Actions

/-- Evaluation contract at the interface with TLC. Only the directly
generated transitions are labeled here, before any profile construction. -/
structure Model (g : Input V I H B) where
  initial : V → Prop
  reached : g.accessible initial
  concrete : Actions V I
  abstract : Actions (V × H) B
  concreteMark : ∀ {a b u t}, g.edge a b u t → (u,t) = concrete.mark g.impl a b
  abstractMark : ∀ {a b x y u t}, g.direct a b x y u t →
    (u,t) = abstract.mark g.abs (a,x) (b,y)
  idle : ∀ {a x}, g.member a x → ∃ u t, g.direct a a x x u t

namespace Model
variable {g : Input V I H B} (m : Model g)

def events : Events g where
  idle a x := m.abstract.mark g.abs (a,x) (a,x)
  stutter := by
    intro a x h
    obtain ⟨u,t,f⟩ := m.idle h
    rw [← m.abstractMark f]
    exact f
  enable := by
    intro a b x y u t h
    exact congrArg Prod.fst (m.abstractMark h).symm
  disabled := by
    intro a b x y u t h i hit
    have eq : t = (m.abstract.mark g.abs (a,x) (b,y)).2 :=
      congrArg Prod.snd (m.abstractMark h)
    rw [eq]
    exact .inl (hit.resolve_right (m.abstract.irreflexive _ _))

/-- Source and destination of each expanded transition. -/
noncomputable def endpoints (v : Nat → V) (c : Clock) (j : Nat) : V × V :=
  let i := c.index j
  (if j = c.cut i then v i else v (i+1), v (i+1))

noncomputable def src (v : Nat → V) (c : Clock) (y : Nat → H) (j : Nat) :=
  ((endpoints v c j).1,y j)
noncomputable def dst (v : Nat → V) (c : Clock) (y : Nat → H) (j : Nat) :=
  ((endpoints v c j).2,y (j+1))

theorem continuous (v : Nat → V) (c : Clock) (y : Nat → H) (j : Nat) :
    dst v c y j = src v c y (j+1) := by
  obtain ⟨i,l,h⟩ := c.locate j
  have idx : c.index j = i := c.index_eq ⟨l,h⟩
  by_cases last : j+1 = c.cut (i+1)
  · have next : c.index (j+1) = i+1 := c.index_eq ⟨by omega,by have := c.progress (i+1);omega⟩
    simp only [src,dst,endpoints,idx,next,ite_eq_left last]
  · have next : c.index (j+1) = i := c.index_eq ⟨by omega,by omega⟩
    simp only [src,dst,endpoints,idx,next,ite_eq_right (show j+1 ≠ c.cut i by omega)]

/-- A single stream of joint assignments. Fairness and action legality
are checked on this same stream, including every hidden-only step. -/
def witness (v : Nat → V) :=
  ∃ (c : Clock) (y : Nat → H),
    (∀ j, ∃ u t, g.expand v c j (y j) (y (j+1)) u t) ∧
    m.abstract.satisfies g.abs (src v c y) (fun j => src v c y (j+1))

def refinement :=
  ∀ v : Nat → V, m.initial (v 0) →
    (∀ i, ∃ u t, g.edge (v i) (v (i+1)) u t) →
    m.concrete.satisfies g.impl v (fun i => v (i+1)) → m.witness v

theorem expanded_mark {v c j y u t}
    (h : g.expand v c j (y j) (y (j+1)) u t) :
    (u,t) = m.abstract.mark g.abs (src v c y j) (src v c y (j+1)) := by
  rw [← continuous]
  simp only [src,dst,endpoints]
  simp only [Input.expand] at h
  split at h
  · rename_i test; rw [ite_eq_left test]; exact m.abstractMark h
  · rename_i test; rw [ite_eq_right test]; exact m.abstractMark h

theorem witness_iff (v) :
    m.witness v ↔ ∃ c : Clock, live (g.expand v c) g.abs := by
  constructor
  · rintro ⟨c,y,path,f⟩
    let marks j := m.abstract.mark g.abs (src v c y j) (src v c y (j+1))
    refine ⟨c,⟨y,marks⟩,?_,(m.abstract.encoding _ _ _).mpr f⟩
    intro j _
    obtain ⟨u,t,h⟩ := path j
    change g.expand v c j (y j) (y (j+1)) (marks j).1 (marks j).2
    rw [show marks j = (u,t) from (m.expanded_mark (y := y) h).symm]
    exact h
  · rintro ⟨c,r,path,f⟩
    refine ⟨c,r.v,fun i => ⟨_,_,path i (Nat.zero_le _)⟩,?_⟩
    apply (m.abstract.encoding _ _ _).mp
    have eq (i) : r.m i =
        m.abstract.mark g.abs (src v c r.v i) (src v c r.v (i+1)) :=
      m.expanded_mark (y := r.v) (path i (Nat.zero_le _))
    simpa only [← eq] using f

theorem semantic : g.holds ↔ m.refinement := by
  rw [g.starts m.reached]
  constructor
  · intro h v init path f
    apply (m.witness_iff v).mpr
    apply h ⟨v,fun i => m.concrete.mark g.impl (v i) (v (i+1))⟩ init _
      ((m.concrete.encoding _ _ _).mpr f)
    intro i
    obtain ⟨u,t,l⟩ := path i
    simp only [follows,Input.product,← m.concreteMark l]
    exact l
  · intro h r init path f
    apply (m.witness_iff _).mp
    apply h r.v init (fun i => ⟨_,_,path i⟩)
    apply (m.concrete.encoding _ _ _).mp
    have eq (i) : r.m i = m.concrete.mark g.impl (r.v i) (r.v (i+1)) :=
      m.concreteMark (path i)
    simpa only [← eq] using f

def singleton (pick : V → H) (mem : ∀ a, g.member a (pick a))
    (sole : ∀ a x, g.member a x → x = pick a) : Unique m.events where
  value := pick
  mark a b := m.abstract.mark g.abs (a,pick a) (b,pick b)
  sole := fun {a x} => sole a x
  existsStep := by
    intro a b u t h
    obtain ⟨x,_,_,_,y,_,_,_,_,f,_⟩ := g.covered h _ (mem b)
    have l := sole a x (g.src f)
    have r := sole b y (g.dst f)
    subst x y
    rw [← m.abstractMark f]
    exact f
  exactMark := by
    intro a b x y u t f
    rw [m.abstractMark f,sole a x (g.src f),sole b y (g.dst f)]

variable [Small V] [Small I] [Small H] [Small B]

/-- A singleton certificate selects the fast branch. The general branch
also covers singleton inputs when there is no spare bit for SF. -/
noncomputable def rejects (fast : Option (Unique m.events)) : Bool :=
  match fast with
  | none => Table.rejected g
  | some u => Small.all.any fun b =>
      decide (check (Unique.weak g) (summarize (u.filtered b)))

/-- Both branches decide fair refinement from the initial product vertices. -/
theorem complete (fast : Option (Unique m.events)) :
    m.rejects fast = false ↔ m.refinement := by
  rw [← m.semantic]
  cases fast with
  | none => exact Table.complete g m.events
  | some u =>
    rw [← u.correct,← Bool.not_eq_true]
    simp only [rejects,List.any_eq_true,Small.covers,true_and,decide_eq_true_eq,Unique.rejected]

/-- An immediate corollary for the reported negative verdict. -/
theorem violation (fast : Option (Unique m.events)) :
    m.rejects fast = true ↔
      ∃ v : Nat → V, m.initial (v 0) ∧
        (∀ i, ∃ u t, g.edge (v i) (v (i+1)) u t) ∧
        m.concrete.satisfies g.impl v (fun i => v (i+1)) ∧ ¬m.witness v := by
  rw [← Bool.not_eq_false,m.complete]
  simp only [refinement,Classical.not_forall]
  constructor <;> rintro ⟨v,a,b,c,d⟩ <;> exact ⟨v,a,b,c,d⟩

end Model
end EE.Cycles
