import EE.Hiding

namespace EE

/-- After symbol resolution, slots are numbered by binder identity in
outer-to-inner order. H can be any finite domain of tuples of this layout. -/
structure Layout (H V : Type) where
  count : Nat
  value : H → Nat → V
  ext : ∀ {h k}, (∀ i, i < count → value h i = value k i) → h = k

namespace Layout
variable {H V : Type} (l : Layout H V)

def extend (concrete : List V) :=
  concrete.map some ++ List.replicate l.count (none : Option V)

def bind (concrete : List V) (h : H) :=
  concrete ++ (List.range l.count).map (l.value h)

theorem fresh (xs : List V) (i : Nat) (hi : i < l.count) :
    (l.extend xs)[xs.length + i]? = some none := by
  simp [extend,hi]

theorem private_read (xs : List V) (h : H) (i : Nat) (hi : i < l.count) :
    (l.bind xs h)[xs.length + i]? = some (l.value h i) := by
  simp [bind,hi]

theorem concrete_read (xs : List V) (h : H) (i : Nat) (hi : i < xs.length) :
    (l.bind xs h)[i]? = xs[i]? := by
  simp [bind,List.getElem?_append_left hi]

/-- Copying the hidden suffix from the source onto a fresh target. -/
theorem copy_hidden (xs ys : List V) (h : H) :
    ys ++ (l.bind xs h).drop xs.length = l.bind ys h := by simp [bind]
end Layout

variable {C H V A : Type}

/-- A flattened stuttering subscript. Mapped expressions may depend on
any number of hidden slots, including ones later in the tuple. -/
inductive Component (C H V : Type) where
  | slot (i : Nat)
  | mapped (expr : C → H → V)

def Component.eval (l : Layout H V) (c : C) (h : H) : Component C H V → V
  | .slot i => l.value h i
  | .mapped p => p c h

structure Box (C H V : Type) where
  next : C → H → C → H → Prop
  vars : List (Component C H V)

namespace Box
variable (b : Box C H V) (l : Layout H V)
def Covers := ∀ i, i < l.count → Component.slot i ∈ b.vars

def Unchanged (c : C) (h : H) (d : C) (k : H) :=
  ∀ e ∈ b.vars, e.eval l c h = e.eval l d k

theorem unique_stutter (ok : b.Covers l) (c : C) (h : H) (d : C) (k : H) :
    b.Unchanged l c h d k ↔ h = k ∧ b.Unchanged l c h d h := by
  constructor
  · intro eq
    have same : h = k := l.ext fun i hi => eq (.slot i) (ok i hi)
    subst k
    exact ⟨rfl,eq⟩
  · rintro ⟨rfl,e⟩; exact e
end Box

abbrev Pred (C H : Type) := C → H → Bool

/-- Only temporal structure is inspected here. Operands have already been
resolved in their lexical contexts by TLC. The wrapper tag records which
kind of expansion was performed by the front end. -/
inductive Wrapper where
  | subst | label | letIn | nop | operator

inductive Formula (C H V : Type) where
  | state (p : Pred C H)
  | invariant (p : Pred C H)
  | square (b : Box C H V)
  | conj (left right : Formula C H V)
  | expanded (kind : Wrapper) (body : Formula C H V)
  | unsupported

structure Parts (C H V : Type) where
  inits : List (Pred C H) := []
  invs : List (Pred C H) := []
  boxes : List (Box C H V) := []
  supported : Bool := true

def Parts.join (u v : Parts C H V) : Parts C H V :=
  ⟨u.inits ++ v.inits, u.invs ++ v.invs, u.boxes ++ v.boxes, u.supported && v.supported⟩

namespace Formula

def decompose : Formula C H V → Parts C H V
  | .state p => {inits := [p]}
  | .invariant p => {invs := [p]}
  | .square b => {boxes := [b]}
  | .conj u v => u.decompose.join v.decompose
  | .expanded _ u => u.decompose
  | .unsupported => {supported := false}

/-- Direct truth definition on the expanded behavior, before splitting
conjuncts. Unsupported syntax cannot yield a successful compilation. -/
def Holds (l : Layout H V) (x : Nat → C) (w : Nat → Block H) : Formula C H V → Prop
  | .state p => p (x 0) (w 0).first
  | .invariant p => Always x w (fun c h => p c h)
  | .square b => EveryStep x w (fun c h d k => b.next c h d k ∨ b.Unchanged l c h d k)
  | .conj u v => u.Holds l x w ∧ v.Holds l x w
  | .expanded _ u => u.Holds l x w
  | .unsupported => False

