import EE.Runner

namespace EE.Machine

variable {α K : Type} [DecidableEq K] (m : Machine α K)

/-- The inner Go loop keeps just one growing slice and an index. The
pending callback list is drained before the next iteration. Membership
in the slice's keys represents witnesses.seen. -/
def scan : Nat → List α → Nat → List α → Option (Result α)
  | 0, _, _, _ => none
  | n+1, w, i, [] =>
    match w[i]? with
    | none => some (.ok w)
    | some h => scan n w (i+1) (m.next h)
  | n+1, w, i, x::xs =>
    if m.bad x then some (.fail x)
    else if m.key x ∈ w.map m.key then scan n w i xs
    else scan n (w ++ [x]) i xs

theorem scan_eq (n : Nat) (d q t : List α) :
    m.scan n (d ++ q) d.length t = m.run n d q t := by
  induction n generalizing d q t with
  | zero => rfl
  | succ n ih =>
    cases t with
    | nil =>
      cases q with
      | nil => simp [scan,run]
      | cons h q =>
        simpa [scan,run] using ih (d ++ [h]) q (m.next h)
    | cons x xs =>
      rw [scan,run]
      split
      · rfl
      split
      · exact ih _ _ _
      · rw [List.append_assoc]; exact ih _ _ _

/-- The outer loop discards the processed nodes. The seen map retains
keys only. A successful result carries no list of processed prefixes. -/
def queue : Nat → (K → Bool) → List α → List α → Option (Option α)
  | 0, _, _, _ => none
  | _+1, _, [], [] => some none
  | n+1, seen, x::q, [] => queue n seen q (m.next x)
  | n+1, seen, q, x::xs =>
    if m.bad x then some (some x)
    else if seen (m.key x) then queue n seen q xs
    else queue n (fun k => decide (k = m.key x) || seen k) (q ++ [x]) xs

def forget : Result α → Option α
  | .ok _ => none
  | .fail x => some x

theorem queue_eq (n : Nat) (seen : K → Bool) (d q t : List α)
    (map : ∀ k, seen k = true ↔ k ∈ (d ++ q).map m.key) :
    m.queue n seen q t = (m.run n d q t).map forget := by
  induction n generalizing seen d q t with
  | zero => rfl
  | succ n ih =>
    cases t with
    | nil =>
      cases q with
      | nil => rfl
      | cons h q =>
        rw [queue,run]
        apply ih
        simpa using map
    | cons x xs =>
      rw [queue,run]
      split
      · rfl
      simp only [map]
      split
      · exact ih _ _ _ _ map
      · apply ih
        intro k
        simp only [Bool.or_eq_true,decide_eq_true_eq,map,← List.append_assoc,List.map_append,
          List.map_singleton,List.mem_append,List.mem_singleton]
        grind

end EE.Machine

namespace EE.Generator
variable {C H A : Type} {s : Spec C H} (g : Generator s) (f : Fingerprint C H)
    [Small H] (G : Graph C A)

theorem scan_close (c : C) (xs ys : List H) :
    (∃ n, (g.inner f c).scan n [] 0 xs = some (.ok ys)) ↔ ys = g.close f c xs := by
  have eq (n : Nat) := (g.inner f c).scan_eq n [] [] xs
  constructor
  · rintro ⟨n,h⟩
    have e := Machine.run_exec ((eq n).symm.trans h)
    exact Result.ok.inj (e.unique (g.close_exec f c xs))
  · rintro rfl
    obtain ⟨n,h⟩ := (g.close_exec f c xs).eventually
    exact ⟨n,(eq n).trans (h n (Nat.le_refl _))⟩

/-- Fuel counts control steps, including dropped duplicates. The unbounded
Go loop reaches exactly the same verdict, and the same counterexample node,
as the total checker. No fixed depth assumption is used. -/
theorem queue_search [Small C] (bad : Option (Node C H A)) :
    (∃ n, (g.outer f G).queue n (fun _ => false) [] (g.roots f G) = some bad) ↔
      bad = Machine.forget (g.search f G).val := by
  have eq (n : Nat) := (g.outer f G).queue_eq n (fun _ => false) [] [] (g.roots f G) (by simp)
  have run := (g.search f G).property
  constructor
  · rintro ⟨n,h⟩
    rw [eq] at h
    obtain ⟨r,e,rfl⟩ := Option.map_eq_some_iff.mp h
    exact congrArg Machine.forget ((Machine.run_exec e).unique run)
  · rintro rfl
    obtain ⟨n,h⟩ := Machine.Exec.eventually run
    exact ⟨n,by rw [eq,h n (Nat.le_refl _)]; rfl⟩

end EE.Generator

namespace EE.Runner
variable {C A : Type}

/-- Success of the key-only FIFO, stated on the original graph and
quantifying over the ordinary streams in the selected source property. -/
theorem queue_correct [Small C] {G : Graph C A} {es}
    (i : Writer.Index C) (journal : Writer.Complete G es) (j : Ready C) :
    letI := j.small
    let graph := Writer.decode i (Writer.records i es)
    let g := j.calls.generator
    (∃ n, (g.outer j.f graph).queue n (fun _ => false) [] (g.roots j.f graph) = some none) ↔
      j.p.Holds G := by
  letI := j.small
  let graph := Writer.decode i (Writer.records i es)
  let g := j.calls.generator
  have spec := single (j := j) (G := graph) (g.search j.f graph).property
  simp only [graph,Property.Holds,Writer.behavior i journal] at spec
  dsimp only [Property.Holds]
  rw [g.queue_search j.f graph,← spec]
  cases (g.search j.f graph).val <;> simp [Machine.forget]

end EE.Runner
