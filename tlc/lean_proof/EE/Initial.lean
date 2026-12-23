import EE.Singleton
import EE.SummarySearch

namespace EE.Cycles
open Fairness Profile

variable {V I H B : Type}

theorem suffix_fair (w : Bits B) (m : Nat → Mark B) (t) :
    fair w (fun j => m (t+j)) ↔ fair w m :=
  forall_congr' fun b => imp_congr
    (or_congr Iff.rfl (shift_often (fun i => (m i).1 b) t))
    (shift_often (fun i => (m i).2 b) t)

namespace Input
variable (g : Input V I H B)

def atVertex (a : V) := ∀ r : Run V I, r.v 0 = a → g.product.legal r →
  fair g.impl r.m → live (g.product.steps r.v) g.abs

/-- Every vertex explored by profileCycles has a finite stem. Prepending
one edge has no effect on recurrence. Drop the first witness step after
using the property on the longer run. -/
theorem forward {a b u t} (edge : g.edge a b u t) (h : g.atVertex a) :
    g.atVertex b := by
  intro r root legal fairRun
  let z : Run V I := ⟨fun i => match i with
    | 0 => a
    | j+1 => r.v j, fun i => match i with
    | 0 => (u,t)
    | j+1 => r.m j⟩
  have ok : g.product.legal z := by
    rintro (_|j)
    · change g.edge a (r.v 0) u t
      rwa [root]
    · exact legal j
  have f : fair g.impl z.m := by
    apply (suffix_fair _ _ 1).mp
    simpa [Nat.add_comm 1,z] using fairRun
  obtain ⟨q,v,o⟩ := h z rfl ok f
  refine ⟨⟨fun i => q.v (1+i),fun i => q.m (1+i)⟩,?_,(suffix_fair _ _ 1).mpr o⟩
  intro j _
  simpa [follows,Product.steps,z,Nat.add_comm 1 j,Nat.add_comm 1 (j+1)] using v (j+1) (Nat.zero_le _)

def accessible (initial : V → Prop) :=
  ∀ b, ∃ a, initial a ∧ reach (summarize g.edge) a b

def fromInitial (initial : V → Prop) := ∀ r : Run V I, initial (r.v 0) →
  g.product.legal r → fair g.impl r.m → ∃ c : Clock, live (g.expand r.v c) g.abs

theorem starts {initial} (all : g.accessible initial) : g.holds ↔ g.fromInitial initial := by
  constructor
  · exact fun h r _ => h r
  · intro ref
    have first (a) (ha : initial a) : g.atVertex a := by
      intro r root legal fairRun
      exact (g.perRun r).mpr (ref r (root.symm ▸ ha) legal fairRun)
    apply g.semantics.mp
    intro r h f
    suffices g.atVertex (r.v 0) from this r rfl h f
    obtain ⟨a,ha,path⟩ := all (r.v 0)
    generalize r.v 0 = b at *
    induction path with
    | nil => exact first _ ha
    | snoc _ e ih =>
      obtain ⟨t,edge⟩ := e
      exact g.forward edge ih

end Input
end EE.Cycles