theorem split_correct (u : Formula C H V) (l : Layout H V) (x : Nat → C) (w : Nat → Block H) :
    u.Holds l x w ↔ u.decompose.supported = true ∧
    (∀ p ∈ u.decompose.inits, p (x 0) (w 0).first = true) ∧
    (∀ p ∈ u.decompose.invs, Always x w (fun c h => p c h)) ∧
    (∀ b ∈ u.decompose.boxes,
      EveryStep x w (fun c h d k => b.next c h d k ∨ b.Unchanged l c h d k)) := by
  induction u <;> simp_all [Holds,decompose,Parts.join] <;> grind

end Formula

/-- groups contains the lengths of consecutive outer EE binders. -/
structure Source (C H V : Type) where
  groups : List Nat
  layout : Layout H V
  body : Formula C H V
  resolved : groups.sum = layout.count

structure Compiled (src : Source C H V) where
  box : Box C H V
  nonempty : 0 < src.layout.count
  supported : src.body.decompose.supported = true
  initPresent : src.body.decompose.inits ≠ []
  uniqueBox : src.body.decompose.boxes = [box]
  covers : box.Covers src.layout

noncomputable def compile (src : Source C H V) : Option (Compiled src) := by
  classical
  match hb : src.body.decompose.boxes with
  | [b] =>
    exact if ok : 0 < src.layout.count ∧ src.body.decompose.supported = true ∧
        src.body.decompose.inits ≠ [] ∧ b.Covers src.layout then
      some ⟨b,ok.1,ok.2.1,ok.2.2.1,hb,ok.2.2.2⟩
    else none
  | _ => exact none

theorem compile_iff (src : Source C H V) :
    (∃ v, compile src = some v) ↔
    0 < src.layout.count ∧ src.body.decompose.supported = true ∧
    src.body.decompose.inits ≠ [] ∧
    ∃ b, src.body.decompose.boxes = [b] ∧ b.Covers src.layout := by
  constructor
  · rintro ⟨v,_⟩
    exact ⟨v.nonempty,v.supported,v.initPresent,v.box,v.uniqueBox,v.covers⟩
  · rintro ⟨h,s,i,b,u,c⟩
    unfold compile
    split
    · rename_i b' eq
      rw [u] at eq
      cases eq
      simp [h,s,i,c]
    · grind

namespace Compiled
variable {src : Source C H V} (v : Compiled src)

theorem compiled : compile src = some v := by
  obtain ⟨w,hw⟩ := (compile_iff src).mpr
    ⟨v.nonempty,v.supported,v.initPresent,v.box,v.uniqueBox,v.covers⟩
  have eq := w.uniqueBox.symm.trans v.uniqueBox
  cases w
  cases v
  cases eq
  exact hw

def spec : Spec C H where
  init c h := ∀ p ∈ src.body.decompose.inits, p c h = true
  inv c h := ∀ p ∈ src.body.decompose.invs, p c h = true
  next := v.box.next
  same c h d := v.box.Unchanged src.layout c h d h
  refl _ _ _ _ := rfl

theorem square (c h d k) : v.spec.Square c h d k ↔
    v.box.next c h d k ∨ v.box.Unchanged src.layout c h d k := by
  rw [v.box.unique_stutter src.layout v.covers]
  rfl

theorem all_inv (b : Block H) (c : C) :
    b.all (v.spec.inv c) ↔ ∀ p ∈ src.body.decompose.invs, b.all (fun h => p c h) := by
  induction b with
  | one => rfl
  | snoc b h ih =>
    rw [Block.all, ih]
    simp only [Block.all,spec]
    grind

theorem semantics (x : Nat → C) (b : Nat → Block H) :
    src.body.Holds src.layout x b ↔ Satisfies v.spec x b := by
  have eq : v.spec.Square =
      fun c h d k => v.box.next c h d k ∨ v.box.Unchanged src.layout c h d k :=
    funext fun c => funext fun h => funext fun d => funext fun k => propext (v.square c h d k)
  rw [Formula.split_correct,v.uniqueBox,Satisfies,eq]
  simp only [v.supported,true_and,List.forall_mem_singleton,Always,v.all_inv]
  exact and_congr Iff.rfl (and_congr ⟨fun h n p hp => h p hp n,fun h p hp n => h n p hp⟩ Iff.rfl)

end Compiled
end EE
