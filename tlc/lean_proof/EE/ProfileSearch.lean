import EE.Product

namespace EE.Cycles
open Fairness Profile
open scoped Classical

namespace Product
variable {V I H B : Type} (g : Product V I H B)

abbrev Node (V I H B : Type) := V × Mark I × Paths H B

def dominates (x y : Node V I H B) :=
  x.1 = y.1 ∧ (∀ i, x.2.1.1 i → y.2.1.1 i) ∧ (∀ i, y.2.1.2 i → x.2.1.2 i) ∧
    Sub (summarize x.2.2) (summarize y.2.2)

def seed (x : V) (e : V × Mark I) : Node V I H B := (e.1,e.2,g.post x e.1)

def push (x : Node V I H B) (e : V × Mark I) : Node V I H B :=
  (e.1,add x.2.1 e.2, concat x.2.2 (g.post x.1 e.1))

theorem dominates_push {x y : Node V I H B} (d : dominates x y) (e : V × Mark I) :
    dominates (g.push x e) (g.push y e) := by
  obtain ⟨eq,en,hit,s⟩ := d
  refine ⟨rfl,fun i => Or.imp_left (en i),fun i => Or.imp_left (hit i),?_⟩
  simp only [push,compose_exact,eq]
  exact s.compose (Sub.refl _)

variable [Small V] [Small I]

noncomputable def edges (a x : V) : List (V × Mark I) :=
  Small.all.filter (fun e => decide (g.allowed a e.1 ∧ g.edge x e.1 e.2.1 e.2.2))

theorem mem_edges {a x} {e : V × Mark I} :
    e ∈ g.edges a x ↔ g.allowed a e.1 ∧ g.edge x e.1 e.2.1 e.2.2 := by
  simp [edges,Small.covers]

variable [Small H] [Small B]

/-- The worklist carries exact paths only for the proof. By compose_exact
its comparisons, updates and failure tests factor through the Go summary. -/
noncomputable def search (a : V) : Search (Node V I H B) where
  first := (g.edges a a).map (g.seed a)
  next x := (g.edges a x.1).map (g.push x)
  bad x := x.1 = a ∧ accepts g.impl x.2.1 ∧ ¬check g.abs (summarize x.2.2)
  dom := dominates
  refl x := ⟨rfl,fun _ h => h,fun _ h => h,Sub.refl _⟩
  trans := by
    rintro x y z ⟨e,f,h,s⟩ ⟨d,j,k,t⟩
    exact ⟨e.trans d,fun i u => j i (f i u),fun i u => h i (k i u),s.trans t⟩
  harder := by
    rintro x y ⟨eq,en,hit,s⟩ ⟨e,ok,no⟩
    exact ⟨eq.trans e,fun i t => hit i (ok i (Or.imp_right (en i) t)),
      fun c => no (check_mono s c)⟩
  extend := by
    intro x y z d hz
    obtain ⟨e,l,rfl⟩ := List.mem_map.mp hz
    rw [← d.1] at l
    exact ⟨_,List.mem_map.mpr ⟨e,l,rfl⟩,g.dominates_push d e⟩

theorem of_path {a z m p} (h : g.path a z m p) :
    (g.search a).Seen (z,m,p) := by
  obtain ⟨r,n,pos,v,rfl,rfl,keep,rfl,rfl⟩ := h
  induction n with
  | zero => omega
  | succ n ih =>
    have edge : (r.v (n+1),r.m n) ∈ g.edges (r.v 0) (r.v n) :=
      g.mem_edges.mpr ⟨keep _ (Nat.le_refl _),v n (Nat.zero_le _) (Nat.lt_succ_self _)⟩
    cases n with
    | zero =>
      rw [span_one,accum_one]
      exact .root (List.mem_map.mpr ⟨_,edge,rfl⟩)
    | succ n =>
      have prev := ih (by omega) (fun k l d => v k l (by omega))
        (fun i le => keep i (by omega))
      rw [span_split _ (Nat.zero_le (n+1)) (Nat.le_succ _), span_one,
          accum_split _ (Nat.zero_le (n+1)) (Nat.le_succ _), accum_one]
      exact .step prev (List.mem_map.mpr ⟨_,edge,rfl⟩)

