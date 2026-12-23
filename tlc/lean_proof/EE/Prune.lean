import EE.Components

namespace EE.Cycles
open Fairness Profile
open scoped Classical

variable {V B : Type} {s q : Summary V B} {w : Bits B} {p : Paths V B}

/-- Entrywise profile containment, including presence even if no marks
are available. -/
structure Sub (s q : Summary V B) : Prop where
  edges : ∀ a b u, s.edge a b u → q.edge a b u
  hits : ∀ a b u i, s.hit a b u i → q.hit a b u i

theorem Sub.refl (s : Summary V B) : Sub s s := ⟨fun _ _ _ h => h,fun _ _ _ _ h => h⟩

theorem Sub.trans {z} (h : Sub s q) (g : Sub q z) : Sub s z :=
  ⟨fun a b u e => g.edges a b u (h.edges _ _ _ e),
   fun a b u i e => g.hits a b u i (h.hits _ _ _ _ e)⟩

theorem Sub.compose {t u} (h : Sub s q) (g : Sub t u) :
    Sub (Profile.compose s t) (Profile.compose q u) := by
  constructor
  · rintro a c _ ⟨b,x,y,l,r,rfl⟩
    exact ⟨b,x,y,h.edges _ _ _ l,g.edges _ _ _ r,rfl⟩
  · rintro a c _ i ⟨b,x,y,l,r,rfl,f⟩
    exact ⟨b,x,y,h.edges _ _ _ l,g.edges _ _ _ r,rfl,
      Or.imp (h.hits _ _ _ _) (g.hits _ _ _ _) f⟩

theorem projReach {r : Run V B} {n} (v : valid (fun _ => p) r 0 n)
    (sub : Sub (summarize p) s) {i j} (l : i ≤ j) (u : j ≤ n) :
    reach s (r.v i) (r.v j) := by
  induction l with
  | refl => exact .nil
  | @step k _ ih =>
    exact (ih (by omega)).snoc (sub.edges _ _ (r.m k).1 ⟨_,v k (Nat.zero_le _) u⟩)

/-- Every exact accepting tour survives a round, even when the summary
has additional entries or additional attainable hits. -/
theorem survives (sub : Sub (summarize p) s) (h : tour p w) :
    ∃ t, tour t w ∧ Sub (summarize t) (prune s w) := by
  let t : Paths V B := fun x y u m => p x y u m ∧ keep s w x y u
  refine ⟨t,?_,?_⟩
  · obtain ⟨n,a,m,pos,⟨r,v,start,finish,eq⟩,acc⟩ := h
    refine ⟨n,a,m,pos,⟨r,?_,start,finish,eq⟩,acc⟩
    have loop : reach s (r.v n) (r.v 0) := by rw [finish,start]; exact .nil
    have via {i j} (l : i ≤ n) (u : j ≤ n) : reach s (r.v i) (r.v j) :=
      (projReach v sub l (Nat.le_refl _)).trans
        (loop.trans (projReach v sub (Nat.zero_le _) u))
    intro k le lt
    refine ⟨v k le lt,via lt (by omega),?_⟩
    intro i obligation
    have f : accepts w (accum r.m 0 n) := by rwa [eq]
    obtain ⟨j,l,d,hit⟩ := f i (Or.imp_right (fun en => ⟨k,le,lt,en⟩) obligation)
    exact ⟨_,_,_,via (by omega : k ≤ n) (by omega : j ≤ n),
      via d (by omega),sub.hits _ _ (r.m j).1 i ⟨_,v j l d,hit⟩⟩
  · constructor
    · rintro a b u ⟨m,e,k⟩
      exact ⟨sub.edges _ _ _ ⟨m,e⟩,k⟩
    · rintro a b u i ⟨m,⟨e,k⟩,hit⟩
      exact ⟨sub.hits _ _ _ _ ⟨m,e,hit⟩,k⟩

def restrict (p : Paths V B) (w : Bits B) : Paths V B :=
  fun a b u t => p a b u t ∧ keep (summarize p) w a b u

theorem prune_exact (p : Paths V B) (w : Bits B) :
    prune (summarize p) w = summarize (restrict p w) := by
  unfold prune summarize restrict
  congr 1
  · funext a b u
    simp only [exists_and_right]
    rfl
  · funext a b u i
    simp only [and_right_comm (b := keep _ _ _ _ _),exists_and_right]
    rfl

