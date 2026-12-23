import EE.Prune

namespace EE.Cycles
open scoped Classical

/-- A search from a batch of nonempty paths. The queued items may carry
more information than the dominance comparison observes. -/
structure Search (X : Type) where
  first : List X
  next : X → List X
  bad : X → Prop
  dom : X → X → Prop
  refl : ∀ x, dom x x
  trans : ∀ {x y z}, dom x y → dom y z → dom x z
  harder : ∀ {x y}, dom x y → bad y → bad x
  extend : ∀ {x y z}, dom x y → z ∈ next y → ∃ t ∈ next x, dom t z

namespace Search
variable {X : Type} (s : Search X)

inductive Seen : X → Prop where
  | root {x} : x ∈ s.first → Seen x
  | step {x y} : Seen x → y ∈ s.next x → Seen y

def covers (a : List X) (x : X) := ∃ u ∈ a, s.dom u x

/-- Every unprocessed obligation is represented in the queue or the
current batch. Superseded representatives may still be queued. -/
structure Inv (a q t : List X) : Prop where
  sound : ∀ x, x ∈ a ∨ x ∈ q ∨ x ∈ t → s.Seen x
  ok : ∀ x ∈ a, ¬s.bad x
  roots : ∀ x ∈ s.first, s.covers a x ∨ s.covers t x
  todo : ∀ x ∈ a, x ∈ q ∨ ∀ y ∈ s.next x, s.covers a y ∨ s.covers t y

def violation := ∃ x, s.Seen x ∧ s.bad x

section
variable {s} {a q t : List X} {x : X}

theorem Inv.done (h : s.Inv a [] []) : ¬s.violation := by
  have cover (y) (r : s.Seen y) : s.covers a y := by
    induction r with
    | root i => exact (h.roots _ i).resolve_right (by simp [covers])
    | step _ e ih =>
      obtain ⟨z,hz,d⟩ := ih
      obtain ⟨v,hv,f⟩ := s.extend d e
      obtain ⟨u,hu,b⟩ := (((h.todo z hz).resolve_left (by simp)) v hv).resolve_right
        (by simp [covers])
      exact ⟨u,hu,s.trans b f⟩
  rintro ⟨y,r,b⟩
  obtain ⟨z,hz,d⟩ := cover _ r
  exact h.ok z hz (s.harder d b)

theorem Inv.pop (h : s.Inv a (x::q) []) : s.Inv a q (s.next x) := by
  constructor
  · intro y l
    rcases l with i|i|i
    · exact h.sound _ (.inl i)
    · exact h.sound _ (.inr (.inl (List.mem_cons_of_mem _ i)))
    · exact .step (h.sound _ (.inr (.inl List.mem_cons_self))) i
  · exact h.ok
  · exact fun y l => .inl ((h.roots y l).resolve_right (by simp [covers]))
  · intro y l
    rcases h.todo y l with i|f
    · rcases List.mem_cons.mp i with rfl|i
      · exact .inr (fun z g => .inr ⟨z,g,s.refl z⟩)
      · exact .inl i
    · exact .inr (fun z g => .inl ((f z g).resolve_right (by simp [covers])))

