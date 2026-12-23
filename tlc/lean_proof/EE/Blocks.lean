import EE.Intervals

namespace EE.Cycles
open Fairness Profile

variable {c : Nat → Nat} {B V : Type}

theorem Rising.locate (h : Rising c) {j} (le : c 0 ≤ j) :
    ∃ i, c i ≤ j ∧ j < c (i+1) := by
  induction j with
  | zero => exact ⟨0,le,by have := h 0; omega⟩
  | succ j ih =>
    by_cases a : c 0 ≤ j
    · obtain ⟨i,l,u⟩ := ih a
      by_cases b : j+1 < c (i+1)
      · exact ⟨i,by omega,b⟩
      · exact ⟨i+1,by omega,by have := h (i+1); omega⟩
    · exact ⟨0,le,by have := h 0; omega⟩

noncomputable def Rising.index (h : Rising c) (j : Nat) :=
  if l : c 0 ≤ j then (h.locate l).choose else 0

theorem Rising.index_eq (h : Rising c) {j i} (lo : c i ≤ j) (hi : j < c (i+1)) :
    h.index j = i := by
  have l := Nat.le_trans (h.mono (Nat.zero_le i)) lo
  rw [index,dite_eq_left l]
  obtain ⟨a,b⟩ := (h.locate l).choose_spec
  generalize (h.locate l).choose = k at *
  by_cases u : i+1 ≤ k
  · have := h.mono u; omega
  by_cases v : k+1 ≤ i
  · have := h.mono v; omega
  omega

theorem blockOften (h : Rising c) (p : Nat → Prop) :
    Often p ↔ Often (fun i => ∃ j, c i ≤ j ∧ j < c (i+1) ∧ p j) := by
  constructor
  · intro o n
    obtain ⟨j,l,a⟩ := o (c n)
    obtain ⟨i,u,b⟩ := h.locate (Nat.le_trans (h.mono (Nat.zero_le _)) l)
    refine ⟨i,?_,j,u,b,a⟩
    by_cases k : i+1 ≤ n
    · have := h.mono k; omega
    omega
  · intro o n
    obtain ⟨i,l,j,u,_,a⟩ := o n
    have := h.bound i
    exact ⟨j,by omega,a⟩

theorem blockFair (h : Rising c) (w : Bits B) (m : Nat → Mark B) :
    fair w m ↔ fair w (fun i => accum m (c i) (c (i+1))) := by
  unfold fair
  apply forall_congr'
  intro b
  exact imp_congr (or_congr Iff.rfl (blockOften h _)) (blockOften h _)

/-- Compression and expansion use the very same endpoint for adjacent
blocks. A separate run per mark, or a new initial choice per block,
would not suffice to build the global witness in the reverse implication. -/
theorem blocking (p : Steps V B) (w : Bits B) (h : Rising c) :
    live p w (c 0) ↔ live (fun i => span p (c i) (c (i+1))) w := by
  constructor
  · rintro ⟨r,ok,f⟩
    refine ⟨⟨fun i => r.v (c i),fun i => accum r.m (c i) (c (i+1))⟩,?_,
      (blockFair h w r.m).mp f⟩
    exact fun i _ => ⟨r,fun k l _ => ok k (Nat.le_trans (h.mono (Nat.zero_le _)) l),
      rfl,rfl,rfl⟩
  · rintro ⟨r,ok,f⟩
    have seg (i) : ∃ q, valid p q (c i) (c (i+1)) ∧ q.v (c i) = r.v i ∧
        q.v (c (i+1)) = r.v (i+1) ∧ accum q.m (c i) (c (i+1)) = r.m i :=
      ok i (Nat.zero_le _)
    let q i := (seg i).choose
    let z : Run V B := ⟨fun j => (q (h.index j)).v j,fun j => (q (h.index j)).m j⟩
    have left (i) : z.v (c i) = r.v i := by
      simp only [z,h.index_eq (Nat.le_refl _) (h i)]
      exact (seg i).choose_spec.2.1
    refine ⟨z,?_,(blockFair h w z.m).mpr ?_⟩
    · intro j le
      obtain ⟨i,lo,hi⟩ := h.locate le
      have boundary : z.v (j+1) = (q i).v (j+1) := by
        by_cases last : j+1 = c (i+1)
        · rw [last,left]
          exact (seg i).choose_spec.2.2.1.symm
        · simp only [z,h.index_eq (show c i ≤ j+1 by omega) (show j+1 < c (i+1) by omega)]
      unfold follows
      rw [boundary]
      simp only [z,h.index_eq lo hi]
      exact (seg i).choose_spec.1 j lo hi
    · have eq : (fun i => accum z.m (c i) (c (i+1))) = r.m := by
        funext i
        refine (accum_congr (n := (q i).m) ?_).trans (seg i).choose_spec.2.2.2
        intro j l u
        simp only [z,h.index_eq l u]
      rwa [eq]

theorem fair_const {w : Bits B} {m : Mark B} :
    fair w (fun _ => m) ↔ accepts w m := by
  have eq (q : Prop) : Often (fun _ => q) ↔ q :=
    ⟨fun h => by obtain ⟨_,_,t⟩ := h 0; exact t,fun h i => ⟨i,Nat.le_refl _,h⟩⟩
  simp only [fair,accepts,eq]

theorem fair_tail {m n : Nat → Mark B} (w : Bits B) {t}
    (agree : ∀ i ≥ t, m i = n i) : fair w m ↔ fair w n := by
  have same (p : Mark B → Prop) : Often (fun i => p (m i)) ↔ Often (fun i => p (n i)) := by
    constructor <;> intro h i <;> obtain ⟨j,l,v⟩ := h (max t i) <;>
      refine ⟨j,by omega,?_⟩ <;> dsimp only at v ⊢ <;> first | rwa [agree j (by omega)] at v | rwa [agree j (by omega)]
  unfold fair
  exact forall_congr' fun b => imp_congr (or_congr Iff.rfl (same (fun x => x.1 b)))
    (same (fun x => x.2 b))

/-- Every target of a retained product edge has a predecessor in the
source set. Thus a witness on a tail extends backward through the stem. -/
def linked (p : Steps V B) := ∀ i a b u t, p (i+1) a b u t → ∃ z x y, p i z a x y

theorem rewind {p : Steps V B} (l : linked p) {w i} (h : live p w i) : live p w := by
  induction i with
  | zero => exact h
  | succ i ih =>
    obtain ⟨r,s,f⟩ := h
    obtain ⟨a,u,t,e⟩ := l i _ _ _ _ (s _ (Nat.le_refl _))
    let z : Run V B := ⟨fun j => if j=i then a else r.v j,
      fun j => if j=i then (u,t) else r.m j⟩
    apply ih
    refine ⟨z,?_,(fair_tail (m := r.m) (n := z.m) w (t := i+1)
      (fun j le => by simp [z,show j≠i by omega])).mp f⟩
    intro j le
    by_cases eq : j=i
    · subst j; simpa [follows,z] using e
    · simpa [follows,z,eq,show j+1≠i by omega] using s j (by omega)

end EE.Cycles
