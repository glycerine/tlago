import EE.Infinite

namespace EE

/-- A nonempty, finite list of joint hidden values, in chronological order.
One such block per concrete sample describes an infinite expansion of that
behavior by finitely many stutters at each sample. -/
inductive Block (H : Type) where
  | one (h : H)
  | snoc (earlier : Block H) (h : H)

variable {H C A : Type}

namespace Block
def first : Block H → H
  | .one h => h
  | .snoc b _ => b.first

def last : Block H → H
  | .one h | .snoc _ h => h

def all (p : H → Prop) : Block H → Prop
  | .one h => p h
  | .snoc b h => b.all p ∧ p h

def adjacent (p : H → H → Prop) : Block H → Prop
  | .one _ => True
  | .snoc b h => b.adjacent p ∧ p b.last h

theorem first_all {b : Block H} {p} (h : b.all p) : p b.first := by
  induction b with
  | one => exact h
  | snoc _ _ ih => exact ih h.1
end Block

/-- A state predicate must hold at every sample, including inserted ones. -/
def Always (x : Nat → C) (b : Nat → Block H) (p : C → H → Prop) :=
  ∀ n, (b n).all (p (x n))

/-- All successive pairs in the infinite concatenation, including boundaries. -/
def EveryStep (x : Nat → C) (b : Nat → Block H) (p : C → H → C → H → Prop) :=
  ∀ n, (b n).adjacent (fun h k => p (x n) h (x n) k) ∧
    p (x n) (b n).last (x (n+1)) (b (n+1)).first

def Satisfies (s : Spec C H) (x : Nat → C) (b : Nat → Block H) :=
  s.init (x 0) (b 0).first ∧ Always x b s.inv ∧ EveryStep x b s.Square

theorem fromBlock {s : Spec C H} {c : C} {b : Block H}
    (v : b.all (s.inv c)) (e : b.adjacent (fun h k => s.Square c h c k)) :
    s.Silent c b.first b.last := by
  induction b with
  | one => exact .stay
  | snoc b k ih =>
    have r := ih v.1 e.1
    rcases e.2 with step|⟨eq,_⟩
    · exact .more r step v.2
    · subst k; exact r

theorem toBlock {s : Spec C H} {c : C} {i h : H} (v : s.inv c i)
    (e : s.Silent c i h) :
    ∃ b : Block H, b.first = i ∧ b.last = h ∧ b.all (s.inv c) ∧
      b.adjacent (fun h k => s.Square c h c k) := by
  induction e with
  | stay => exact ⟨.one i,rfl,rfl,v,trivial⟩
  | @more j k _ step vk ih =>
    obtain ⟨b,hb,rfl,va,ad⟩ := ih
    exact ⟨.snoc b k,hb,rfl,⟨va,vk⟩,ad,.inl step⟩

theorem expansion {s : Spec C H} {x : Nat → C} :
    (∃ y, Witness s x y) ↔ ∃ b, Satisfies s x b := by
  constructor
  · rintro ⟨y,init,moves⟩
    let arrives : Nat → H → Prop
      | 0,i => s.init (x 0) i
      | n+1,i => s.Square (x n) (y n) (x (n+1)) i
    have block (n : Nat) : ∃ b : Block H, arrives n b.first ∧ b.last = y n ∧
        b.all (s.inv (x n)) ∧ b.adjacent (fun h k => s.Square (x n) h (x n) k) := by
      have a : ∃ i, arrives n i ∧ s.inv (x n) i ∧ s.Silent (x n) i (y n) := by
        cases n with
        | zero => exact init
        | succ n => exact moves n
      obtain ⟨i,p,v,e⟩ := a
      obtain ⟨b,fi,la,va,ad⟩ := toBlock v e
      exact ⟨b,fi.symm ▸ p,la,va,ad⟩
    let b := fun n => (block n).choose
    have ok := fun n => (block n).choose_spec
    refine ⟨b,(ok 0).1,fun n => (ok n).2.2.1,fun n => ⟨(ok n).2.2.2,?_⟩⟩
    have e : (b n).last = y n := (ok n).2.1
    rw [e]
    exact (ok (n+1)).1
  · rintro ⟨b,init,inv,steps⟩
    have silent n := fromBlock (inv n) (steps n).1
    exact ⟨fun n => (b n).last,
      ⟨_,init,Block.first_all (inv 0),silent 0⟩,
      fun n => ⟨_,(steps n).2,Block.first_all (inv (n+1)),silent (n+1)⟩⟩

theorem search_iff_hiding [Small H] {G : Graph C A} {s : Spec C H}
    {g : Generator s} {f : Fingerprint C H} {r} (e : g.Search f G r) :
    (∃ l, r = .ok l) ↔ ∀ x, Behavior G x → ∃ b, Satisfies s x b := by
  rw [search_iff_refines e]
  simp only [Refines,expansion]
end EE