theorem transfer {a' : List X} (grow : ∀ y ∈ a, s.covers a' y) (cx : s.covers a' x)
    {z} (h : s.covers a z ∨ s.covers (x::t) z) : s.covers a' z ∨ s.covers t z := by
  have via (y) (u : s.covers a' y) (v : s.dom y z) : s.covers a' z := by
    obtain ⟨b,l,d⟩ := u
    exact ⟨b,l,s.trans d v⟩
  rcases h with ⟨y,l,d⟩|⟨y,l,d⟩
  · exact .inl (via _ (grow y l) d)
  · rcases List.mem_cons.mp l with rfl|i
    · exact .inl (via _ cx d)
    · exact .inr ⟨y,i,d⟩

theorem Inv.skip (h : s.Inv a q (x::t)) (c : s.covers a x) : s.Inv a q t := by
  have move := @transfer X s a t x a (fun y u => ⟨y,u,s.refl _⟩) c
  refine ⟨fun y l => h.sound _ (by simp only [List.mem_cons]; grind),h.ok,
    fun y l => move (h.roots y l),?_⟩
  intro y l
  exact Or.imp_right (fun f z i => move (f z i)) (h.todo y l)

noncomputable def insert (s : Search X) (a : List X) (x : X) :=
  (a.filter fun y => decide (¬s.dom x y)) ++ [x]

theorem growth (s : Search X) (a : List X) (x) :
    ∀ y ∈ a, s.covers (s.insert a x) y := by
  intro y l
  by_cases h : s.dom x y
  · exact ⟨x,by simp [insert],h⟩
  · exact ⟨y,by simp [insert,l,h],s.refl _⟩

theorem Inv.push (h : s.Inv a q (x::t)) (ok : ¬s.bad x) :
    s.Inv (s.insert a x) (q ++ [x]) t := by
  have cx : s.covers (s.insert a x) x := ⟨x,by simp [insert],s.refl _⟩
  have move := @transfer X s a t x _ (s.growth a x) cx
  constructor
  · intro y l
    apply h.sound
    simp [insert] at l
    simp only [List.mem_cons]; grind
  · intro y l
    simp [insert] at l
    rcases l with ⟨i,_⟩|rfl
    · exact h.ok y i
    · exact ok
  · exact fun y l => move (h.roots y l)
  · intro y l
    simp [insert] at l
    rcases l with ⟨i,_⟩|rfl
    · exact Or.imp (fun j => List.mem_append_left _ j) (fun f z k => move (f z k)) (h.todo y i)
    · exact .inl (by simp)

variable [Small X]

noncomputable def left (s : Search X) (a : List X) :=
  (Small.all.filter fun y => @decide (¬s.covers a y) (Classical.propDecidable _)).length

theorem decrease (n : ¬s.covers a x) : s.left (s.insert a x) < s.left a := by
  apply count_lt (fun y => ¬s.covers (s.insert a x) y) (fun y => ¬s.covers a y)
  · rintro y no ⟨u,l,d⟩
    obtain ⟨v,i,b⟩ := s.growth a x u l
    exact no ⟨v,i,s.trans b d⟩
  · exact ⟨x,n,fun f => f ⟨x,by simp [insert],s.refl _⟩⟩

end
/-- The trace of the actual early-exit FIFO traversal. -/
inductive Exec (s : Search X) : List X → List X → List X → Bool → Prop where
  | done : Exec s a [] [] false
  | pop : Exec s a q (s.next x) b → Exec s a (x::q) [] b
  | skip : s.covers a x → Exec s a q t b → Exec s a q (x::t) b
  | fail : ¬s.covers a x → s.bad x → Exec s a q (x::t) true
  | push : ¬s.covers a x → ¬s.bad x → Exec s (s.insert a x) (q++[x]) t b →
      Exec s a q (x::t) b

variable {s : Search X} {a q t : List X} [Small X]
omit [Small X] in
theorem Exec.correct {b} (e : s.Exec a q t b) (h : s.Inv a q t) : b = true ↔ s.violation := by
  induction e with
  | done => simp [h.done]
  | pop _ ih => exact ih h.pop
  | skip c _ ih => exact ih (h.skip c)
  | fail _ f => exact iff_of_true rfl ⟨_,h.sound _ (.inr (.inr List.mem_cons_self)),f⟩
  | push _ ok _ ih => exact ih (h.push ok)

noncomputable def execute [Small X] (s : Search X) (a q t : List X) :
    {b // s.Exec a q t b} :=
  match q,t with
  | [], [] => ⟨_,.done⟩
  | x::q, [] =>
    let r := execute s a q (s.next x)
    ⟨_,.pop r.property⟩
  | q, x::t =>
    if c : s.covers a x then
      let r := execute s a q t
      ⟨_,.skip c r.property⟩
    else if f : s.bad x then ⟨_,.fail c f⟩
    else
      let r := execute s (s.insert a x) (q++[x]) t
      ⟨_,.push c f r.property⟩
termination_by (s.left a,q.length,t.length)
decreasing_by
  · exact Prod.Lex.right _ (Prod.Lex.left _ _ (by simp))
  · exact Prod.Lex.right _ (Prod.Lex.right _ (by simp))
  · exact Prod.Lex.left _ _ (decrease c)

noncomputable def run (s : Search X) := (s.execute [] [] s.first).val

theorem correct (s : Search X) : s.run = true ↔ s.violation := by
  apply (s.execute [] [] s.first).property.correct
  exact ⟨fun _ i => .root (by simpa using i),by simp,fun x l => .inr ⟨_,l,s.refl _⟩,by simp⟩

end Search
end EE.Cycles
