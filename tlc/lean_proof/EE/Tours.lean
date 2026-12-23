import EE.Blocks

namespace EE.Cycles
open Fairness Profile

variable {V B : Type} {p : Paths V B} {r : Run V B} {w : Bits B}
variable {a b d : V} {m m' : Mark B} {n k : Nat}

def trip (p : Paths V B) (n : Nat) (a b : V) (m : Mark B) :=
  span (fun _ => p) 0 n a b m.1 m.2

def tour (p : Paths V B) (w : Bits B) :=
  ∃ n a m, 0 < n ∧ trip p n a a m ∧ accepts w m

theorem trip.nil (p : Paths V B) (a : V) :
    trip p 0 a a (fun _ => False,fun _ => False) :=
  ⟨⟨fun _ => a,fun _ => (fun _ => False,fun _ => False)⟩,
   fun _ _ _ => by omega,rfl,rfl,by simp [accum]⟩

theorem trip.one (h : p a b m.1 m.2) : trip p 1 a b m := by
  unfold trip
  rw [span_one]
  exact h

theorem trip.append (h : trip p n a b m) (g : trip p k b d m') :
    trip p (n+k) a d (add m m') := by
  unfold trip
  rw [span_split _ (Nat.zero_le n) (Nat.le_add_right n k),← span_shift]
  exact ⟨b,m.1,m'.1,m.2,m'.2,h,g,rfl,rfl⟩

theorem repeat_run (pos : 0 < n) (h : valid (fun _ => p) r 0 n) (cl : r.v n = r.v 0) :
    ∃ z, (∀ i, follows (fun _ => p) z i) ∧
      ∀ i j, j < n → z.v (i*n+j) = r.v j ∧ z.m (i*n+j) = r.m j := by
  let z : Run V B := ⟨fun i => r.v (i%n),fun i => r.m (i%n)⟩
  refine ⟨z,?_,?_⟩
  · intro i
    have lt := Nat.mod_lt i pos
    have eq : z.v (i+1) = r.v (i%n+1) := by
      simp only [z,← Nat.mod_add_mod i n 1]
      by_cases e : i%n+1 = n
      · simp [e,cl]
      · rw [Nat.mod_eq_of_lt (by omega)]
    unfold follows
    rw [eq]
    exact h _ (Nat.zero_le _) lt
  · intro i j lt
    simp [z,Nat.mod_eq_of_lt lt, Nat.add_comm (i*n),Nat.add_mul_mod_self_right]

theorem multiples (pos : 0 < n) : Rising (fun i => i*n) := by
  intro i
  simp [Nat.succ_mul,pos]

theorem repeat_fair {z : Run V B} (pos : 0 < n)
    (eq : ∀ i j, j < n → z.m (i*n+j) = r.m j)
    (ok : accepts w (accum r.m 0 n)) : fair w z.m := by
  apply (blockFair (multiples pos) _ _).mpr
  have block (i) : accum z.m (i*n) ((i+1)*n) = accum r.m 0 n := by
    rw [Nat.succ_mul]
    apply Prod.ext <;> funext b <;> apply propext <;> simp only [accum] <;> constructor
    all_goals
      · rintro ⟨j,l,u,h⟩
        first
        | refine ⟨j-i*n,by omega,by omega,?_⟩
          rwa [← eq i _ (by omega),Nat.add_sub_cancel' l]
        | refine ⟨i*n+j,by omega,by omega,?_⟩
          rwa [eq _ _ u]
  simp only [block]
  exact fair_const.mpr ok

theorem tour.live (h : tour p w) : Cycles.live (fun _ => p) w := by
  obtain ⟨n,a,m,pos,⟨r,v,s,t,e⟩,ok⟩ := h
  obtain ⟨z,step,eq⟩ := repeat_run pos v (t.trans s.symm)
  exact ⟨z,fun i _ => step i, repeat_fair (r := r) pos
    (fun i j lt => (eq i j lt).2) (by rwa [e])⟩

theorem of_live [Small V] [Small B] (h : live (fun _ => p) w) : tour p w := by
  obtain ⟨r,v,f⟩ := h
  obtain ⟨a,recurs,_,_⟩ := bottom (fun _ => 0) r.v
  obtain ⟨c,hc,atRoot,m,eq⟩ := homogeneous (accum r.m) _ recurs
  have fairLoop := (blockFair hc _ _).mp f
  simp only [eq] at fairLoop
  have l : c 0 < c 1 := hc 0
  refine ⟨c 1 - c 0,a,m,by omega,?_,fair_const.mp fairLoop⟩
  have step := span_shift (fun _ => p) (c 0) (c 1 - c 0)
  rw [Nat.add_sub_cancel' (Nat.le_of_lt l)] at step
  unfold trip
  rw [step]
  exact ⟨r,fun j _ _ => v j (Nat.zero_le _),atRoot _,atRoot _,eq 0⟩

end EE.Cycles
