import EE.Witness

namespace EE

structure Graph (C A : Type) where
  initial : List C
  edges : C → List (A × C)

/-- The spine of parent pointers in Go. Neither dropping a parent's witnesses
nor reusing a state from the concrete table changes this spine. -/
inductive Trace (C A : Type) where
  | first : C → Trace C A
  | snoc : Trace C A → A → C → Trace C A

variable {C H A : Type}

namespace Trace

def last : Trace C A → C
  | .first c | .snoc _ _ c => c

def Valid (G : Graph C A) : Trace C A → Prop
  | .first c => c ∈ G.initial
  | .snoc t a d => Valid G t ∧ (a,d) ∈ G.edges t.last

/-- Existence of a *single* sequence of choices along this prefix. -/
def Matches (s : Spec C H) : Trace C A → H → Prop
  | .first c, h => s.Start c h
  | .snoc t _ d, k => ∃ h, Matches s t h ∧ s.Move t.last h d k

theorem validEnd {s : Spec C H} {t : Trace C A} {h : H}
    (e : t.Matches s h) : s.inv t.last h := by
  cases t with
  | first => exact Spec.Start.valid s e
  | snoc =>
    obtain ⟨_,_,step⟩ := e
    exact Spec.Move.valid s step

def backwards : Trace C A → List (Option A × C)
  | .first c => [(none,c)]
  | .snoc t a d => (some a,d) :: t.backwards

def forwards : Trace C A → List (Option A × C)
  | .first c => [(none,c)]
  | .snoc t a d => t.forwards ++ [(some a,d)]

theorem report_order (t : Trace C A) : t.backwards.reverse = t.forwards := by
  induction t <;> simp_all [backwards,forwards]
end Trace

def PrefixInclusion (G : Graph C A) (s : Spec C H) :=
  ∀ t : Trace C A, t.Valid G → ∃ h, t.Matches s h

structure Node (C H A : Type) where
  trace : Trace C A
  witnesses : List H

namespace Generator

variable {s : Spec C H} (g : Generator s) (f : Fingerprint C H) (G : Graph C A) [Small H]

def roots : List (Node C H A) :=
  G.initial.map fun c => ⟨.first c, g.seed f c⟩

def child (x : Node C H A) (e : A × C) : Node C H A :=
  ⟨.snoc x.trace e.1 e.2, g.advance f x.trace.last x.witnesses e.2⟩

def outer : Machine (Node C H A) (List Key.Byte) where
  key x := Key.key f x.trace.last x.witnesses
  bad x := x.witnesses.isEmpty
  next x := (G.edges x.trace.last).map (g.child f x)

theorem compatible : (g.outer f G).Compatible where
  bad := by
    intro x y eq
    change x.witnesses.isEmpty = y.witnesses.isEmpty
    rcases (Key.eq_iff f).mp eq with ⟨h,k⟩|⟨_,h⟩
    · simp [h,k]
    · apply Bool.eq_iff_iff.mpr
      simp only [List.isEmpty_iff,List.eq_nil_iff_forall_not_mem,h]
  next := by
    intro x y eq good z hz
    rcases (Key.eq_iff f).mp eq with ⟨h,_⟩|⟨same,ext⟩
    · simp [outer,h] at good
    · obtain ⟨e,he,rfl⟩ := List.mem_map.mp hz
      refine ⟨g.child f y e,List.mem_map_of_mem (by rw [← same]; exact he),?_⟩
      apply (Key.eq_iff f).mpr
      refine .inr ⟨rfl,fun h => ?_⟩
      simp only [child,advance_exact,same,ext]

theorem prefix_exact {n : Node C H A}
    (r : (g.outer f G).Reach (g.roots f G) n) :
    n.trace.Valid G ∧ ∀ h, h ∈ n.witnesses ↔ n.trace.Matches s h := by
  induction r with
  | root e =>
    obtain ⟨c,hi,rfl⟩ := List.mem_map.mp e
    exact ⟨hi, fun _ => g.seed_exact f⟩
  | edge _ e ih =>
    obtain ⟨⟨a,c⟩,he,rfl⟩ := List.mem_map.mp e
    refine ⟨⟨ih.1,he⟩, fun h => ?_⟩
    simp only [child,Trace.Matches,advance_exact,ih.2]

theorem covers_trace (t : Trace C A) (ht : t.Valid G) :
    ∃ n, (g.outer f G).Reach (g.roots f G) n ∧ n.trace = t := by
  induction t with
  | first c =>
    exact ⟨_,.root (List.mem_map.mpr ⟨c,ht,rfl⟩),rfl⟩
  | snoc t a c ih =>
    obtain ⟨n,hr,rfl⟩ := ih ht.1
    exact ⟨_,.edge hr (List.mem_map.mpr ⟨(a,c),ht.2,rfl⟩),rfl⟩

theorem safe_iff : (g.outer f G).Safe (g.roots f G) ↔ PrefixInclusion G s := by
  constructor
  · intro hs t ht
    obtain ⟨n,hr,rfl⟩ := g.covers_trace f G t ht
    have h : n.witnesses.isEmpty = false := hs n hr
    have e : ∃ h, h ∈ n.witnesses := by
      cases hw : n.witnesses with
      | nil => simp [hw] at h
      | cons x => exact ⟨x,List.mem_cons_self⟩
    obtain ⟨x,hx⟩ := e
    exact ⟨x,((g.prefix_exact f G hr).2 x).mp hx⟩
  · intro inc n hr
    obtain ⟨v,h⟩ := g.prefix_exact f G hr
    obtain ⟨x,hx⟩ := inc n.trace v
    have mem := (h x).mpr hx
    change n.witnesses.isEmpty = false
    cases hw : n.witnesses <;> simp_all

def Search (r : Result (Node C H A)) := (g.outer f G).Exec [] [] (g.roots f G) r

def search [Small C] : {r // g.Search f G r} :=
  (g.outer f G).execute ⟨Key.keys f,fun _ => Key.finite f _ _⟩ [] [] _ (by simp)

theorem correct {r} (e : g.Search f G r) :
    (∃ l, r = .ok l) ↔ PrefixInclusion G s :=
  (Machine.Exec.correct e (g.compatible f G)).trans (g.safe_iff f G)

theorem counterexample {x} (e : g.Search f G (.fail x)) :
    x.trace.Valid G ∧ (¬ ∃ h, x.trace.Matches s h) ∧
    x.trace.backwards.reverse = x.trace.forwards := by
  have h : (g.outer f G).Reach (g.roots f G) x ∧ x.witnesses.isEmpty = true :=
    Machine.Exec.sound e (by simp) (fun _ h => .root h)
  obtain ⟨v,exactW⟩ := g.prefix_exact f G h.1
  refine ⟨v,?_,x.trace.report_order⟩
  rintro ⟨k,hk⟩
  have mem := (exactW k).mpr hk
  simp [List.isEmpty_iff.mp h.2] at mem

end Generator
end EE