omit [Small V] [Small I] [Small H] [Small B] in
theorem path_one {a : V} {e : V × Mark I} (l : g.allowed a e.1)
    (f : g.edge a e.1 e.2.1 e.2.2) : g.path a e.1 e.2 (g.post a e.1) := by
  let r : Run V I := ⟨fun i => if i=0 then a else e.1,fun _ => e.2⟩
  refine ⟨r,1,by decide,?_,rfl,rfl,?_,accum_one ..,span_one ..⟩
  · intro i _ lt
    rw [show i=0 by omega]; exact f
  · rintro (_|i) _
    · exact ⟨Nat.le_refl _,same.refl _ _⟩
    · exact l

omit [Small V] [Small I] [Small H] [Small B] in
theorem path_push {a x : V} {m p} {e : V × Mark I}
    (h : g.path a x m p) (l : g.allowed a e.1) (f : g.edge x e.1 e.2.1 e.2.2) :
    g.path a e.1 (add m e.2) (concat p (g.post x e.1)) := by
  obtain ⟨r,n,pos,v,rfl,rfl,keep,rfl,rfl⟩ := h
  let z : Run V I := ⟨fun j => if j ≤ n then r.v j else e.1,
    fun j => if j < n then r.m j else e.2⟩
  have vert {i} (h : i ≤ n) : z.v i = r.v i := ite_eq_left h
  have last : z.v (n+1) = e.1 := by simp [z,show ¬ n+1 ≤ n by omega]
  have step : g.steps z.v n = g.post (r.v n) e.1 := by
    rw [steps,vert (Nat.le_refl _),last]
  refine ⟨z,n+1,by omega,?_,vert (Nat.zero_le _),last,?_,?_,?_⟩
  · intro i lo hi
    by_cases b : i < n
    · unfold follows
      rw [vert (by omega),vert b]
      simpa [z,b,follows] using v i lo b
    · rw [show i=n by omega]
      simpa [follows,z,show ¬ n+1 ≤ n by omega] using f
  · intro i le
    by_cases b : i ≤ n
    · rw [vert b]; exact keep i b
    · rwa [show i=n+1 by omega,last]
  · rw [accum_split _ (Nat.zero_le n) (Nat.le_succ _),accum_one,
      accum_congr (m := z.m) (n := r.m) (fun i _ b => by simp [z,b])]
    simp [z]
  · rw [span_split _ (Nat.zero_le n) (Nat.le_succ _),span_one,step]
    congr 1
    apply span_congr
    intro i _ b
    rw [steps,vert (by omega),vert b]
    rfl

theorem seen_path {a : V} {x : Node V I H B} (h : (g.search a).Seen x) :
    g.path a x.1 x.2.1 x.2.2 := by
  induction h with
  | root mem =>
    obtain ⟨e,l,rfl⟩ := List.mem_map.mp mem
    exact g.path_one (e := e) (g.mem_edges.mp l).1 (g.mem_edges.mp l).2
  | step _ mem ih =>
    obtain ⟨e,l,rfl⟩ := List.mem_map.mp mem
    exact g.path_push (e := e) ih (g.mem_edges.mp l).1 (g.mem_edges.mp l).2

noncomputable def rejected : Bool := Small.all.any fun a => (g.search a).run

theorem rejected_iff : g.rejected = true ↔ g.fails := by
  simp only [rejected,List.any_eq_true,Small.covers,true_and,Search.correct]
  constructor
  · rintro ⟨a,x,r,eq,ok,no⟩
    have path := g.seen_path r
    change x.1 = a at eq
    rw [eq] at path
    exact ⟨_,_,_,path,ok,no⟩
  · rintro ⟨a,m,p,h,ok,no⟩
    exact ⟨a,_,g.of_path h,rfl,ok,no⟩

theorem complete : g.rejected = false ↔ g.refines := by
  rw [← Bool.not_eq_true,g.rejected_iff]
  exact ⟨fun no => Classical.byContradiction fun h => no (g.find_bad h),
    fun ref fail => g.repeat_bad fail ref⟩

end Product
end EE.Cycles
