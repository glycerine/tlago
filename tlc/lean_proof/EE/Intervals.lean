import EE.Ramsey

namespace EE.Cycles
open Fairness Profile

abbrev Mark (B : Type) := Bits B × Bits B

variable {V B : Type}

def add (x y : Mark B) : Mark B := (join x.1 y.1, join x.2 y.2)
def accepts (w : Bits B) (m : Mark B) := ∀ b, w b ∨ m.1 b → m.2 b
def fair (w : Bits B) (m : Nat → Mark B) :=
  ∀ b, w b ∨ Often (fun i => (m i).1 b) → Often (fun i => (m i).2 b)

def accum (m : Nat → Mark B) (i j : Nat) : Mark B :=
  (fun b => ∃ k, i ≤ k ∧ k < j ∧ (m k).1 b,
   fun b => ∃ k, i ≤ k ∧ k < j ∧ (m k).2 b)

structure Run (V B : Type) where
  v : Nat → V
  m : Nat → Mark B

abbrev Steps (V B : Type) := Nat → Paths V B

def follows (p : Steps V B) (r : Run V B) (i : Nat) :=
  p i (r.v i) (r.v (i+1)) (r.m i).1 (r.m i).2

def valid (p : Steps V B) (r : Run V B) (i j : Nat) :=
  ∀ k, i ≤ k → k < j → follows p r k

def span (p : Steps V B) (i j : Nat) : Paths V B :=
  fun a z u t => ∃ r, valid p r i j ∧ r.v i = a ∧ r.v j = z ∧ accum r.m i j = (u,t)

def live (p : Steps V B) (w : Bits B) (i : Nat := 0) :=
  ∃ r, (∀ j ≥ i, follows p r j) ∧ fair w r.m

variable {m n : Nat → Mark B} {i j k : Nat} {p : Steps V B}

theorem accum_one (m : Nat → Mark B) (i) : accum m i (i+1) = m i := by
  apply Prod.ext <;> funext b <;> apply propext <;> simp only [accum] <;>
    constructor
  all_goals
    first
    | rintro ⟨k,h,l,e⟩; rwa [show k = i by omega] at e
    | intro h; exact ⟨i,Nat.le_refl _,Nat.lt_succ_self _,h⟩

theorem accum_congr (h : ∀ l, i ≤ l → l < j → m l = n l) :
    accum m i j = accum n i j := by
  apply Prod.ext <;> funext b <;> apply propext <;> simp only [accum] <;>
    constructor <;> rintro ⟨l,a,d,t⟩ <;> refine ⟨l,a,d,?_⟩ <;>
      first | rwa [h l a d] at t | rwa [h l a d]

theorem accum_split (m : Nat → Mark B) (a : i ≤ j) (d : j ≤ k) :
    accum m i k = add (accum m i j) (accum m j k) := by
  apply Prod.ext <;> funext b <;> apply propext <;> simp only [accum,add,join] <;>
    constructor
  all_goals
    first
    | rintro ⟨l,x,y,h⟩; by_cases b : l < j
      · exact .inl ⟨l,x,b,h⟩
      · exact .inr ⟨l,by omega,y,h⟩
    | rintro (⟨l,x,y,h⟩|⟨l,x,y,h⟩) <;> exact ⟨l,by omega,by omega,h⟩

theorem span_one (p : Steps V B) (i) : span p i (i+1) = p i := by
  funext a z u t
  apply propext
  constructor
  · rintro ⟨r,h,rfl,rfl,e⟩
    rw [accum_one] at e
    have step := h i (Nat.le_refl _) (Nat.lt_succ_self _)
    unfold follows at step
    rwa [e] at step
  · intro h
    refine ⟨⟨fun j => if i=j then a else z,fun _ => (u,t)⟩,?_,by simp,by simp,accum_one ..⟩
    intro l x y
    simpa [follows,show l=i by omega] using h

theorem span_split (p : Steps V B) (a : i ≤ j) (d : j ≤ k) :
    span p i k = concat (span p i j) (span p j k) := by
  funext x z u t
  apply propext
  constructor
  · rintro ⟨r,h,rfl,rfl,e⟩
    rw [accum_split r.m a d] at e
    refine ⟨r.v j, (accum r.m i j).1,(accum r.m j k).1,(accum r.m i j).2,
      (accum r.m j k).2,⟨r,fun l b c => h l b (by omega),rfl,rfl,rfl⟩,
      ⟨r,fun l b c => h l (by omega) c,rfl,rfl,rfl⟩,?_,?_⟩
    · exact congrArg Prod.fst e.symm
    · exact congrArg Prod.snd e.symm
  · rintro ⟨y,u,v,s,t,⟨r,hr,rfl,rfl,er⟩,⟨q,hq,mid,rfl,eq⟩,rfl,rfl⟩
    let w : Run V B := ⟨fun l => if l < j then r.v l else q.v l,
      fun l => if l < j then r.m l else q.m l⟩
    have left (l) (le : l ≤ j) : w.v l = r.v l := by
      by_cases lt : l < j
      · simp [w,lt]
      · simp [w,show l=j by omega,mid]
    refine ⟨w,?_,left i a,by simp [w,Nat.not_lt.mpr d],?_⟩
    · intro l b c
      by_cases lt : l < j
      · unfold follows; rw [left _ (by omega),left _ lt]
        simpa [follows,w,lt] using (show follows p r l from hr l b lt)
      · simpa [follows,w,lt,show ¬l+1<j by omega] using hq l (by omega) c
    · rw [accum_split w.m a d,
        accum_congr (m := w.m) (n := r.m) (i := i) (j := j) (fun l _ h => by simp [w,h]),
        accum_congr (m := w.m) (n := q.m) (i := j) (j := k) (fun l h _ => by simp [w,Nat.not_lt.mpr h]),
        er,eq]
      rfl

theorem span_shift (p : Steps V B) (i j : Nat) :
    span (fun k => p (i+k)) 0 j = span p i (i+j) := by
  induction j with
  | zero =>
    funext a z u t
    apply propext
    constructor <;> rintro ⟨r,_,rfl,rfl,e⟩
    · refine ⟨⟨fun _ => r.v 0,r.m⟩,fun _ _ _ => by omega,rfl,rfl,?_⟩
      simpa [accum,show ∀ k (P : Prop), (i ≤ k ∧ k < i ∧ P) ↔ False from by intros; simp; omega] using e
    · refine ⟨⟨fun _ => r.v i,r.m⟩,fun _ _ _ => by omega,rfl,rfl,?_⟩
      simpa [accum,show ∀ k (P : Prop), (i ≤ k ∧ k < i ∧ P) ↔ False from by intros; simp; omega] using e
  | succ j ih =>
    rw [span_split _ (Nat.zero_le j) (Nat.le_succ j),ih,span_one,
      Nat.add_succ,span_split p (Nat.le_add_right i j) (Nat.le_succ _),span_one]

theorem span_congr {q : Steps V B} (h : ∀ l, i ≤ l → l < j → p l = q l) :
    span p i j = span q i j := by
  have eq (r) : valid p r i j = valid q r i j := by
    apply propext
    constructor <;> intro v k a b <;> specialize v k a b <;>
      unfold follows at * <;> first | rwa [h k a b] at v | rwa [h k a b]
  funext a b u t; simp only [span,eq]

end EE.Cycles
