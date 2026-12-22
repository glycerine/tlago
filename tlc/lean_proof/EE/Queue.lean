import Std

namespace EE

/-- A finite list covering the full domain. Repetitions are harmless. -/
class Small (α : Type) where
  all : List α
  covers : ∀ x, x ∈ all

/-- FIFO traversal. Values can carry arbitrarily long traces. Only the range
of the key has to be finite. -/
structure Machine (α K : Type) where
  key : α → K
  next : α → List α
  bad : α → Bool

inductive Result (α : Type) where
  | ok (visited : List α)
  | fail (node : α)

namespace Machine
variable {α K : Type} (m : Machine α K)

/-- The first two lists partition the insertion-ordered seen table into
processed and pending representatives. The last list is the current batch
of visits (roots, or the successors of the just-dequeued node). -/
inductive Exec : List α → List α → List α → Result α → Prop where
  | stop : Exec d [] [] (.ok d)
  | pop : Exec (d ++ [x]) q (m.next x) r → Exec d (x :: q) [] r
  | fail : m.bad x = true → Exec d q (x :: xs) (.fail x)
  | skip : m.bad x = false → m.key x ∈ (d ++ q).map m.key →
      Exec d q xs r → Exec d q (x :: xs) r
  | push : m.bad x = false → m.key x ∉ (d ++ q).map m.key →
      Exec d (q ++ [x]) xs r → Exec d q (x :: xs) r

/-- Finite key space, even when the node type itself is infinite. -/
def Bound := ∃ keys : List K, ∀ x, m.key x ∈ keys

/-- Total traversal returning its execution proof. The key bound is a
proof argument. No power set needs to be materialized at run time. -/
def execute [DecidableEq K] (b : m.Bound) (d q t : List α)
    (nd : ((d ++ q).map m.key).Nodup) : {r // m.Exec d q t r} := by
  cases t with
  | nil =>
    cases q with
    | nil => exact ⟨_, .stop⟩
    | cons x q =>
      obtain ⟨r, hr⟩ := execute b (d ++ [x]) q (m.next x) (by simpa using nd)
      exact ⟨r, .pop hr⟩
  | cons x xs =>
    cases hb : m.bad x with
    | true => exact ⟨_, .fail hb⟩
    | false =>
      by_cases h : m.key x ∈ (d ++ q).map m.key
      · obtain ⟨r, hr⟩ := execute b d q xs nd
        exact ⟨r, .skip hb h hr⟩
      · have nd' : ((d ++ (q ++ [x])).map m.key).Nodup := by
          rw [← List.append_assoc, List.map_append, List.map_singleton]
          exact (List.perm_append_singleton _ _).nodup_iff.mpr (List.nodup_cons.mpr ⟨h,nd⟩)
        have len := nd'.length_le_of_subset (l₂ := b.choose) (by
          intro k hk
          obtain ⟨y,_,rfl⟩ := List.mem_map.mp hk
          exact b.choose_spec y)
        simp only [List.length_map, List.length_append, List.length_singleton] at len
        obtain ⟨r, hr⟩ := execute b d (q ++ [x]) xs nd'
        exact ⟨r, .push hb h hr⟩
termination_by (b.choose.length - (d.length + q.length), q.length, t.length)
decreasing_by
  all_goals subst_vars; simp_wf
  · simp only [Nat.add_right_comm d.length 1]; apply Prod.Lex.right; apply Prod.Lex.left; simp
  · apply Prod.Lex.right; apply Prod.Lex.right; simp
  · apply Prod.Lex.left; simp at len ⊢; omega

/-- An executable reading of the same rules. Fuel counts individual
operations, including rejected duplicates. None means more fuel is needed. -/
def run [DecidableEq K] : Nat → List α → List α → List α → Option (Result α)
  | 0, _, _, _ => none
  | _+1, d, [], [] => some (.ok d)
  | n+1, d, x::q, [] => run n (d ++ [x]) q (m.next x)
  | n+1, d, q, x::xs =>
    if m.bad x then some (.fail x)
    else if m.key x ∈ (d ++ q).map m.key then run n d q xs
    else run n d (q ++ [x]) xs

variable {m : Machine α K} {d q t : List α} {r : Result α}

theorem Exec.eventually [DecidableEq K] (e : m.Exec d q t r) :
    ∃ n, ∀ k ≥ n, m.run k d q t = some r := by
  induction e with
  | stop => exact ⟨1, fun k hk => by cases k <;> simp_all [run]⟩
  | fail h => exact ⟨1, fun k hk => by cases k <;> simp_all [run]⟩
  | pop _ ih | skip _ _ _ ih | push _ _ _ ih =>
    obtain ⟨n,hn⟩ := ih
    refine ⟨n+1, ?_⟩
    rintro (_|k) hk
    · omega
    · simp_all only [run, Bool.false_eq_true, ↓reduceIte]
      exact hn k (by omega)

theorem run_exec [DecidableEq K] {n} (h : m.run n d q t = some r) : m.Exec d q t r := by
  induction n generalizing d q t with
  | zero => simp [run] at h
  | succ n ih =>
    cases t with
    | nil =>
      cases q with
      | nil => simp [run] at h; subst r; exact .stop
      | cons => exact .pop (ih (by simpa only [run] using h))
    | cons x xs =>
      rw [run] at h
      split at h
      · rename_i hb; cases h; exact .fail hb
      · rename_i hb
        have hf := Bool.eq_false_iff.mpr hb
        split at h
        · exact .skip hf (by assumption) (ih h)
        · exact .push hf (by assumption) (ih h)

