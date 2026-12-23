import EE.Closure

namespace EE.Cycles
open Fairness Profile
open scoped Classical

variable {V I H B : Type}

/-- The graph passed to fairGraph.accepting has one arc per actual entry
and labels it with the union of the marks in that entry. -/
def arcs (p : Summary H B) : Paths H B :=
  fun a b u t => p.edge a b u ∧ t = p.hit a b u

theorem recover_summary (p : Paths H B) :
    summarize (arcs (summarize p)) = summarize p := by
  have hit (a b u i) : (summarize (arcs (summarize p))).hit a b u i ↔
      (summarize p).hit a b u i := by
    constructor
    · rintro ⟨_,⟨_,rfl⟩,h⟩; exact h
    · rintro ⟨t,e,h⟩
      exact ⟨_,⟨⟨t,e⟩,rfl⟩,t,e,h⟩
  have edge (a b u) : (summarize (arcs (summarize p))).edge a b u ↔
      (summarize p).edge a b u := by
    exact ⟨fun ⟨_,e,_⟩ => e,fun h => ⟨_,h,rfl⟩⟩
  unfold summarize
  congr 1
  · funext a b u; exact propext (edge a b u)
  · funext a b u i; exact propext (hit a b u i)

theorem arc_mono {s q : Summary H B} (h : Sub s q) :
    Sub (summarize (arcs s)) (summarize (arcs q)) := by
  constructor
  · rintro a b u ⟨m,e,_⟩
    exact ⟨_,h.edges _ _ _ e,rfl⟩
  · rintro a b u i ⟨_,⟨e,rfl⟩,hit⟩
    exact ⟨_,⟨h.edges _ _ _ e,rfl⟩,h.hits _ _ _ _ hit⟩

namespace Table
abbrev Row (V I H B : Type) := V × Mark I × Summary H B

def forget (x : Product.Node V I H B) : Row V I H B :=
  (x.1,x.2.1,summarize x.2.2)

def dom (x y : Row V I H B) :=
  x.1 = y.1 ∧ (∀ i, x.2.1.1 i → y.2.1.1 i) ∧ (∀ i, y.2.1.2 i → x.2.1.2 i) ∧
    Sub x.2.2 y.2.2

variable [Small V] [Small I] [Small H] [Small B]
variable (g : Input V I H B) (e : Events g)

noncomputable def seed (a : V) (f : V × Mark I) : Row V I H B :=
  (f.1,f.2,Closure.profile g a f.1)

noncomputable def push (x : Row V I H B) (f : V × Mark I) : Row V I H B :=
  (f.1,add x.2.1 f.2,compose x.2.2 (Closure.profile g x.1 f.1))

/-- No exact-path payload in this search. Only summarized entries are
stored, compared and composed. -/
noncomputable def search (a : V) : Search (Row V I H B) where
  first := (g.product.edges a a).map (seed g a)
  next x := (g.product.edges a x.1).map (push g x)
  bad x := x.1 = a ∧ accepts g.impl x.2.1 ∧ ¬check g.abs (summarize (arcs x.2.2))
  dom := dom
  refl x := ⟨rfl,fun _ h => h,fun _ h => h,Sub.refl _⟩
  trans := by
    rintro x y z ⟨e,f,h,s⟩ ⟨d,j,k,t⟩
    exact ⟨e.trans d,fun i u => j i (f i u),fun i u => h i (k i u),s.trans t⟩
  harder := by
    rintro x y ⟨eq,en,hit,s⟩ ⟨endAt,ok,no⟩
    exact ⟨eq.trans endAt,fun i t => hit i (ok i (Or.imp_right (en i) t)),
      fun c => no (check_mono (arc_mono s) c)⟩
  extend := by
    rintro x y z ⟨eq,en,hit,s⟩ mem
    obtain ⟨f,l,rfl⟩ := List.mem_map.mp mem
    rw [← eq] at l
    refine ⟨_,List.mem_map.mpr ⟨f,l,rfl⟩,rfl,fun i => Or.imp_left (en i),
      fun i => Or.imp_left (hit i),?_⟩
    simp only [push,eq]
    exact s.compose (Sub.refl _)

omit [Small V] [Small I] in
theorem seed_eq (a f) :
    seed g a f = forget ((Events.graph g e).seed a f) := by
  simp only [seed,forget,Product.seed,Closure.profile_exact,Events.graph]

omit [Small V] [Small I] in
theorem push_eq (x f) :
    push g (forget x) f = forget ((Events.graph g e).push x f) := by
  simp only [push,forget,Product.push,Closure.profile_exact,Events.graph,compose_exact]

theorem exact_seen {a x} (h : (search g a).Seen x) :
    ∃ y, ((Events.graph g e).search a).Seen y ∧ x = forget y := by
  induction h with
  | root mem =>
    obtain ⟨f,l,rfl⟩ := List.mem_map.mp mem
    exact ⟨_,.root (List.mem_map.mpr ⟨f,l,rfl⟩),seed_eq g e a f⟩
  | step _ mem ih =>
    obtain ⟨y,r,rfl⟩ := ih
    obtain ⟨f,l,rfl⟩ := List.mem_map.mp mem
    exact ⟨_,.step r (List.mem_map.mpr ⟨f,l,rfl⟩),push_eq g e y f⟩

theorem table_seen {a y} (h : ((Events.graph g e).search a).Seen y) :
    (search g a).Seen (forget y) := by
  induction h with
  | root mem =>
    obtain ⟨f,l,rfl⟩ := List.mem_map.mp mem
    exact .root (List.mem_map.mpr ⟨f,l,seed_eq g e a f⟩)
  | step _ mem ih =>
    obtain ⟨f,l,rfl⟩ := List.mem_map.mp mem
    exact .step ih (List.mem_map.mpr ⟨f,l,push_eq g e _ f⟩)

theorem compare (a) : (search g a).run = ((Events.graph g e).search a).run := by
  apply Bool.eq_iff_iff.mpr
  rw [Search.correct,Search.correct]
  have bad (x) : (search g a).bad (forget x) ↔ ((Events.graph g e).search a).bad x := by
    simp only [search,forget,Product.search,recover_summary,Events.graph]
  constructor
  · rintro ⟨x,r,f⟩
    obtain ⟨y,d,rfl⟩ := exact_seen g e r
    exact ⟨y,d,(bad y).mp f⟩
  · rintro ⟨x,r,f⟩
    exact ⟨_,table_seen g e r,(bad x).mpr f⟩

noncomputable def rejected : Bool := Small.all.any fun a => (search g a).run

include e in
theorem complete : rejected g = false ↔ g.holds := by
  simp only [rejected,compare g e]
  exact e.correct

end Table
end EE.Cycles
