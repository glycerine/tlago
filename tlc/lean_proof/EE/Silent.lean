import EE.Expansion

namespace EE.Cycles
open Fairness Profile
open scoped Classical
variable {V I H B : Type} {d s : Paths H B} {x y : H} {m : Mark B}

def plus (s : Paths H B) : Paths H B :=
  fun x y u t => ∃ n, 0 < n ∧ trip s n x y (u,t)

theorem plus_exact (s : Paths H B) : plus s = move s s := by
  have one (n) : span (fun _ => s) 0 (n+1) = block s s n := by
    rw [Nat.add_comm n 1,span_split _ (Nat.zero_le 1) (Nat.le_add_right 1 n),
        ← span_shift,span_one]
    rfl
  funext a b u t
  apply propext
  constructor
  · rintro ⟨_|n,pos,h⟩
    · omega
    · exact ⟨n,by rw [← one]; exact h⟩
  · rintro ⟨n,h⟩
    exact ⟨n+1,by omega,by unfold trip; rw [one]; exact h⟩

theorem move_intro (d s : Paths H B) : Sub (summarize d) (summarize (move d s)) := by
  have intro {a b u t} (h : d a b u t) : move d s a b u t :=
    ⟨0,b,u,fun _ => False,t,fun _ => False,h,trip.nil s b,
      by funext i; simp [join],by funext i; simp [join]⟩
  constructor
  · rintro a b u ⟨t,h⟩; exact ⟨t,intro h⟩
  · rintro a b u i ⟨t,h,f⟩; exact ⟨t,intro h,f⟩

/-- Lower and upper invariants of the in-place silent closure. A put
extends actual paths. At quiescence every row includes its extensions
by one direct edge. These conditions uniquely determine the result. -/
theorem closure_exact (p : Summary H B) (seed : Sub (summarize s) p)
    (closed : Sub (compose p (summarize s)) p)
    (sound : Sub p (summarize (plus s))) : p = summarize (plus s) := by
  have spanLe (n) : Sub (summarize (span (fun _ => s) 0 (n+1))) p := by
    induction n with
    | zero => rw [span_one]; exact seed
    | succ n ih =>
      rw [span_split _ (Nat.zero_le (n+1)) (Nat.le_succ _),span_one,compose_exact]
      exact (ih.compose (Sub.refl _)).trans closed
  have le : Sub (summarize (plus s)) p := by
    constructor
    · rintro a b u ⟨t,(_|n),pos,h⟩
      · omega
      · exact (spanLe n).edges _ _ _ ⟨t,h⟩
    · rintro a b u i ⟨t,⟨(_|n),pos,h⟩,f⟩
      · omega
      · exact (spanLe n).hits _ _ _ _ ⟨t,h,f⟩
  have eq : ∀ q r : Summary H B, Sub q r → Sub r q → q = r := by
    rintro ⟨e,h⟩ ⟨e',h'⟩ f g
    congr 1
    · funext a b u; exact propext ⟨f.edges a b u,g.edges a b u⟩
    · funext a b u i; exact propext ⟨f.hits a b u i,g.hits a b u i⟩
  exact eq _ _ sound le

theorem plus_closed (s : Paths H B) :
    Sub (compose (summarize (plus s)) (summarize (plus s))) (summarize (plus s)) := by
  rw [← compose_exact]
  have lift {a b u t} (h : concat (plus s) (plus s) a b u t) : plus s a b u t := by
    obtain ⟨c,l,r,x,y,⟨n,f,g⟩,⟨k,d,e⟩,rfl,rfl⟩ := h
    exact ⟨n+k,by omega,g.append e⟩
  constructor
  · rintro a b u ⟨t,h⟩; exact ⟨t,lift h⟩
  · rintro a b u i ⟨t,h,f⟩; exact ⟨t,lift h,f⟩

/-- The two branches of checkFairWitnesses. The second path includes
at least one destination step, possibly a pure stutter. -/
def packed (g : Input V I H B) (a b : V) :=
  if a = b then plus (g.direct b b)
  else concat (g.direct a b) (plus (g.direct b b))

theorem packed_move {g : Input V I H B} {a b x y u t}
    (h : packed g a b x y u t) : g.product.post a b x y u t := by
  unfold packed at h
  split at h
  · subst a; rw [plus_exact] at h; exact h
  · obtain ⟨z,e,f,v,w,l,⟨n,_,r⟩,rfl,rfl⟩ := h
    exact ⟨n,z,e,f,v,w,l,r,rfl,rfl⟩

