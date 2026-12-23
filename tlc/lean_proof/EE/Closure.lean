import EE.Silent

namespace EE.Cycles
open Fairness Profile
open scoped Classical

variable {H B : Type}

noncomputable instance [Small H] [Small B] : Small (Summary H B) where
  all := (Small.all (α := (H → H → Bits B → Prop) × (H → H → Bits B → Bits B))).map
    (fun x => ⟨x.1,x.2⟩)
  covers := by
    rintro ⟨e,h⟩
    exact List.mem_map.mpr ⟨(e,h),Small.covers _,rfl⟩

namespace Closure
abbrev Key (H B : Type) := H × H × Bits B

/-- One source row, intermediate witness and exact SF enable set. -/
def entry (p : Summary H B) (k : Key H B) : Summary H B where
  edge a b u := (a,b,u) = k ∧ p.edge a b u
  hit a b u i := (a,b,u) = k ∧ p.hit a b u i

theorem part (p : Summary H B) (k) : Sub (entry p k) p :=
  ⟨fun _ _ _ h => h.2,fun _ _ _ _ h => h.2⟩

/-- Batch the puts from one dequeue. Different entries with the same
destination and enable set share all their attainable marks. -/
def relax (p : Summary H B) (k : Key H B) : Summary H B where
  edge a b u := p.edge a b u ∨ (compose (entry p k) p).edge a b u
  hit a b u i := p.hit a b u i ∨ (compose (entry p k) p).hit a b u i

theorem grow (p : Summary H B) (k) : Sub p (relax p k) :=
  ⟨fun _ _ _ h => .inl h,fun _ _ _ _ h => .inl h⟩

variable [Small H] [Small B]

noncomputable def changed (p q : Summary H B) :=
  Small.all.filter fun k => decide (¬ Sub (entry q k) p)

noncomputable def pending (p : Summary H B) : Nat :=
  (Small.all.filter fun q => decide (Sub p q)).length

theorem smaller {p q : Summary H B} (h : Sub p q) (nontrivial : changed p q ≠ []) :
    pending q < pending p := by
  apply count_lt (Sub q) (Sub p) (fun _ l => h.trans l)
  refine ⟨p,Sub.refl _,fun back => nontrivial ?_⟩
  apply List.eq_nil_iff_forall_not_mem.mpr
  intro k mem
  exact (of_decide_eq_true (List.mem_filter.mp mem).2) ((part q k).trans back)

variable {s : Paths H B} {p : Summary H B} {k : Key H B} {q : List (Key H B)}

structure Inv (s : Paths H B) (p : Summary H B) (q : List (Key H B)) : Prop where
  seed : Sub (summarize s) p
  sound : Sub p (summarize (plus s))
  todo : ∀ k, k ∈ q ∨ Sub (compose (entry p k) (summarize s)) p

theorem Inv.pop (h : Inv s p (k::q)) :
    Inv s (relax p k) (q ++ changed p (relax p k)) := by
  have step := grow p k
  have safe := (((part p k).trans h.sound).compose h.sound).trans (plus_closed s)
  refine ⟨h.seed.trans step,?_,?_⟩
  · exact ⟨fun a b u t => t.elim (h.sound.edges a b u) (safe.edges a b u),
      fun a b u i t => t.elim (h.sound.hits a b u i) (safe.hits a b u i)⟩
  · intro j
    by_cases later : j ∈ q ++ changed p (relax p k)
    · exact .inl later
    simp [changed,Small.covers] at later
    have old : Sub (entry (relax p k) j) (entry p j) :=
      ⟨fun a b u e => ⟨e.1,later.2.edges _ _ _ e⟩,
       fun a b u i e => ⟨e.1,later.2.hits _ _ _ _ e⟩⟩
    apply Or.inr
    rcases h.todo j with l|closed
    · rcases List.mem_cons.mp l with rfl|w
      · exact (old.compose h.seed).trans
          ⟨fun _ _ _ e => .inr e,fun _ _ _ _ e => .inr e⟩
      · exact False.elim (later.1 w)
    · exact (old.compose (Sub.refl _)).trans (closed.trans step)

omit [Small H] [Small B] in
theorem Inv.done (h : Inv s p []) : p = summarize (plus s) := by
  apply closure_exact p h.seed _ h.sound
  have partDone j := (h.todo j).resolve_left (by simp)
  constructor
  · rintro a c _ ⟨b,u,v,l,d,rfl⟩
    exact (partDone (a,b,u)).edges _ _ _ ⟨b,u,v,⟨rfl,l⟩,d,rfl⟩
  · rintro a c _ i ⟨b,u,v,l,d,rfl,hits⟩
    exact (partDone (a,b,u)).hits _ _ _ _ ⟨b,u,v,⟨rfl,l⟩,d,rfl,
      Or.imp_left (fun h => ⟨rfl,h⟩) hits⟩

/-- A change strictly reduces the number of possible upper bounds.
Without a change, the queue shortens. -/
noncomputable def loop (s : Paths H B) (p : Summary H B) (q : List (Key H B))
    (h : Inv s p q) : {r // r = summarize (plus s)} :=
  match q with
  | [] => ⟨p,h.done⟩
  | k::tail => loop s (relax p k) (tail ++ changed p (relax p k)) h.pop
termination_by (pending p,q.length)
decreasing_by
  by_cases eq : changed p (relax p k) = []
  · have le : pending (relax p k) ≤ pending p := by
      unfold pending
      generalize (Small.all (α := Summary H B)) = l
      induction l with
      | nil => simp
      | cons a l ih =>
        have le : Sub (relax p k) a → Sub p a := (grow p k).trans
        simp only [List.filter_cons,decide_eq_true_eq]
        split <;> split <;> simp_all <;> omega
    simp only [eq,List.append_nil]
    rcases Nat.lt_or_eq_of_le le with l|e
    · exact Prod.Lex.left _ _ l
    · rw [e]; exact Prod.Lex.right _ (by simp)
  · exact Prod.Lex.left _ _ (smaller (grow p k) eq)

noncomputable def close (s : Paths H B) : Summary H B :=
  (loop s (summarize s) Small.all
    ⟨Sub.refl _,by rw [plus_exact]; exact move_intro _ _,fun _ => .inl (Small.covers _)⟩).val

theorem close_exact (s : Paths H B) : close s = summarize (plus s) :=
  (loop s (summarize s) Small.all
    ⟨Sub.refl _,by rw [plus_exact]; exact move_intro _ _,fun _ => .inl (Small.covers _)⟩).property

noncomputable def profile {V I} (g : Input V I H B) (a b : V) :=
  let c := close (g.direct b b)
  if a = b then c else compose (summarize (g.direct a b)) c

theorem profile_exact {V I} (g : Input V I H B) (a b) :
    profile g a b = summarize (packed g a b) := by
  simp only [profile,close_exact,packed]
  split
  · rfl
  · exact (compose_exact _ _).symm

end Closure
end EE.Cycles
