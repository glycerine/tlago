import EE.Compiler

namespace EE

variable {C H V : Type}

/-- cut n is the first time of the nth concrete sample. A strictly
increasing sequence of natural cuts cannot stop at a finite time. -/
structure Clock where
  cut : Nat → Nat
  zero : cut 0 = 0
  progress : ∀ n, cut n < cut (n+1)

namespace Clock
variable (c : Clock)

def InBlock (n j : Nat) := c.cut n ≤ j ∧ j < c.cut (n+1)

theorem locate (j : Nat) : ∃ n, c.InBlock n j := by
  induction j with
  | zero => exact ⟨0,by have h := c.progress 0; rw [c.zero] at h; exact ⟨Nat.le_of_eq c.zero,h⟩⟩
  | succ j ih =>
    obtain ⟨n,lo,hi⟩ := ih
    by_cases h : j+1 < c.cut (n+1)
    · exact ⟨n,by unfold InBlock; omega⟩
    · have := c.progress (n+1)
      exact ⟨n+1,by unfold InBlock; omega⟩

theorem mono {n m} (le : n ≤ m) : c.cut n ≤ c.cut m := by
  induction le with
  | refl => exact Nat.le_refl _
  | @step k _ ih => exact Nat.le_trans ih (Nat.le_of_lt (c.progress k))

noncomputable def index (j : Nat) := (c.locate j).choose

theorem index_eq {n j} (e : c.InBlock n j) : c.index j = n := by
  obtain ⟨lo,hi⟩ := e
  have b : c.InBlock (c.index j) j := (c.locate j).choose_spec
  obtain ⟨u,v⟩ := b
  by_cases h : n+1 ≤ c.index j
  · have := c.mono h; omega
  by_cases h' : c.index j + 1 ≤ n
  · have := c.mono h'; omega
  omega

def Projects (x z : Nat → C) := ∀ n j, c.InBlock n j → z j = x n

end Clock

namespace Block

/-- Number of internal transitions. -/
def width : Block H → Nat
  | .one _ => 0
  | .snoc b _ => b.width + 1

def read : Block H → Nat → H
  | .one h, _ => h
  | .snoc b h, i => if i ≤ b.width then b.read i else h

@[simp] theorem read_first (b : Block H) : b.read 0 = b.first := by
  induction b <;> simp_all [read,first]

@[simp] theorem read_last (b : Block H) : b.read b.width = b.last := by
  cases b <;> simp [read,width,last,Nat.not_succ_le_self]

theorem read_all {b : Block H} {p} (v : b.all p) (i : Nat) : p (b.read i) := by
  induction b with
  | one => exact v
  | snoc b h ih =>
    rw [read]
    split
    · exact ih v.1
    · exact v.2

theorem read_step {b : Block H} {p} (v : b.adjacent p) {i : Nat} (hi : i < b.width) :
    p (b.read i) (b.read (i+1)) := by
  induction b with
  | one => contradiction
  | snoc b h ih =>
    rw [width] at hi
    by_cases eq : i = b.width
    · subst i; simpa [read,Nat.not_succ_le_self] using v.2
    · simpa [read,show i ≤ b.width by omega,show i+1 ≤ b.width by omega] using ih v.1 (by omega)

def slice (y : Nat → H) (start : Nat) : Nat → Block H
  | 0 => .one (y start)
  | n+1 => .snoc (slice y start n) (y (start + (n+1)))

@[simp] theorem slice_first (y : Nat → H) (j k) : (slice y j k).first = y j := by
  induction k <;> simp_all [slice,first]

@[simp] theorem slice_last (y : Nat → H) (j k) : (slice y j k).last = y (j+k) := by
  cases k <;> simp [slice,last]

theorem slice_all {y : Nat → H} {j k p}
    (v : ∀ i ≤ k, p (y (j+i))) : (slice y j k).all p := by
  induction k with
  | zero => exact v 0 (by omega)
  | succ k ih => exact ⟨ih (fun i hi => v i (by omega)),v _ (by omega)⟩

theorem slice_step {y : Nat → H} {j k p}
    (v : ∀ i < k, p (y (j+i)) (y (j+(i+1)))) : (slice y j k).adjacent p := by
  induction k with
  | zero => trivial
  | succ k ih =>
    rw [slice,adjacent,slice_last]
    exact ⟨ih (fun i hi => v i (by omega)),v _ (by omega)⟩

end Block

/-- Ordinary stream semantics of a safety specification. -/
def Stream (s : Spec C H) (z : Nat → C) (y : Nat → H) :=
  s.init (z 0) (y 0) ∧ (∀ j, s.inv (z j) (y j)) ∧
  ∀ j, s.Square (z j) (y j) (z (j+1)) (y (j+1))

