import EE.Hiding

namespace EE.Fairness

variable {C H A : Type} {G : Graph C A} {s : Spec C H}

/-- The implementation can impose a predicate on the entire infinite
behavior. This statement allows arbitrary assumptions, including WF and SF
of actions outside Next. -/
def FairRefines (G : Graph C A) (s : Spec C H) (fair : (Nat → C) → Prop) :=
  ∀ x, Behavior G x → fair x → ∃ b, Satisfies s x b

/-- Only prefixes admitting a fair continuation have to survive. -/
def LivePrefixes (G : Graph C A) (s : Spec C H) (fair : (Nat → C) → Prop) :=
  ∀ x, Behavior G x → fair x → ∀ n, ∃ h, Compact.Past s x n h

theorem implementation [Small H] (fair : (Nat → C) → Prop) :
    LivePrefixes G s fair ↔ FairRefines G s fair := by
  constructor
  · intro live x beh ok
    exact expansion.mp (Compact.infinite s x (live x beh ok))
  · intro ref x beh ok n
    obtain ⟨y,init,moves⟩ := expansion.mpr (ref x beh ok)
    have past (k : Nat) : Compact.Past s x k (y k) := by
      induction k with
      | zero => exact init
      | succ j ih => exact ⟨y j,ih,moves j⟩
    exact ⟨y n, past n⟩

/-- Machine closure means every finite part of a behavior has some fair
extension. The original finite safety search then suffices unchanged. -/
theorem machineClosed [Small H] (fair : (Nat → C) → Prop)
    (closed : ∀ x, Behavior G x → ∀ n, ∃ z, Behavior G z ∧ fair z ∧ ∀ i ≤ n, x i = z i)
    {g : Generator s} {f : Fingerprint C H} {r} (e : g.Search f G r) :
    (∃ l, r = .ok l) ↔ FairRefines G s fair := by
  rw [search_iff_hiding e]
  constructor
  · exact fun h x b _ => h x b
  · intro ref x beh
    apply expansion.mp
    apply Compact.infinite
    intro n
    obtain ⟨z,b,ok,agree⟩ := closed x beh n
    obtain ⟨h,p⟩ := (implementation fair).mpr ref z b ok n
    exact ⟨h,past_agree (fun i le => (agree i le).symm) p⟩

def Often (p : Nat → Prop) := ∀ n, ∃ j ≥ n, p j

def Obligation (strong : Bool) (enabled taken : Nat → Prop) :=
  if strong then (Often enabled → Often taken)
  else Often (fun j => ¬enabled j) ∨ Often taken

/-- Source and edge events on a repeated finite walk. The finite stem
cannot change any fairness verdict. -/
def OnLoop (stem period : Nat) (p : Nat → Prop) :=
  ∃ j, stem ≤ j ∧ j < stem + period ∧ p j

theorem repeats {stem period : Nat} (pos : period > 0) {p : Nat → Prop}
    (rep : ∀ j ≥ stem, p (j+period) ↔ p j) :
    Often p ↔ OnLoop stem period p := by
  constructor
  · intro often
    obtain ⟨j,le,hit⟩ := often stem
    induction j using Nat.strongRecOn with
    | ind j ih =>
      by_cases last : j < stem + period
      · exact ⟨j,le,last,hit⟩
      · apply ih (j-period) (by omega) (by omega)
        exact (rep _ (by omega : j-period ≥ stem)).mp (by rwa [Nat.sub_add_cancel (by omega)])
  · rintro ⟨j,le,_,hit⟩ n
    induction n with
    | zero => exact ⟨j,Nat.zero_le _,hit⟩
    | succ n ih =>
      obtain ⟨i,hi,h⟩ := ih
      by_cases b : n < j
      · exact ⟨j,b,hit⟩
      · exact ⟨i+period,by omega,(rep i (by omega)).mpr h⟩

/-- Per-bit criterion used in fairMarks.accepts. Enabled is accumulated
only for SF. A disabled source counts as a hit only for WF. -/
theorem marks {stem period : Nat} (pos : period > 0) (strong : Bool)
    {enabled taken : Nat → Prop}
    (en : ∀ j ≥ stem, enabled (j+period) ↔ enabled j)
    (act : ∀ j ≥ stem, taken (j+period) ↔ taken j) :
    Obligation strong enabled taken ↔
      ((strong = false ∨ OnLoop stem period enabled) →
        (OnLoop stem period taken ∨
          (strong = false ∧ OnLoop stem period (fun j => ¬enabled j)))) := by
  have dis : ∀ j ≥ stem, (¬enabled (j+period)) ↔ ¬enabled j :=
    fun j h => not_congr (en j h)
  cases strong <;> simp [Obligation,repeats pos en,repeats (p := fun j => ¬enabled j) pos dis,repeats pos act,or_comm]

