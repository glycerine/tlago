import EE.Fairness

namespace EE.Cycles
open Fairness

variable {X Y : Type}

instance [Small X] [Small Y] : Small (X × Y) where
  all := Small.all.flatMap fun x => Small.all.map (x,·)
  covers := by
    rintro ⟨x,y⟩
    exact List.mem_flatMap.mpr ⟨x, Small.covers x, List.mem_map.mpr ⟨y,Small.covers y,rfl⟩⟩

instance : Small Prop where
  all := [True, False]
  covers p := by by_cases h : p <;> simp [h]

noncomputable instance [Small X] [Small Y] : Small (X → Y) := by
  classical
  by_cases h : Nonempty (X → Y)
  · let f := Classical.choice h
    let update (x : X) (g : X → Y) (y : Y) := fun a => if a = x then y else g a
    let tab : List X → List (X → Y) := List.rec [f] (fun x _ gs =>
      gs.flatMap fun g => Small.all.map (update x g))
    have fill (l : List X) (g : X → Y) : ∃ u ∈ tab l, ∀ x ∈ l, u x = g x := by
      induction l with
      | nil => exact ⟨f,List.mem_singleton_self _,by simp⟩
      | cons x l ih =>
        obtain ⟨u,hu,ok⟩ := ih
        refine ⟨update x u (g x), List.mem_flatMap.mpr ⟨u,hu,
          List.mem_map.mpr ⟨g x,Small.covers _,rfl⟩⟩,?_⟩
        intro a ha
        by_cases eq : a = x
        · simp [update,eq]
        · exact (ite_eq_right eq).trans (ok a ((List.mem_cons.mp ha).resolve_left eq))
    refine ⟨tab Small.all, fun g => ?_⟩
    obtain ⟨u,hu,eq⟩ := fill Small.all g
    rwa [← show u = g from funext fun x => eq x (Small.covers _)]
  · exact ⟨[], fun g => False.elim (h ⟨g⟩)⟩

theorem oftenColor [Small X] (p : Nat → Prop) (hp : Often p) (f : Nat → X) :
    ∃ x, Often fun n => p n ∧ f n = x := by
  obtain ⟨x,_,h⟩ := Compact.unbounded Small.all (fun a n => p n ∧ f n = a) (by
    intro k
    obtain ⟨n,le,t⟩ := hp k
    exact ⟨f n,Small.covers _,n,le,t,rfl⟩)
  exact ⟨x,h⟩

def Rising (c : Nat → Nat) := ∀ i, c i < c (i+1)

theorem Rising.mono {c} (h : Rising c) {i j : Nat} (le : i ≤ j) : c i ≤ c j := by
  induction le with
  | refl => exact Nat.le_refl _
  | step _ ih => exact Nat.le_trans ih (Nat.le_of_lt (h _))

theorem Rising.lt {c} (h : Rising c) {i j : Nat} (le : i < j) : c i < c j :=
  Nat.lt_of_lt_of_le (h i) (h.mono le)

theorem Rising.bound {c} (h : Rising c) (i : Nat) : i ≤ c i := by
  induction i with
  | zero => omega
  | succ i ih => have := h i; omega

theorem extract {p} (h : Often p) : ∃ c, Rising c ∧ ∀ i, p (c i) := by
  let c := Nat.rec (motive := fun _ => Nat) (h 0).choose (fun _ n => (h (n+1)).choose)
  refine ⟨c,fun i => (h (c i + 1)).choose_spec.1,?_⟩
  rintro (_|i)
  · exact (h 0).choose_spec.2
  · exact (h (c i+1)).choose_spec.2

/-- Infinite pigeonhole on nested tails, followed by a second thinning.
Only consecutive intervals of the resulting subsequence are needed. -/
theorem homogeneous [Small X] (f : Nat → Nat → X) (p : Nat → Prop) (hp : Often p) :
    ∃ c, Rising c ∧ (∀ i, p (c i)) ∧ ∃ x, ∀ i, f (c i) (c (i+1)) = x := by
  let Tail := {q : Nat → Prop // Often q}
  let head (q : Tail) := (q.property 0).choose
  have mem (q : Tail) : q.val (head q) := (q.property 0).choose_spec.2
  have thin (q : Tail) : ∃ x, Often fun n => (q.val n ∧ head q < n) ∧ f (head q) n = x := by
    apply oftenColor
    intro k
    obtain ⟨n,hn,hq⟩ := q.property (max k (head q + 1))
    exact ⟨n,by omega,hq,by omega⟩
  let next (q : Tail) : Tail := ⟨_, (thin q).choose_spec⟩
  let t := Nat.rec (motive := fun _ => Tail) ⟨p,hp⟩ (fun _ q => next q)
  have nested {i j} (le : i ≤ j) {n} (h : (t j).val n) : (t i).val n := by
    induction le with
    | refl => exact h
    | @step j _ ih => exact ih (show (next (t j)).val n from h).1.1
  obtain ⟨x,hx⟩ := oftenColor (fun _ => True) (fun n => ⟨n,Nat.le_refl _,trivial⟩)
    (fun i => (thin (t i)).choose)
  obtain ⟨d,hd,eq⟩ := extract hx
  have step (i) : (next (t (d i))).val (head (t (d (i+1)))) :=
    nested (hd i) (mem _)
  exact ⟨fun i => head (t (d i)),fun i => (step i).1.2,
    fun i => nested (Nat.zero_le _) (mem _),x,fun i => (step i).2.trans (eq i).2⟩

/-- The lowest ranked vertex occurring infinitely often. All smaller
vertices have disappeared by a common finite time. -/
theorem bottom [Small X] (rank : X → Nat) (v : Nat → X) :
    ∃ a, Often (fun n => v n = a) ∧ ∃ t, ∀ j ≥ t, rank a ≤ rank (v j) := by
  have recurs : ∃ a, Often (fun n => v n = a) := by
    obtain ⟨a,h⟩ := oftenColor (fun _ => True) (fun n => ⟨n,Nat.le_refl _,trivial⟩) v
    exact ⟨a,fun n => by obtain ⟨j,hj,_,e⟩ := h n; exact ⟨j,hj,e⟩⟩
  obtain ⟨a,h⟩ := recurs
  induction k : rank a using Nat.strongRecOn generalizing a with
  | ind n ih =>
    by_cases b : ∃ t, ∀ j ≥ t, rank a ≤ rank (v j)
    · exact ⟨a,h,b⟩
    simp only [not_exists,Classical.not_forall,Nat.not_le] at b
    obtain ⟨z,hz⟩ := oftenColor (fun i => rank (v i) < rank a) (fun m => by obtain ⟨l,le,e⟩ := b m; exact ⟨l,le,e⟩) v
    obtain ⟨j,_,lt,rfl⟩ := hz 0
    exact ih (rank (v j)) (by omega) (v j) (fun m => by obtain ⟨l,le,_,e⟩ := hz m; exact ⟨l,le,e⟩) rfl

end EE.Cycles