def Hidden (s : Spec C H) (x : Nat → C) :=
  ∃ (c : Clock), ∃ z y, c.Projects x z ∧ Stream s z y

theorem stream_iff {s : Spec C H} {x : Nat → C} :
    (∃ b, Satisfies s x b) ↔ Hidden s x := by
  constructor
  · rintro ⟨b,init,inv,step⟩
    let c : Clock := ⟨Nat.rec 0 (fun n t => t + (b n).width + 1),rfl,
      fun n => Nat.lt_succ_of_le (Nat.le_add_right _ _)⟩
    have cut (n) : c.cut (n+1) = c.cut n + (b n).width + 1 := rfl
    let z := fun j => x (c.index j)
    let y := fun j => (b (c.index j)).read (j - c.cut (c.index j))
    have atStart (n) : c.index (c.cut n) = n :=
      c.index_eq ⟨Nat.le_refl _,c.progress n⟩
    have atZero : c.index 0 = 0 := atStart 0
    refine ⟨c,z,y,fun n j e => congrArg x (c.index_eq e),?_,fun j => Block.read_all (inv _) _,?_⟩
    · simpa [z,y,atZero,c.zero] using init
    intro j
    obtain ⟨n,lo,hi⟩ := c.locate j
    have eq : c.index j = n := c.index_eq ⟨lo,hi⟩
    have len := cut n
    dsimp only [z,y]
    rw [eq]
    by_cases h : j+1 < c.cut (n+1)
    · rw [c.index_eq (n := n) (j := j+1) ⟨by omega,h⟩,
          show j+1 - c.cut n = j - c.cut n + 1 by omega]
      exact Block.read_step (step n).1 (by omega)
    · rw [show j+1 = c.cut (n+1) by omega,atStart,show j - c.cut n = (b n).width by omega]
      simpa using (step n).2
  · rintro ⟨c,z,y,proj,init,inv,step⟩
    let w n := c.cut (n+1) - c.cut n - 1
    have last (n) : c.cut n + w n + 1 = c.cut (n+1) := by
      have := c.progress n; unfold w; omega
    have start (n) : z (c.cut n) = x n := proj n _ ⟨Nat.le_refl _,c.progress n⟩
    refine ⟨fun n => Block.slice y (c.cut n) (w n),?_,?_,?_⟩
    · have eq := start 0
      rw [c.zero] at eq
      simpa [c.zero,eq] using init
    · intro n
      apply Block.slice_all
      intro i le
      have := last n
      rw [← proj n (c.cut n + i) (by unfold Clock.InBlock; omega)]
      exact inv _
    · intro n
      have := last n
      constructor
      · apply Block.slice_step
        intro i lt
        have e := step (c.cut n + i)
        rw [proj n _ (by unfold Clock.InBlock; omega),proj n _ (by unfold Clock.InBlock; omega)] at e
        exact e
      · have e := step (c.cut n + w n)
        rw [last n,start,proj n _ (by unfold Clock.InBlock; omega)] at e
        simpa using e

/-- Independent truth definition on ordinary streams. No search or
block data occurs in the statement of the final refinement property. -/
def Formula.On (l : Layout H V) (z : Nat → C) (y : Nat → H) : Formula C H V → Prop
  | .state p => p (z 0) (y 0)
  | .invariant p => ∀ j, p (z j) (y j)
  | .square b => ∀ j, b.next (z j) (y j) (z (j+1)) (y (j+1)) ∨
      b.Unchanged l (z j) (y j) (z (j+1)) (y (j+1))
  | .conj u v => u.On l z y ∧ v.On l z y
  | .expanded _ u => u.On l z y
  | .unsupported => False

theorem Formula.singleton (u : Formula C H V) (l : Layout H V) (z : Nat → C) (y : Nat → H) :
    u.On l z y ↔ u.Holds l z (fun j => .one (y j)) := by
  induction u <;> simp_all [On,Holds,Always,EveryStep,Block.all,Block.adjacent,Block.first,Block.last]

theorem Compiled.stream {src : Source C H V} (v : Compiled src) (x : Nat → C) :
    (∃ b, src.body.Holds src.layout x b) ↔
    ∃ c : Clock, ∃ z y, c.Projects x z ∧ src.body.On src.layout z y := by
  simp only [v.semantics,stream_iff,Formula.singleton]
  simp only [Hidden,Satisfies,Stream,
    Always,EveryStep,Block.all,Block.adjacent,Block.first,Block.last,true_and]

end EE
