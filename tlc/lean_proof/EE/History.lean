import EE.Runner

/- Instantiation for examples/refinement and the broken Next variant from
TestRefinementHistory. The five constructors denote complete xhist values.
The two foo values 1 and 2 are represented by false and true respectively. -/
namespace EE.History
open Runner

inductive Hist where
  | zero | zeroOne | zeroTwo | oneTwo | twoOne
  deriving DecidableEq, Repr
open Hist

instance : Small Hist := ⟨[zero,zeroOne,zeroTwo,oneTwo,twoOne],by intro x; cases x <;> simp⟩

def number : Hist → UInt64
  | zero => 0
  | zeroOne => 1
  | zeroTwo => 2
  | oneTwo => 3
  | twoOne => 4

def index : Writer.Index Hist := ⟨number,by intro x y; cases x <;> cases y <;> decide⟩

def fp : Fingerprint Hist Bool where
  fp x h := 2 * number x + (if h then 1 else 0)
  faithful := by
    intro x y h k
    cases x <;> cases y <;> cases h <;> cases k <;> decide

def last : Hist → Nat
  | zero => 0
  | zeroOne | twoOne => 1
  | zeroTwo | oneTwo => 2

def graph : Graph Hist Unit where
  initial := [zero]
  edges
    | zero => [((),zeroOne),((),zeroTwo)]
    | zeroOne | twoOne => [((),oneTwo)]
    | zeroTwo | oneTwo => [((),twoOne)]

def journal : List (Writer.Event Hist Unit) :=
  [.init zero, .transition zero () zeroOne .unseen, .transition zero () zeroTwo .unseen,
   .transition zeroOne () oneTwo .unseen, .transition zeroTwo () twoOne .unseen,
   .transition oneTwo () twoOne .seen, .transition twoOne () oneTwo .seen]

theorem complete : Writer.Complete graph journal where
  snapshots := by
    intro x a y h
    simp [journal] at h
    rcases h with ⟨rfl,rfl⟩|⟨rfl,rfl⟩ <;> simp [Writer.Saved,journal]
  roots := by simp [journal,graph]
  edges := by
    intro x a y
    cases x <;> simp [Writer.EdgeEvent,journal,graph] <;> grind

def foo (h : Bool) : Nat := if h then 2 else 1

def layout : Layout Bool Nat where
  count := 1
  value h _ := foo h
  ext := by
    intro h k eq
    have e := eq 0 (by decide)
    cases h <;> cases k <;> simp_all [foo]

variable (broken : Bool)

def update (h : Bool) := if broken then h else !h

def box : Box Hist Bool Nat where
  next _ h d k := last d = foo h ∧ k = update broken h
  vars := [.mapped (fun x _ => last x),.slot 0]

def source : Source Hist Bool Nat where
  groups := [1]
  layout := layout
  body := .expanded .subst (.conj (.state (fun x _ => last x == 0)) (.square (box broken)))
  resolved := rfl

def plan : Compiled (source broken) where
  box := box broken
  nonempty := by exact Nat.zero_lt_one
  supported := rfl
  initPresent := by intro h; contradiction
  uniqueBox := rfl
  covers := by
    intro i hi
    change i < 1 at hi
    have eq : i = 0 := by omega
    subst i
    exact List.mem_cons_of_mem _ List.mem_cons_self

def calls : Calls (plan broken) where
  initial x := if last x == 0 then [false,true] else []
  next _ h d := if last d == foo h then [update broken h] else []
  unchanged x _ d := last x == last d
  init_ok := by
    intro x h
    cases h <;> simp [source,Formula.decompose,Parts.join] <;> split <;> simp_all
  next_ok := by
    intro x h d k
    simp [plan,box]
  unchanged_ok := by
    intro x h d
    simp [Box.Unchanged,plan,box,Component.eval]

def job : Ready Hist where
  p := ⟨"Refines",Bool,Nat,source broken⟩
  small := ⟨[false,true],by intro h; cases h <;> simp⟩
  f := fp
  plan := plan broken
  compiled := (plan broken).compiled
  calls := calls broken

def result : Option (List Hist) :=
  match run index journal [job broken] with
  | .success => none
  | .violation _ t => some (t.forwards.map Prod.snd)

#guard result false == none
#guard result true == some [zero,zeroOne,oneTwo]

end EE.History
