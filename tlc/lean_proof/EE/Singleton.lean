import EE.Silent

namespace EE.Cycles
open Fairness Profile
variable {V I H B : Type} {g : Input V I H B}

/-- Only one assignment per vertex. Events on the resulting actual pair
are determined by the pair, independent of which disjunct generated it. -/
structure Unique (e : Events g) where
  value : V → H
  mark : V → V → Mark B
  sole : ∀ {a x}, g.member a x → x = value a
  existsStep : ∀ {a b u t}, g.edge a b u t →
    g.direct a b (value a) (value b) (mark a b).1 (mark a b).2
  exactMark : ∀ {a b x y u t}, g.direct a b x y u t → (u,t) = mark a b

theorem often_next {p q : Nat → Prop} (step : ∀ i, p i → q i ∨ q (i+1))
    (h : Often p) : Often q := by
  intro k
  obtain ⟨j,l,a⟩ := h k
  rcases step _ a with u|u
  · exact ⟨j,l,u⟩
  · exact ⟨j+1,by omega,u⟩

theorem shift_often (p : Nat → Prop) (t : Nat) : Often (fun i => p (t+i)) ↔ Often p := by
  constructor
  · intro h i
    obtain ⟨j,l,a⟩ := h i
    exact ⟨t+j,by omega,a⟩
  · intro h i
    obtain ⟨j,l,a⟩ := h (t+i)
    exact ⟨j-t,by omega,by dsimp only; rwa [Nat.add_sub_cancel' (by omega)]⟩

noncomputable instance [Small I] : Small (Option I) where
  all := none :: Small.all.map some
  covers := by rintro (_|i) <;> simp [Small.covers]

namespace Unique
variable {e : Events g} (u : Unique e)

def marks (r : Run V I) i := u.mark (r.v i) (r.v (i+1))

theorem determined {r : Run V I} (ok : g.product.legal r) :
    live (g.product.steps r.v) g.abs ↔ fair g.abs (u.marks r) := by
  constructor
  · rintro ⟨z,h,f⟩
    have bounds (i : Nat) :
        (∀ b, (u.marks r i).1 b → (z.m i).1 b) ∧
        (∀ b, (z.m i).2 b → (u.marks r i).2 b ∨ (u.marks r (i+1)).2 b) := by
      obtain ⟨n,k,a,d,x,y,st,⟨q,v,_,_,eq⟩,en,hit⟩ := h i (Nat.zero_le _)
      have direct : (a,x) = u.marks r i := u.exactMark st
      rw [← direct,en,hit]
      refine ⟨fun _ t => .inl t,?_⟩
      intro bit t
      rcases t with here|extra
      · exact .inl here
      · have atTail : (accum q.m 0 n).2 bit := by rw [eq]; exact extra
        obtain ⟨j,l,b,taken⟩ := atTail
        have step := v j l b
        have next := u.existsStep (ok (i+1))
        have idle := e.stutter (g.src next)
        have sameMark : q.m j = e.idle (r.v (i+1)) (u.value (r.v (i+1))) :=
          (u.exactMark step).trans (u.exactMark idle).symm
        rw [sameMark] at taken
        exact .inr (e.disabled next bit taken)
    intro b need
    apply often_next (fun i => (bounds i).2 b)
    exact f b (Or.imp_right (often_next (fun i x => .inl ((bounds i).1 b x))) need)
  · intro f
    refine ⟨⟨fun i => u.value (r.v i),u.marks r⟩,?_,f⟩
    intro i _
    have h := u.existsStep (ok i)
    exact ⟨0,_,_,fun _ => False,_,fun _ => False,h,trip.nil _ _,
      by funext j; simp [join,marks],by funext j; simp [join,marks]⟩

/-- Filter out every edge meeting the chosen abstract condition.
The fresh bit asks for infinitely many enables in the SF case.
For WF that bit is always satisfied and may be omitted. -/
def weak (g : Input V I H B) : Bits (Option I)
  | none => True
  | some i => g.impl i

def liftMark (b : B) (a d : V) (m : Mark I) : Mark (Option I) :=
  (fun i => match i with | none => False | some k => m.1 k,
   fun i => match i with
    | none => g.abs b ∨ (u.mark a d).1 b
    | some k => m.2 k)

def filtered (b : B) : Paths V (Option I) :=
  fun a d en hit => ∃ m : Mark I, g.edge a d m.1 m.2 ∧ ¬(u.mark a d).2 b ∧
    (en,hit) = u.liftMark b a d m

theorem filtered_bad {b : B}
    (h : live (fun _ => u.filtered b) (weak g)) : ¬ g.product.refines := by
  rintro ref
  obtain ⟨z,legal,f⟩ := h
  have orig (i) : ∃ m : Mark I, g.edge (z.v i) (z.v (i+1)) m.1 m.2 ∧
      ¬(u.mark (z.v i) (z.v (i+1))).2 b ∧ z.m i = u.liftMark b (z.v i) (z.v (i+1)) m :=
    legal i (Nat.zero_le _)
  let r : Run V I := ⟨z.v,fun i => (orig i).choose⟩
  have ok : g.product.legal r := fun i => (orig i).choose_spec.1
  have agree (i) : z.m i = u.liftMark b (r.v i) (r.v (i+1)) (r.m i) :=
    (orig i).choose_spec.2.2
  have impl : fair g.impl r.m := by
    intro i
    simpa only [agree,liftMark,weak] using f (some i)
  have abs := (u.determined ok).mp (ref r ok impl)
  have need : g.abs b ∨ Often (fun i => (u.marks r i).1 b) := by
    by_cases wf : g.abs b
    · exact .inl wf
    · apply Or.inr
      simpa only [agree,liftMark,marks,wf,false_or] using f none (.inl trivial)
  obtain ⟨j,_,hit⟩ := abs b need 0
  exact (orig j).choose_spec.2.1 hit

theorem bad_filtered (h : ¬g.product.refines) :
    ∃ b, live (fun _ => u.filtered b) (weak g) := by
  simp only [Product.refines,Classical.not_forall] at h
  obtain ⟨r,legal,impl,no⟩ := h
  change ¬live (g.product.steps r.v) g.abs at no
  rw [u.determined legal] at no
  simp only [fair,Classical.not_forall] at no
  obtain ⟨b,need,miss⟩ := no
  simp only [Often,Classical.not_forall,not_exists,not_and] at miss
  obtain ⟨t,avoid⟩ := miss
  let z : Run V (Option I) := ⟨fun i => r.v (t+i),
    fun i => u.liftMark b (r.v (t+i)) (r.v (t+i+1)) (r.m (t+i))⟩
  refine ⟨b,z,fun i _ => ⟨_,legal (t+i),avoid _ (Nat.le_add_right t i),rfl⟩,?_⟩
  rintro (_|i) en
  · apply (shift_often (fun i => g.abs b ∨ (u.marks r i).1 b) t).mpr
    rcases need with wf|o
    · exact fun j => ⟨j,Nat.le_refl _,.inl wf⟩
    · intro j
      obtain ⟨k,l,v⟩ := o j
      exact ⟨k,l,.inr v⟩
  · apply (shift_often (fun j => (r.m j).2 i) t).mpr
    exact impl i (Or.imp_right ((shift_often (fun j => (r.m j).1 i) t).mp) en)

variable [Small V] [Small I]
def rejected := ∃ b, check (weak g) (summarize (u.filtered b))

theorem correct : ¬u.rejected ↔ g.holds := by
  rw [← g.semantics]
  constructor
  · intro no
    apply Classical.byContradiction
    intro h
    obtain ⟨b,f⟩ := u.bad_filtered h
    exact no ⟨b,check_exact.mpr f⟩
  · rintro ref ⟨b,yes⟩
    exact u.filtered_bad (check_exact.mp yes) ref

end Unique
end EE.Cycles