/-- Case 3. The only switch is irreversible. If toggles require waiting,
no single run toggling infinitely often can satisfy fairness of Switch,
even if switches can occur arbitrarily late in different executions. -/
theorem noPatchwork {wait toggle switch : Nat → Prop}
    (guarded : ∀ n, toggle n → wait n)
    (irreversible : ∀ n, ¬wait n → ¬wait (n+1))
    (leaves : ∀ n, switch n → ¬wait (n+1))
    (progress : Often toggle) : ¬Obligation false wait switch := by
  have always (n : Nat) : wait n := by
    obtain ⟨j,le,h⟩ := progress n
    apply Classical.byContradiction
    intro off
    have gone : ¬wait j := by
      clear h
      induction le with
      | refl => exact off
      | step _ ih => exact irreversible _ ih
    exact gone (guarded j h)
  intro fair
  rcases (show Often (fun j => ¬wait j) ∨ Often switch from fair) with dis|act
  · obtain ⟨j,_,h⟩ := dis 0
    exact h (always j)
  · obtain ⟨j,_,h⟩ := act 0
    exact leaves j h (always _)


/- Paths classified by their hidden endpoints, the exact SF enables,
and the set of collected marks. -/
namespace Profile
variable {B : Type}

abbrev Bits (B : Type) := B → Prop
abbrev Paths (H B : Type) := H → H → Bits B → Bits B → Prop

def join (u v : Bits B) : Bits B := fun i => u i ∨ v i

def concat (p q : Paths H B) : Paths H B :=
  fun a c en marks => ∃ b u v x y, p a b u x ∧ q b c v y ∧ en = join u v ∧ marks = join x y

structure Summary (H B : Type) where
  edge : H → H → Bits B → Prop
  hit : H → H → Bits B → Bits B

def summarize (p : Paths H B) : Summary H B where
  edge a b u := ∃ x, p a b u x
  hit a b u i := ∃ x, p a b u x ∧ x i

def compose (p q : Summary H B) : Summary H B where
  edge a c en := ∃ b u v, p.edge a b u ∧ q.edge b c v ∧ en = join u v
  hit a c en i := ∃ b u v, p.edge a b u ∧ q.edge b c v ∧ en = join u v ∧
    (p.hit a b u i ∨ q.hit b c v i)

/-- Each reported bit has an actual path with these endpoints and
these SF enables. No joint realization of all bits on one lap is assumed. -/
theorem compose_exact (p q : Paths H B) :
    summarize (concat p q) = compose (summarize p) (summarize q) := by
  unfold summarize compose
  congr 1
  · funext a c en
    apply propext
    constructor
    · rintro ⟨_,b,u,v,x,y,l,r,e,_⟩
      exact ⟨b,u,v,⟨x,l⟩,⟨y,r⟩,e⟩
    · rintro ⟨b,u,v,⟨x,l⟩,⟨y,r⟩,e⟩
      exact ⟨join x y,b,u,v,x,y,l,r,e,rfl⟩
  · funext a c en i
    apply propext
    constructor
    · rintro ⟨_,⟨b,u,v,x,y,l,r,e,rfl⟩,hit⟩
      refine ⟨b,u,v,⟨x,l⟩,⟨y,r⟩,e,?_⟩
      exact Or.imp (fun h => ⟨x,l,h⟩) (fun h => ⟨y,r,h⟩) hit
    · rintro ⟨b,u,v,⟨x,l⟩,⟨y,r⟩,e,⟨z,t,h⟩|⟨z,t,h⟩⟩
      · exact ⟨join z y,⟨b,u,v,z,y,t,r,e,rfl⟩,Or.inl h⟩
      · exact ⟨join x z,⟨b,u,v,x,z,l,t,e,rfl⟩,Or.inr h⟩
end Profile

/-- In an SCC with no internal action hit, every strongly fair suffix
must eventually avoid enabling edges. This justifies the SF pruning step. -/
theorem pruneStrong {enabled taken : Nat → Prop}
    (fair : Obligation true enabled taken) (missing : ¬ Often taken) :
    ∃ n, ∀ j ≥ n, ¬ enabled j := by
  have h : ¬ Often enabled := fun en => missing (fair en)
  simp only [Often, Classical.not_forall, not_exists, not_and] at h
  exact h

end EE.Fairness
