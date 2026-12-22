import EE.Search

namespace EE
variable {C H A : Type}

def Behavior (G : Graph C A) (x : Nat → C) :=
  x 0 ∈ G.initial ∧ ∀ n, x n = x (n+1) ∨ ∃ a, (a,x (n+1)) ∈ G.edges (x n)

/-- One assignment stream for the entire behavior. At time n, the hidden
tuple is sampled after a finite block of inserted hidden-only steps. Each
Move includes the actual visible transition and the next finite block. -/
def Witness (s : Spec C H) (x : Nat → C) (y : Nat → H) :=
  s.Start (x 0) (y 0) ∧ ∀ n, s.Move (x n) (y n) (x (n+1)) (y (n+1))

def Refines (G : Graph C A) (s : Spec C H) :=
  ∀ x, Behavior G x → ∃ y, Witness s x y

namespace Compact

/-- Finite branching argument. If finitely many options cover arbitrarily
large depths, one option covers arbitrarily large depths on its own. -/
theorem unbounded {α : Type} (l : List α) (p : α → Nat → Prop)
    (h : ∀ k, ∃ a ∈ l, ∃ n ≥ k, p a n) :
    ∃ a ∈ l, ∀ k, ∃ n ≥ k, p a n := by
  induction l with
  | nil => simp at h
  | cons a l ih =>
    by_cases b : ∀ k, ∃ n ≥ k, p a n
    · exact ⟨a,List.mem_cons_self,b⟩
    simp only [Classical.not_forall,not_exists,not_and] at b
    obtain ⟨limit,no⟩ := b
    have tail : ∀ k, ∃ a ∈ l, ∃ n ≥ k, p a n := by
      intro k
      obtain ⟨z,hz,n,hn,r⟩ := h (max k limit)
      rcases List.mem_cons.mp hz with rfl|inTail
      · exact False.elim (no n (by omega) r)
      · exact ⟨z,inTail,n,by omega,r⟩
    obtain ⟨z,hz,r⟩ := ih tail
    exact ⟨z,List.mem_cons_of_mem _ hz,r⟩

variable (s : Spec C H) (x : Nat → C)

/-- An ordinary finite witness ending at time n. -/
def Past : Nat → H → Prop
  | 0,h => s.Start (x 0) h
  | n+1,k => ∃ h, Past n h ∧ s.Move (x n) h (x (n+1)) k

/-- A finite extension of a fixed choice at time n by exactly k moves. -/
def Future (n : Nat) (h : H) (k : Nat) : Prop :=
  match k with
  | 0 => True
  | k+1 => ∃ j, s.Move (x n) h (x (n+1)) j ∧ Future (n+1) j k

def Viable (n : Nat) (h : H) := ∀ k, ∃ m ≥ k, Future s x n h m

theorem splitPath (n k : Nat) (h : ∃ a, Past s x (n+k) a) :
    ∃ a, Past s x n a ∧ Future s x n a k := by
  induction k generalizing n with
  | zero =>
    obtain ⟨a,ha⟩ := h
    exact ⟨a,ha,trivial⟩
  | succ k ih =>
    rw [show n + (k+1) = n+1 + k by omega] at h
    obtain ⟨b,⟨a,ha,step⟩,rest⟩ := ih (n+1) h
    exact ⟨a,ha,b,step,rest⟩

variable [Small H]

theorem startChoice (all : ∀ n, ∃ h, Past s x n h) :
    ∃ h, s.Start (x 0) h ∧ Viable s x 0 h := by
  obtain ⟨a,_,good⟩ := unbounded Small.all
    (fun a k => s.Start (x 0) a ∧ Future s x 0 a k) (by
      intro k
      obtain ⟨a,h,f⟩ := splitPath s x 0 k (all _)
      exact ⟨a,Small.covers a,k,(Nat.le_refl _),h,f⟩)
  obtain ⟨_,_,h,_⟩ := good 0
  refine ⟨a,h,fun k => ?_⟩
  obtain ⟨m,hm,_,f⟩ := good k
  exact ⟨m,hm,f⟩

theorem nextChoice (n : Nat) (a : H) (v : Viable s x n a) :
    ∃ b, s.Move (x n) a (x (n+1)) b ∧ Viable s x (n+1) b := by
  obtain ⟨b,_,good⟩ := unbounded Small.all
    (fun b k => s.Move (x n) a (x (n+1)) b ∧ Future s x (n+1) b k) (by
      intro k
      obtain ⟨m,hm,f⟩ := v (k+1)
      cases m with
      | zero => omega
      | succ m =>
        obtain ⟨b,hb,rest⟩ := f
        exact ⟨b,Small.covers b,m,by omega,hb,rest⟩)
  obtain ⟨_,_,step,_⟩ := good 0
  refine ⟨b,step,fun k => ?_⟩
  obtain ⟨m,hm,_,f⟩ := good k
  exact ⟨m,hm,f⟩

