import EE.Tours

namespace EE.Cycles
open Fairness Profile
open scoped Classical

variable {V B : Type} {p : Paths V B} {s : Summary V B} {w : Bits B}
variable {a b d : V} {n : Nat} {m : Mark B}

/-- SCC membership via mutual reachability. Edges retain their exact set
of SF enables. The two endpoints alone determine reachability. -/
inductive reach (s : Summary V B) (a : V) : V → Prop where
  | nil : reach s a a
  | snoc {x y u} : reach s a x → s.edge x y u → reach s a y

theorem reach.trans (h : reach s a b) (g : reach s b d) : reach s a d := by
  induction g with
  | nil => exact h
  | snoc _ e ih => exact ih.snoc e

def same (s : Summary V B) (a b : V) := reach s a b ∧ reach s b a

theorem same.trans (h : same s a b) (g : same s b d) : same s a d :=
  ⟨h.1.trans g.1,g.2.trans h.2⟩

theorem same.symm (h : same s a b) : same s b a := ⟨h.2,h.1⟩

theorem same.refl (s : Summary V B) (a) : same s a a := ⟨.nil,.nil⟩

def offered (s : Summary V B) (a : V) (i : B) :=
  ∃ x y u, reach s a x ∧ reach s y a ∧ s.hit x y u i

def keep (s : Summary V B) (w : Bits B) (x y : V) (u : Bits B) :=
  reach s y x ∧ ∀ i, w i ∨ u i → offered s x i

def prune (s : Summary V B) (w : Bits B) : Summary V B where
  edge x y u := s.edge x y u ∧ keep s w x y u
  hit x y u i := s.hit x y u i ∧ keep s w x y u

/-- Nonempty component with no outstanding obligations. -/
def ready (s : Summary V B) (w : Bits B) :=
  ∃ a b u, s.edge a b u ∧ reach s b a ∧
    ∀ x y v, reach s a x → reach s y a → s.edge x y v →
      ∀ i, w i ∨ v i → offered s a i

theorem offered.move {i} (h : offered s a i) (r : same s a b) : offered s b i := by
  obtain ⟨x,y,u,l,d,e⟩ := h
  exact ⟨x,y,u,r.2.trans l,d.trans r.1,e⟩

/-- An edge of a component may introduce only strong obligations that
are discharged somewhere in the component. -/
def safe (s : Summary V B) (a : V) (m : Mark B) := ∀ i, m.1 i → offered s a i

theorem safe.add {m' : Mark B} (h : safe s a m) (g : safe s a m') :
    safe s a (Cycles.add m m') :=
  fun i f => Or.elim f (h i) (g i)

theorem leg (a : V) (w : Bits B)
    (cover : ∀ x y u, reach (summarize p) a x → reach (summarize p) y a →
      (summarize p).edge x y u → ∀ i, w i ∨ u i → offered (summarize p) a i)
    {x y} (r : reach (summarize p) x y)
    (l : reach (summarize p) a x) (d : reach (summarize p) y a) :
    ∃ n m, trip p n x y m ∧ safe (summarize p) a m := by
  induction r with
  | nil => exact ⟨_,_,trip.nil _ _,fun _ e => False.elim e⟩
  | @snoc b c u _ e ih =>
    obtain ⟨n,m,t,g⟩ := ih ((reach.nil.snoc e).trans d)
    obtain ⟨v,h⟩ := e
    exact ⟨_,_,t.append (trip.one (m := (u,v)) h),
      g.add (fun i f => cover b c u (l.trans ‹reach _ x b›) d ⟨v,h⟩ i (.inr f))⟩

theorem ready.tour [Small B] (h : ready (summarize p) w) : Cycles.tour p w := by
  obtain ⟨a,b,u,⟨t,e⟩,back,cover⟩ := h
  have edge : (summarize p).edge a b u := ⟨t,e⟩
  have lap {x y v z} (l : reach (summarize p) a x)
      (r : reach (summarize p) y a) (f : p x y v z) :
      ∃ n m, 0 < n ∧ trip p n a a m ∧ safe (summarize p) a m ∧ (∀ i, z i → m.2 i) := by
    have step : reach (summarize p) x y := .snoc .nil (u := v) ⟨z,f⟩
    obtain ⟨k,m,first,s1⟩ := leg a w cover l .nil (step.trans r)
    obtain ⟨j,q,last,s2⟩ := leg a w cover r (l.trans step) .nil
    have ok : safe (summarize p) a (v,z) := fun i h => cover x y v l r ⟨z,f⟩ i (.inr h)
    exact ⟨k+1+j,_,by omega,(first.append (trip.one (m := (v,z)) f)).append last,
      (s1.add ok).add s2,fun _ h => .inl (.inr h)⟩
  have collect (bits : List B) :
      ∃ n m, 0 < n ∧ trip p n a a m ∧ safe (summarize p) a m ∧
        ∀ i ∈ bits, offered (summarize p) a i → m.2 i := by
    induction bits with
    | nil =>
      obtain ⟨n,m,pos,g,j,_⟩ := lap .nil back e
      exact ⟨n,m,pos,g,j,by simp⟩
    | cons i is ih =>
      obtain ⟨n,m,pos,g,j,hits⟩ := ih
      by_cases hit : offered (summarize p) a i
      · obtain ⟨x,y,v,l,r,z,f,hi⟩ := hit
        obtain ⟨k,q,_,t,s,zq⟩ := lap l r f
        refine ⟨n+k,_,by omega,g.append t,j.add s,?_⟩
        intro bit mem offeredBit
        rcases List.mem_cons.mp mem with rfl | old
        · exact .inr (zq _ hi)
        · exact .inl (hits _ old offeredBit)
      · refine ⟨n,m,pos,g,j,?_⟩
        intro bit mem o
        rcases List.mem_cons.mp mem with rfl|old
        · contradiction
        · exact hits _ old o
  obtain ⟨n,m,pos,g,j,hits⟩ := collect Small.all
  refine ⟨n,a,m,pos,g,fun i need => hits i (Small.covers i) ?_⟩
  exact need.elim (fun wi => cover a b u .nil back edge i (.inl wi)) (j i)

end EE.Cycles
