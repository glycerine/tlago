import EE.Queue

namespace EE

/-- The fingerprint premise needed by TLC, restricted to the chosen state
space. Concrete states and extended states have separate tables. -/
structure Fingerprint (C H : Type) where
  fp : C → H → UInt64
  faithful : ∀ {c d h k}, fp c h = fp d k → c = d ∧ h = k

namespace Key

abbrev Byte := Fin 256

def leBytes : Nat → Nat → List Byte
  | 0, _ => []
  | n+1, x => ⟨x % 256, Nat.mod_lt _ (by decide)⟩ :: leBytes n (x / 256)

theorem le_length (n x) : (leBytes n x).length = n := by
  induction n generalizing x <;> simp_all [leBytes]

theorem le_inj (n x y : Nat) (hx : x < 256^n) (hy : y < 256^n)
    (e : leBytes n x = leBytes n y) : x = y := by
  induction n generalizing x y with
  | zero => simp at hx hy; omega
  | succ n ih =>
    simp only [leBytes, List.cons.injEq] at e
    have low := congrArg Fin.val e.1
    simp only [Nat.pow_succ] at hx hy
    have high := ih (x/256) (y/256) (by omega) (by omega) e.2
    dsimp at low
    omega

def encode (xs : List UInt64) := xs.flatMap fun x => leBytes 8 x.toNat

theorem encode_inj {xs ys} (h : encode xs = encode ys) : xs = ys := by
  induction xs generalizing ys with
  | nil => cases ys <;> simp_all [encode,leBytes]
  | cons x xs ih =>
    cases ys with
    | nil => simp [encode,leBytes] at h
    | cons y ys =>
      change leBytes 8 x.toNat ++ encode xs = leBytes 8 y.toNat ++ encode ys at h
      have size : (leBytes 8 x.toNat).length = (leBytes 8 y.toNat).length := by simp [le_length]
      have e := le_inj 8 x.toNat y.toNat x.toNat_lt y.toNat_lt (List.append_inj_left h size)
      rw [ih (List.append_inj_right h size), UInt64.toNat_inj.mp e]

/-- The seen map as a set of words. Its enumeration order is immaterial. -/
def distinct : List UInt64 → List UInt64
  | [] => []
  | x :: xs => if x ∈ distinct xs then distinct xs else x :: distinct xs

@[simp] theorem mem_distinct {x xs} : x ∈ distinct xs ↔ x ∈ xs := by
  induction xs with
  | nil => simp [distinct]
  | cons a xs ih =>
    rw [distinct]
    split <;> simp_all <;> grind

theorem distinct_nodup (xs) : (distinct xs).Nodup := by
  induction xs with
  | nil => simp [distinct]
  | cons a xs ih =>
    rw [distinct]
    split
    · exact ih
    · exact List.nodup_cons.mpr ⟨by assumption, ih⟩

def canonical (xs) := (distinct xs).mergeSort (fun x y => decide (x ≤ y))

@[simp] theorem mem_canonical {x xs} : x ∈ canonical xs ↔ x ∈ xs := by
  simp [canonical]

theorem ordered (xs) : (canonical xs).Pairwise (· ≤ ·) := by
  have h := List.pairwise_mergeSort (le := fun x y : UInt64 => decide (x ≤ y))
    (by simp only [decide_eq_true_eq]; exact fun _ _ _ => UInt64.le_trans)
    (by simp only [Bool.or_eq_true,decide_eq_true_eq]; exact UInt64.le_total) (distinct xs)
  simpa only [canonical,decide_eq_true_eq] using h

theorem canonical_eq {xs ys} : canonical xs = canonical ys ↔ ∀ w, w ∈ xs ↔ w ∈ ys := by
  constructor
  · intro e w
    rw [← mem_canonical, e, mem_canonical]
  · intro h
    have nd : ∀ l, (canonical l).Nodup :=
      fun l => (List.mergeSort_perm (distinct l) _).nodup_iff.mpr (distinct_nodup _)
    apply List.Perm.eq_of_pairwise (fun _ _ _ _ => UInt64.le_antisymm) (ordered xs) (ordered ys)
    exact (List.perm_ext_iff_of_nodup (nd xs) (nd ys)).mpr (by simpa using h)

variable {C H : Type} (f : Fingerprint C H)
def key (c : C) (xs : List H) := encode (canonical (xs.map (f.fp c)))

theorem eq_iff {c d : C} {xs ys : List H} :
    key f c xs = key f d ys ↔
    (xs = [] ∧ ys = []) ∨ (c = d ∧ ∀ h, h ∈ xs ↔ h ∈ ys) := by
  constructor
  · intro e
    have h := canonical_eq.mp (encode_inj e)
    cases xs with
    | nil =>
      cases ys with
      | nil => exact .inl ⟨rfl,rfl⟩
      | cons y => specialize h (f.fp d y); simp at h
    | cons x xs =>
      have cross : ∀ a ∈ x::xs, ∃ b ∈ ys, f.fp d b = f.fp c a :=
        fun a ha => List.mem_map.mp ((h _).mp (List.mem_map_of_mem ha))
      obtain ⟨_, _, eq⟩ := cross x List.mem_cons_self
      refine .inr ⟨(f.faithful eq.symm).1, fun a => ⟨fun ha => ?_, fun ha => ?_⟩⟩
      · obtain ⟨b,hb,he⟩ := cross a ha
        exact (f.faithful he).2 ▸ hb
      · obtain ⟨b,hb,he⟩ := List.mem_map.mp ((h _).mpr (List.mem_map_of_mem ha))
        exact (f.faithful he).2 ▸ hb
  · rintro (⟨rfl,rfl⟩|⟨rfl,h⟩)
    · rfl
    · apply congrArg encode
      apply canonical_eq.mpr
      simp only [List.mem_map,h,implies_true]

def subsets : List H → List (List H)
  | [] => [[]]
  | x::xs => subsets xs ++ (subsets xs).map (x :: ·)

theorem filter_subset (p : H → Bool) (xs : List H) : xs.filter p ∈ subsets xs := by
  induction xs with
  | nil => simp [subsets]
  | cons x xs ih =>
    rw [subsets, List.filter_cons]
    split
    · exact List.mem_append_right _ (List.mem_map_of_mem ih)
    · exact List.mem_append_left _ ih

def keys [Small C] [Small H] :=
  (Small.all (α := C)).flatMap fun c => (subsets Small.all).map (key f c)

theorem finite [Small C] [Small H] (c : C) (xs : List H) : key f c xs ∈ keys f := by
  classical
  apply List.mem_flatMap.mpr
  refine ⟨c, Small.covers c, List.mem_map.mpr ⟨_, filter_subset (fun x => decide (x ∈ xs)) _, ?_⟩⟩
  exact (eq_iff f).mpr (.inr ⟨rfl,by simp [Small.covers]⟩)

end Key
end EE