theorem infinite (all : ∀ n, ∃ h, Past s x n h) : ∃ y, Witness s x y := by
  obtain ⟨a,start,va⟩ := startChoice s x all
  let pick (n : Nat) (u : {h // Viable s x n h}) : {h // Viable s x (n+1) h} :=
    ⟨(nextChoice s x n u.val u.property).choose,
     (nextChoice s x n u.val u.property).choose_spec.2⟩
  let w : (n : Nat) → {h // Viable s x n h} := Nat.rec ⟨a,va⟩ pick
  exact ⟨fun n => (w n).val, start, fun n =>
    (nextChoice s x n _ (w n).property).choose_spec.1⟩

end Compact

open Compact
variable {G : Graph C A} {s : Spec C H}

theorem PrefixInclusion.refines [Small H] (inc : PrefixInclusion G s) : Refines G s := by
  intro x beh
  have compress (n : Nat) : ∃ t : Trace C A, t.Valid G ∧ t.last = x n ∧
      ∀ h, t.Matches s h → Past s x n h := by
    induction n with
    | zero => exact ⟨.first (x 0),beh.1,rfl,fun _ h => h⟩
    | succ n ih =>
      obtain ⟨t,v,last,matchPast⟩ := ih
      rcases beh.2 n with eq|⟨a,e⟩
      · refine ⟨t,v,last.trans eq,fun h hh => ⟨h,matchPast h hh,?_⟩⟩
        rw [← eq,← last]
        exact s.stutter (Trace.validEnd hh)
      · rw [← last] at e
        refine ⟨.snoc t a (x (n+1)),⟨v,e⟩,rfl,?_⟩
        rintro h ⟨k,hk,m⟩
        exact ⟨k,matchPast k hk,last ▸ m⟩
  apply infinite
  intro n
  obtain ⟨t,v,_,liftPast⟩ := compress n
  obtain ⟨h,hh⟩ := inc t v
  exact ⟨h,liftPast h hh⟩

theorem past_agree {x z : Nat → C} {n : Nat} {h : H}
    (eq : ∀ i ≤ n, x i = z i) (p : Past s x n h) : Past s z n h := by
  induction n generalizing h with
  | zero => simpa only [Past,eq 0 (by omega)] using p
  | succ n ih =>
    obtain ⟨a,r,m⟩ := p
    exact ⟨a,ih (fun i hi => eq i (by omega)) r, by rw [← eq n (by omega),← eq (n+1) (Nat.le_refl _)]; exact m⟩

/-- Extend a finite concrete prefix to a behavior by stuttering forever.
This also covers deadlocks, without a totality premise on the graph. -/
theorem Trace.extend (t : Trace C A) (v : t.Valid G) (s : Spec C H) :
    ∃ (x : Nat → C) (n : Nat), Behavior G x ∧ x n = t.last ∧
      ∀ h, Past s x n h → t.Matches s h := by
  induction t with
  | first c => exact ⟨fun _ => c,0,⟨v,fun _ => .inl rfl⟩,rfl,fun _ h => h⟩
  | snoc t a d ih =>
    obtain ⟨x,n,b,last,liftPast⟩ := ih v.1
    let z (i : Nat) := if i ≤ n then x i else d
    have agree : ∀ i ≤ n, z i = x i := fun i hi => by simp [z,hi]
    have endAt : z (n+1) = d := by simp [z,show ¬ n+1 ≤ n by omega]
    refine ⟨z,n+1,⟨by rw [agree 0 (by omega)]; exact b.1, ?_⟩, endAt, ?_⟩
    · intro i
      if hi : i < n then
        rw [agree i (by omega),agree (i+1) (by omega)]
        exact b.2 i
      else if eq : i = n then
        subst i
        rw [agree n (Nat.le_refl _),endAt,last]
        exact .inr ⟨a,v.2⟩
      else
        exact .inl (by simp [z,show ¬i ≤ n by omega,show ¬i+1 ≤ n by omega])
    · rintro h ⟨k,hk,m⟩
      rw [agree n (Nat.le_refl _),endAt,last] at m
      exact ⟨k,liftPast k (past_agree agree hk),m⟩

theorem Refines.finite (r : Refines G s) : PrefixInclusion G s := by
  intro t ht
  obtain ⟨x,n,b,_,liftPast⟩ := t.extend ht s
  obtain ⟨y,init,step⟩ := r x b
  have h (i : Nat) : Past s x i (y i) := by
    induction i with
    | zero => exact init
    | succ j ih => exact ⟨y j,ih,step j⟩
  exact ⟨_,liftPast _ (h n)⟩

theorem search_iff_refines [Small H] {g : Generator s} {f : Fingerprint C H}
    {r} (e : g.Search f G r) : (∃ l, r = .ok l) ↔ Refines G s :=
  (g.correct f G e).trans ⟨PrefixInclusion.refines,Refines.finite⟩

end EE
