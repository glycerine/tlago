# A Lean 4 proof for TLC temporal hiding

This project models the finite-state safety checker in
[refinement.go](../refinement.go). Its main result is
[`EE.Runner.run_correct`](EE/Runner.lean). For an accepted `-refinement`
safety configuration and a complete concrete exploration, the executable Lean search
returns success **if and only if every selected property holds on every
concrete behavior**. Each property may have its own hidden variables.

The proof is about a hand-written model of the implementation. The
[assumptions](#assumptions-and-limits) describe what the Go code and TLC
must provide for the result to apply.

## Reproduce the check

From the repository root with Lean 4.36.0 available through Elan, run

```sh
taskset -c 0-7 ./tlc/lean_proof/check.sh
```

The script builds the Lake project and replays the declarations of each
module in a separate `leanchecker` process. This avoids a crash observed
when replaying the entire namespace in one invocation. The project uses
Lean's standard library with no additional packages. For the build alone,
run `taskset -c 0-7 lake build` inside this directory. [EE.lean](EE.lean)
prints the axioms used by the main results. The only dependencies reported
are `propext`, `Classical.choice` and `Quot.sound`.

[History.lean](EE/History.lean) executes the checker on the five histories
in the [example](../../examples/refinement/History.tla). It proves that
the chosen writer events cover that graph and checks the evaluator
contracts for the [abstract model](../../examples/refinement/Abstract.tla).
Two `#guard` checks require success for the original transition and the
prefix `<<0>>, <<0,1>>, <<1,2>>` when `foo` stops alternating. These are
the two cases in Go's `TestRefinementHistory`. The example uses small
injective state numbers in place of TLC's fingerprint algorithm.

## What success means

[Property.Holds](EE/Runner.lean) quantifies over infinite streams. A
concrete behavior `x` starts in the admitted initial set. Each step is an
edge of the constrained graph or a repetition of the same concrete state.
For each such `x`, the checker must admit all of the following together.

* A strictly increasing sequence of natural-number cuts starting at zero.
* A concrete stream `z` equal to `x n` throughout the interval from cut
  `n` up to, but excluding, cut `n+1`.
* One stream `y` of joint hidden assignments such that the resolved body
  of the selected `\EE` formula holds on `(z, y)`.

The choice of `y` can depend on the entire behavior. Different prefixes
can require different choices. The cuts allow any finite number of
hidden-only steps at each sample and ensure that the witness advances
through every concrete sample. [Formula.On](EE/Stream.lean) evaluates
initial predicates at time zero, invariants at every time, and
`[Next]_vars` on every consecutive pair. This truth definition is
independent of the search algorithm.

[`EE.Runner.run_failure`](EE/Runner.lean) proves that every earlier check
passed and the reported prefix follows real graph edges, has no consistent
hidden assignment, and prints in chronological order. Extending the prefix
by stuttering forever gives a counterexample even at a deadlock. This is
the result of the refinement phase. Ordinary TLC can also terminate for
other reasons, including its own deadlock check.

## How the proof follows the implementation

| Go code | Lean model and result |
| --- | --- |
| `TLC.prepareRefinement`, `refinementTheorems`, deferred restore in [runner.go](../runner.go) | [Runner](EE/Runner.lean) models the disabled path, incompatible modes, matching zero-argument antecedents, top-level existential selection, ordinary properties and their names, and restoration. `installed` characterizes successful setup. |
| `compile`, `decompose`, `extend` | [Compiler](EE/Compiler.lean) models resolved binders, private slot offsets, simultaneous reads, formula decomposition, one square action and subscript coverage. `compile_iff` characterizes acceptance and `Compiled.semantics` preserves truth. |
| `WriteInitState`, `WriteTransition` | [Writer](EE/Writer.lean) folds callbacks in mutex order. It saves roots and unseen destinations, keeps edges to seen destinations, and ignores excluded edges. `behavior` and `valid` prove that decoding preserves behaviors and finite traces. |
| `start`, `step`, `add` | [Callbacks](EE/Callbacks.lean) combines ordinary TLC calls with the fully bound stuttering alternative. `generate_square` proves the result for a visible step. `accept_partial` separates incomplete assignments from invariant rejection. |
| `witnesses.key` | [Key](EE/Key.lean) proves that sorting distinct 64-bit fingerprints and appending eight little-endian bytes per word gives the same nonempty key exactly for the same concrete state and set of hidden assignments. |
| Growing witness slice in `search` | [Witness](EE/Witness.lean) proves the exact closure under hidden-only transitions, including invariants at inserted states. `close_empty` justifies the early empty check. [Loops](EE/Loops.lean) proves `scan_close` for the slice and index. |
| Prefix queue, seen map, parent links | [Queue](EE/Queue.lean) gives FIFO rules and a terminating executable traversal. [Search](EE/Search.lean) proves prefix exactness and that discarding duplicate keys preserves successor choices. [Loops](EE/Loops.lean) proves that the version retaining only processed keys gives the same verdict and failure node. |
| `check` and `report` in [refinement.go](../refinement.go) | [Runner](EE/Runner.lean) checks properties in order and stops at the first violation. `Trace.report_order` in [Search](EE/Search.lean) proves reversal of the parent chain. |
| From finite search to temporal hiding | [Infinite](EE/Infinite.lean) proves the finite branching argument for one consistent infinite witness. [Hiding](EE/Hiding.lean) reconstructs the finite blocks of inserted steps. [Stream](EE/Stream.lean) proves equivalence with ordinary infinite streams in both directions. |

The executable search needs no depth limit. It terminates because there
are finitely many concrete states and finitely many subsets of the hidden
domain. The proof uses the power set only as a bound. The two fuel-indexed
loops in [Loops](EE/Loops.lean) count individual operations to compare
implementations. The proofs establish that sufficient fuel exists.

### Stuttering bug found during the proof

With `\EE h : h = 0 /\ [][FALSE]_<<h = 0,h>>`, the old generator could
evaluate the first component before binding the next value of `h`. The
same problem occurred through a tuple-valued operator. Since every hidden
slot must occur directly in the resolved subscript, `Box.unique_stutter`
proves the only candidate for `UNCHANGED` is the previous hidden tuple.
Go now copies that tuple onto the new concrete state and evaluates the
entire subscript. Mapped components can still rule the candidate out.
The ordinary `Next` branch continues to enumerate freely. See
[`TestRefinementProperties`](../../tlc_refinement_test.go).

[Callbacks](EE/Callbacks.lean) also models two decisions exercised by
the [oracle cases](../test_vectors/ee_oracle/README.md).

* `compareSubscript_exact` shows that a fingerprint mismatch rules out
  stuttering, even when equality would fail on a string and a tuple.
  Matching fingerprints require a successful equality check. This result
  assumes equal values have equal fingerprints and allows collisions.
* `Layout.cacheHit_assigned` shows that every bound private slot in a
  cached state must be present and equal in the current state. For complete
  hidden assignments, `Layout.reuse` then proves that a pure expression
  gives the same result with the same concrete bindings. The proof assumes
  that a definite value match implies equality. The evaluator remains
  responsible for which bindings an expression reads in a partial state.

## Separate fairness results

[Fairness.lean](EE/Fairness.lean) adds six results to the safety model.

* `implementation` characterizes safety under arbitrary implementation
  assumptions. Exactly the prefixes of fair behaviors need a witness.
  `machineClosed` proves that the original executable safety search suffices
  when every finite prefix extends to a fair behavior.
* `marks` derives the per-condition acceptance criterion for a repeated
  nonempty loop, including the effect of an arbitrary finite stem.
  `pruneStrong` proves that a strongly fair suffix with no recurring action
  hit must eventually avoid all enabling edges.
* `Profile.compose_exact` proves composition preserves reachability and
  each individually attainable mark for fixed hidden endpoints and an
  exact set of enabled strong conditions. Distinct marks may require
  different paths on different laps.
* `noPatchwork` proves the obstruction in Case 3. An irreversible switch
  out of a state required by every toggle cannot be weakly fair on an
  infinitely toggling run.

`Runner.allowed` describes the original safety fragment. The separate
theorems assume the given enabledness and action events. They do not
verify the Go SCC implementation, lasso enumeration, dominance pruning,
or the full reduction from arbitrary infinite behaviors to profiles.

## Assumptions and limits

* The proof starts after parsing, name resolution, level classification
  and contextual expansion by TLC. The binder groups describe a single
  tuple with a distinct slot per formal. Resolved `INSTANCE`, `LET` and
  operator arguments must denote the intended expressions, including
  under priming. The subscript collector must identify actual components.
* `Calls` requires terminating, exact initialization and plain `Next`
  enumeration on prebound concrete values, and correct evaluation of a
  fully assigned `UNCHANGED`. Expressions denote pure predicates on the
  indicated states. The finite tuple domain must include all legal choices.
  The proof does not verify the general TLC evaluator.
* `Writer.Complete` requires the initial and transition events to cover
  exactly the admitted graph. Each seen destination needs a saved snapshot
  by the time workers finish. Events may arrive in any such order. The
  proof assumes stable copies, mutex serialization, and a completed BFS
  and ordinary liveness pass before [checker.go](../checker.go) calls `check`.
* `Writer.Index.faithful` and `Fingerprint.faithful` require collision-free
  concrete and extended fingerprints on the modeled domains separately.
  The encoding proof adds no protection against a TLC fingerprint collision.
* The verdict theorems concern successful evaluation and graph collection.
  Cancellation, resource exhaustion, writer errors, missing snapshots and
  evaluator exceptions are outside those theorems. The model abstracts
  diagnostic formatting, CLI parsing, Go memory management and scheduling.
  It does not mechanically translate or certify the Go source or binary.
* The end-to-end proof covers the finite-state safety fragment. The
  project makes no claim about unrestricted temporal quantification or
  Java TLC parity.