theorem restrict_tour (h : tour (restrict p w) w) : tour p w := by
  obtain ⟨n,a,m,pos,⟨r,v,l,d,e⟩,f⟩ := h
  exact ⟨n,a,m,pos,⟨r,fun i b c => (v i b c).1,l,d,e⟩,f⟩

def nonempty (s : Summary V B) := ∃ a b u, s.edge a b u

theorem progress (h : nonempty s) (no : ¬ready s w) :
    ∃ a b u, s.edge a b u ∧ ¬keep s w a b u := by
  apply Classical.byContradiction
  intro none
  have all (a b u) (e : s.edge a b u) : keep s w a b u :=
    Classical.byContradiction fun bad => none ⟨a,b,u,e,bad⟩
  obtain ⟨a,b,u,e⟩ := h
  apply no
  refine ⟨a,b,u,e,(all _ _ _ e).1,?_⟩
  intro x y v l d g i en
  exact ((all _ _ _ g).2 i en).move ⟨(reach.nil.snoc g).trans d,l⟩

theorem count_lt {X : Type} [Small X] (p q : X → Prop) (le : ∀ x, p x → q x)
    (strict : ∃ x, q x ∧ ¬ p x) :
    (Small.all.filter fun x => decide (p x)).length <
      (Small.all.filter fun x => decide (q x)).length := by
  obtain ⟨x,h,n⟩ := strict
  suffices ∀ l : List X,
      (l.filter fun y => decide (p y)).length + (if x ∈ l then 1 else 0) ≤
      (l.filter fun y => decide (q y)).length by
    simpa [Small.covers,Nat.lt_iff_add_one_le] using this Small.all
  intro l
  induction l with
  | nil => simp
  | cons a l ih =>
    simp only [List.filter_cons,decide_eq_true_eq,List.mem_cons]
    split <;> split <;> split <;> try simp only [List.length_cons]
    all_goals grind

noncomputable def size [Small V] [Small B] (s : Summary V B) :=
  (Small.all.filter fun e : V × V × Bits B => decide (s.edge e.1 e.2.1 e.2.2)).length

def rounds (w : Bits B) : Nat → Summary V B → Prop
  | 0, _ => False
  | n+1, s => ready s w ∨ rounds w n (prune s w)

theorem rounds_sound [Small B] {n} (h : rounds w n (summarize p)) : tour p w := by
  induction n generalizing p with
  | zero => exact False.elim h
  | succ n ih =>
    rcases h with done|later
    · exact done.tour
    · rw [prune_exact] at later
      exact restrict_tour (ih later)

theorem rounds_complete [Small V] [Small B] {n} (fuel : size s < n)
    (sub : Sub (summarize p) s) (h : tour p w) : rounds w n s := by
  induction n generalizing p s with
  | zero => omega
  | succ n ih =>
    by_cases done : ready s w
    · exact .inl done
    have ne : nonempty s := by
      obtain ⟨l,_,_,pos,⟨r,v,_⟩,_⟩ := h
      exact ⟨_,_,_,sub.edges _ _ (r.m 0).1 ⟨_,v 0 (Nat.le_refl _) pos⟩⟩
    obtain ⟨a,b,u,e,k⟩ := progress ne done
    have smaller : size (prune s w) < size s :=
      count_lt (X := V × V × Bits B) (fun z => (prune s w).edge z.1 z.2.1 z.2.2)
        (fun z => s.edge z.1 z.2.1 z.2.2) (fun _ h => h.1) ⟨(a,b,u),e,fun g => k g.2⟩
    obtain ⟨_,t,g⟩ := survives sub h
    exact .inr (ih (by omega) g t)

def check [Small V] [Small B] (w : Bits B) (s : Summary V B) :=
  rounds w (size s + 1) s

theorem check_exact [Small V] [Small B] :
    check w (summarize p) ↔ live (fun _ => p) w :=
  ⟨fun h => (rounds_sound h).live,
   fun h => rounds_complete (Nat.lt_succ_self _) (Sub.refl _) (of_live h)⟩

theorem check_mono [Small V] [Small B] (le : Sub (summarize p) q)
    (h : check w (summarize p)) : check w q :=
  rounds_complete (Nat.lt_succ_self _) le (rounds_sound h)

end EE.Cycles