theorem Exec.unique {r'} (e : m.Exec d q t r) (e' : m.Exec d q t r') : r = r' := by
  classical
  obtain ⟨n,hn⟩ := e.eventually
  obtain ⟨k,hk⟩ := e'.eventually
  exact Option.some.inj ((hn (max n k) (by omega)).symm.trans (hk _ (by omega)))

variable (m)
inductive Reach (roots : List α) : α → Prop where
  | root : x ∈ roots → Reach roots x
  | edge : Reach roots x → y ∈ m.next x → Reach roots y

def Safe (roots : List α) := ∀ x, m.Reach roots x → m.bad x = false

variable {m} {roots : List α}

/-- Every retained representative and every reported counterexample came
from the traversal. Nothing marked bad can enter the seen table. -/
theorem Exec.sound (e : m.Exec d q t r)
    (s : ∀ x ∈ d ++ q, m.Reach roots x ∧ m.bad x = false)
    (u : ∀ x ∈ t, m.Reach roots x) :
    match (generalizing := false) r with
    | .ok l => ∀ x ∈ l, m.Reach roots x ∧ m.bad x = false
    | .fail x => m.Reach roots x ∧ m.bad x = true := by
  induction e with
  | stop => simpa using s
  | pop _ ih =>
    apply ih (by simpa using s)
    exact fun _ h => .edge (s _ (List.mem_append_right _ List.mem_cons_self)).1 h
  | fail h => exact ⟨u _ List.mem_cons_self,h⟩
  | skip _ _ _ ih => exact ih s (fun _ h => u _ (List.mem_cons_of_mem _ h))
  | push hb _ _ ih =>
    apply ih _ (fun _ h => u _ (List.mem_cons_of_mem _ h))
    intro y hy
    rw [← List.append_assoc,List.mem_append,List.mem_singleton] at hy
    rcases hy with h|rfl
    · exact s _ h
    · exact ⟨u _ List.mem_cons_self,hb⟩

/-- At exhaustion, every visit has a representative and every retained
representative except those processed before entry has had its edges visited. -/
theorem Exec.closed (e : m.Exec d q t r) {l} (he : r = .ok l) :
    (d ++ q ⊆ l) ∧
    (∀ x ∈ t, m.key x ∈ l.map m.key) ∧
    (∀ x ∈ l, x ∈ d ∨ ∀ y ∈ m.next x, m.key y ∈ l.map m.key) := by
  induction e with
  | stop => cases he; simp; grind
  | fail => cases he
  | pop _ ih =>
    obtain ⟨sub, batch, rest⟩ := ih he
    refine ⟨by simpa using sub, by simp, ?_⟩
    intro x hx
    rcases rest x hx with h|h
    · simp only [List.mem_append,List.mem_singleton] at h
      rcases h with h|rfl
      · exact .inl h
      · exact .inr batch
    · exact .inr h
  | skip _ present _ ih =>
    obtain ⟨sub, batch, rest⟩ := ih he
    refine ⟨sub, ?_, rest⟩
    intro y hy
    rcases List.mem_cons.mp hy with rfl|h
    · exact List.map_subset _ sub present
    · exact batch _ h
  | push _ _ _ ih =>
    obtain ⟨sub,batch,rest⟩ := ih he
    rw [← List.append_assoc] at sub
    refine ⟨fun _ h => sub (List.mem_append_left _ h), ?_, rest⟩
    intro y hy
    rcases List.mem_cons.mp hy with rfl|h
    · exact List.mem_map_of_mem (sub (List.mem_append_right _ List.mem_cons_self))
    · exact batch _ h

/-- Key equality has to preserve error status and possible successor keys. -/
structure Compatible (m : Machine α K) : Prop where
  bad : ∀ x y, m.key x = m.key y → m.bad x = m.bad y
  next : ∀ x y, m.key x = m.key y → m.bad x = false →
    ∀ z ∈ m.next x, ∃ w ∈ m.next y, m.key w = m.key z

theorem Exec.complete {l} (e : m.Exec [] [] roots (.ok l)) (sim : m.Compatible) :
    ∀ x, m.Reach roots x → ∃ y ∈ l, m.key y = m.key x ∧ m.bad y = false := by
  obtain ⟨_,batch,rest⟩ := e.closed rfl
  have safe : ∀ x ∈ l, m.Reach roots x ∧ m.bad x = false :=
    e.sound (by simp) (fun _ h => .root h)
  intro x hx
  induction hx with
  | root h =>
    obtain ⟨y,hy,eq⟩ := List.mem_map.mp (batch _ h)
    exact ⟨y,hy,eq,(safe y hy).2⟩
  | @edge x z _ hz ih =>
    obtain ⟨y,hy,eq,hb⟩ := ih
    obtain ⟨w,hw,we⟩ := sim.next x y eq.symm ((sim.bad x y eq.symm).trans hb) z hz
    obtain ⟨v,hv,ve⟩ := List.mem_map.mp ((rest y hy).resolve_left (by simp) w hw)
    exact ⟨v,hv,ve.trans we,(safe v hv).2⟩

theorem Exec.correct (e : m.Exec [] [] roots r) (sim : m.Compatible) :
    (∃ l, r = .ok l) ↔ m.Safe roots := by
  cases r with
  | ok l =>
    refine ⟨fun _ x hx => ?_, fun _ => ⟨l,rfl⟩⟩
    obtain ⟨y,_,eq,hb⟩ := e.complete sim x hx
    exact (sim.bad _ _ eq.symm).trans hb
  | fail x =>
    have h : m.Reach roots x ∧ m.bad x = true := e.sound (by simp) (fun _ h => .root h)
    simp [show ¬ m.Safe roots from fun hs => by have := hs _ h.1; simp_all]

end Machine
end EE