/-- Enabledness depends only on the source. A pure stutter is always
available and cannot take a nonstuttering action. -/
structure Events (g : Input V I H B) where
  idle : V → H → Mark B
  stutter : ∀ {a x}, g.member a x → g.direct a a x x (idle a x).1 (idle a x).2
  enable : ∀ {a b x y u t}, g.direct a b x y u t → (idle a x).1 = u
  disabled : ∀ {a b x y u t}, g.direct a b x y u t → ∀ i, (idle a x).2 i → t i

namespace Events
variable {g : Input V I H B} (e : Events g)

theorem pad {a b} (h : g.product.post a b x y m.1 m.2) :
    ∃ z : Mark B, packed g a b x y z.1 z.2 ∧
      (∀ i, z.1 i → m.1 i ∨ (e.idle b y).1 i) ∧ (∀ i, m.2 i → z.2 i) := by
  by_cases eq : a = b
  · subst a
    exact ⟨m,by rw [packed,ite_eq_left rfl,plus_exact]; exact h,fun _ f => .inl f,fun _ f => f⟩
  obtain ⟨n,k,u,v,s,t,r,q,en,hit⟩ := h
  cases n with
  | succ n =>
    refine ⟨m,?_,fun _ f => .inl f,fun _ f => f⟩
    rw [packed,ite_eq_right eq]
    exact ⟨k,u,v,s,t,r,⟨n+1,by omega,q⟩,en,hit⟩
  | zero =>
    obtain ⟨z,_,rfl,rfl,hz⟩ := q
    simp [accum] at hz
    obtain ⟨rfl,rfl⟩ := hz
    have empty (q : Bits B) : join q (fun _ => False) = q := by funext i; simp [join]
    rw [empty] at en hit
    refine ⟨add m (e.idle b (z.v 0)),?_,fun _ f => f,fun _ f => .inl f⟩
    rw [packed,ite_eq_right eq]
    exact ⟨_,_,_,_,_,r,⟨1,by decide,trip.one (e.stutter (g.dst r))⟩,
      by rw [← en];rfl,by rw [← hit];rfl⟩

def graph (g : Input V I H B) (e : Events g) : Product V I H B where
  edge := g.edge
  impl := g.impl
  abs := g.abs
  rank := g.rank
  post := packed g
  chain := by
    intro a b c u t j k x y l d f h s
    obtain ⟨z,en,m,step⟩ := g.product.chain f h (packed_move s)
    obtain ⟨_,path,_⟩ := e.pad (m := (en,m)) step
    exact ⟨_,_,_,path⟩

theorem pad_live {v : Nat → V} (f : live (g.product.steps v) g.abs) :
    live ((graph g e).steps v) g.abs := by
  obtain ⟨r,h,fairRun⟩ := f
  have step i := e.pad (m := r.m i) (a := v i) (b := v (i+1))
    (x := r.v i) (y := r.v (i+1)) (h i (Nat.zero_le _))
  refine ⟨⟨r.v,fun i => (step i).choose⟩,fun i _ => (step i).choose_spec.1,?_⟩
  intro bit need
  have orig : g.abs bit ∨ Often fun i => (r.m i).1 bit := by
    apply Or.imp_right _ need
    intro often j
    obtain ⟨i,l,mark⟩ := often j
    rcases (step i).choose_spec.2.1 bit mark with o|added
    · exact ⟨i,l,o⟩
    · obtain ⟨_,_,_,_,_,_,next,_,eq,_⟩ := h (i+1) (Nat.zero_le _)
      rw [e.enable next] at added
      exact ⟨i+1,by omega,by dsimp only; rw [eq]; exact .inl added⟩
  intro n
  obtain ⟨i,l,t⟩ := fairRun bit orig n
  exact ⟨i,l,(step i).choose_spec.2.2 bit t⟩

theorem correct [Small V] [Small I] [Small H] [Small B] :
    (graph g e).rejected = false ↔ g.holds := by
  rw [Product.complete,← g.semantics]
  constructor
  · intro ref r h f
    obtain ⟨z,v,ok⟩ := ref r h f
    exact ⟨z,fun i j => packed_move (v i j),ok⟩
  · exact fun ref r h f => e.pad_live (ref r h f)

end Events
end EE.Cycles
