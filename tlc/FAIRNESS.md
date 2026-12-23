# Fairness under `\EE`: specification

**Implementation update.** The Go checker supports `WF` and `SF` on both
sides under `-refinement`. The [Lean proof](lean_proof/README.md#complete-fair-cycle-search)
covers both branches of the fair-cycle search on the finite product graph.
Go records exact strong-fairness enable sets and prunes components in place
of guessing commitments. The proposal and original measurements below
describe the baseline at `a50bc4f`. See [the progress log](PORT_PROGRESS.md)
for the subsequent test runs and limits.

This document says what `-refinement` must do when either side of a hidden refinement has a fairness condition, gives a complete algorithm for finite models, and lists the tests that decide whether an implementation is correct.

"Must" marks a requirement. Requirements are numbered R1 to R13.

## 1. Baseline behavior

tlago refuses fairness under `-refinement` on both sides:

- Implementation fairness: `-refinement does not support fairness or other temporal conjuncts in the implementation`
- Abstract fairness: `unsupported refinement formula ... without fairness`

Fairness was also hidden behind an operator, a `LET`, and a bounded `\A`, and written as `[]<>` and `~>`. tlago rejected all of these. **No fairness condition inside a checked `\EE` property was silently ignored.**

The 16 cases in section 6.1 were run through tlago with fairness removed. All 16 safety verdicts were right. But 7 of the 16 refinements are false *only* because of fairness, so the safety check alone cannot decide them.

One gap is worth closing now. This theorem is skipped without a message if another `\EE` property is selected, because its consequent is a conjunction and not a bare `\EE`:

```tla
THEOREM Spec => (\EE h : Inner(h)!Spec) /\ WF_x(A)
```

**R1.** If a theorem's antecedent is the configured specification and its consequent contains `\EE` in a form that is not checked, tlago must print a warning naming the theorem.

## 2. What is being checked

```
Impl  ==  IInit /\ [][INext]_iv /\ L_I
Abs   ==  AInit /\ [][ANext]_<<v,h>> /\ []Inv /\ L_A

Check:  Impl => \EE h : Abs
```

`L_I` and `L_A` are conjunctions of `WF_u(A)` and `SF_u(A)`. `v` is visible (mapped from the implementation) and `h` is hidden.

The property holds when, for **every** behavior satisfying `Impl`, there is **one** infinite sequence of `h` values, possibly after adding finitely many stuttering steps between consecutive states, that satisfies all of `Abs`, including `L_A`.

With `<<A>>_u == A /\ (u' # u)`:

| Condition | Satisfied when |
|---|---|
| `WF_u(A)` | infinitely often `<<A>>_u` is disabled, or infinitely often an `<<A>>_u` step occurs |
| `SF_u(A)` | `<<A>>_u` is disabled from some point on, or infinitely often an `<<A>>_u` step occurs |

### Four consequences that are easy to miss

1. **A nonempty witness set proves nothing about fairness.** The safety search shows that some hidden run survives every prefix. Every one of those runs may be unfair.
2. **Fairness belongs to one run.** If different runs in the set take the fair action at different times, none of them need be fair.
3. **Hidden steps count.** A hidden step can satisfy `L_A`. While the implementation stutters forever, the abstraction may take infinitely many hidden steps. Between two implementation steps that change the state, it may take only finitely many.
4. **`\EE` does not distribute over the conjunction.** `\EE h : (S /\ L)` is stronger than `(\EE h : S) /\ (\EE h : L)`.

## 3. Requirements

### Accepted formulas

**R2.** Accept `WF` and `SF` conjuncts in the implementation and inside `\EE`, including through operators, `LET`, `INSTANCE`, and `\A` over a finite constant set. Both published examples use `\A p \in Proc : WF_vars(...)`.

**R3.** Reject every other temporal conjunct (`<>P`, `[]<>P`, `P ~> Q`, and `WF` under a disjunction, negation, or implication) with an error that names its location. Never skip one.

### Evaluating actions and `ENABLED`

**R4.** Evaluate `ENABLED <<A>>_u` for an abstract action over the *abstract* variables, before the refinement mapping is substituted. The mapping replaces the unprimed state; the primed variables are bound by `ENABLED`. Example: with `x <- 0`, the action `x = 0 /\ x' = 1` is always enabled, although no implementation step can match it.

> Ordinary (non-`\EE`) TLC and tlago both gave correct verdicts on five probes of this with the mappings `x <- 0`, `x <- y-y` and `x <- y%2`. It has not been tested with private hidden slots, which is what this feature needs.

**R5.** `ENABLED` must quantify over the primed hidden variables too, and must not use the prebound concrete successor that `refinement.step` uses.

**R6.** Never infer `ENABLED` from recorded graph edges when a `CONSTRAINT` or `ACTION_CONSTRAINT` is active. A pruned edge would make an enabled action look disabled.

**R7.** Evaluate `<<A>>_u` on the actual pair of extended states. One pair can satisfy several fairness actions, whichever disjunct generated it.

### Behaviors to consider

**R8.** Give every concrete state a stuttering self-loop. An implementation without fairness may stop anywhere; `L_I` decides which stops are allowed.

**R9.** Only implementation behaviors satisfying `L_I` can be counterexamples. If a safety prefix cannot be extended to a fair behavior, it is not a violation. This matters only when `L_I` is not machine closed, for example when `WF` is applied to something that is not a subaction of `INext`. If a constraint is active, still report the prefix, because leaving the bound may be what makes it extendable.

### Verdicts

**R10.** There are three outcomes: holds, violated, and **undetermined**. Reaching a resource limit, or using an incomplete method that fails, is undetermined. It must exit nonzero and must not print `No error has been found`.

**R11.** A violation must come with a lasso: a finite prefix, then a cycle or "Stuttering", in TLC's usual liveness trace format. The lasso must satisfy `L_I`.

**R12.** Say which kind of violation it is: no hidden value fits the prefix (safety), or hidden values fit but no choice is fair (liveness).

**R13.** Keep rejecting `SYMMETRY` and `VIEW`. With a constraint, say that the verdict covers only behaviors within it.

## 4. Algorithm

This procedure is complete for finite graphs. `eefair.py` in `ee-oracle/fair/` is a working reference.

### Step 0: safety

Run the existing search. If a witness set becomes empty, report it (subject to R9). Keep the reachable pairs `(s, K)`. Two details of today's `search` have to change: it clears `p.w` after expansion, and it discards duplicate pairs without recording the edge.

If `L_A` is empty, stop here.

### Step 1: turn fairness into marks

Give each fairness conjunct one bit. A run is fair when it sees every bit infinitely often.

- **`WF_u(A)`:** set the bit on every state where `<<A>>_u` is disabled, and on every `<<A>>_u` step.
- **`SF_u(A)`:** guess. At any point a run may commit to "A is never enabled again". After that, states where A is enabled are forbidden, and the bit is always set. Without that commitment, only `<<A>>_u` steps set the bit.

`n` strong conditions give at most `2^n` committed copies of the graph, plus one uncommitted copy. Apply this to both sides. The uncommitted copy never counts as fair.

### Step 2: step profiles

For visible values `a` and `b`, compute the profile `R(a,b)`: a map from `(k, k')` to a set of bits. It has an entry when the abstraction can go from hidden state `k` to `k'` while the visible value goes from `a` to `b`:

- `a = b`: zero or more hidden steps, or stuttering.
- `a # b`: hidden steps, one step that changes `a` to `b`, then hidden steps.

The bits are the **union over all such paths**, counting both the states and the steps on them.

Profiles compose:

```
(X ; Y)(k, m)  =  union over j of  X(k, j) | Y(j, m)
```

The union is safe because of how it is used in step 4. A run going round a cycle forever can take a different path on each lap, so it collects every bit that any path offers.

### Step 3: implementation cycles

For each concrete state `s` in a strongly connected component that can satisfy `L_I`, explore paths from `s` back to `s`. For each, track the pair (implementation bits seen, composed profile).

Two reductions are exact:

- Drop a pair if another at the same state has at least the same implementation bits and an entrywise smaller-or-equal profile.
- After finishing `s`, delete it from the graph. Any fair cycle through `s` has already been covered.

### Step 4: test each cycle

Take a cycle at `s` with every implementation bit set and profile `P`. For each minimal reachable `K` at `s`, view `P` as a graph on hidden states. The abstraction can follow this cycle forever if and only if some strongly connected component reachable from `K` has edges whose bits together cover all of `L_A`.

If there is no such component, the prefix reaching `(s, K)` plus this cycle is a counterexample. If no cycle fails, the property holds.

### Why it is correct

- **Violations are real.** The lasso is a fair implementation behavior, and step 4 has ruled out every hidden run over it.
- **Nothing is missed.** Both sides are finite, so the set of violating behaviors is omega-regular. If it is nonempty, it contains one of the form prefix plus repeated cycle, with the cycle starting and ending at the same concrete state. Step 3 covers its profile or a dominating one.
- **It terminates.** There are finitely many profiles.

### Cost

There can be about `2^(m * |H|^2)` profiles for `m` conditions and `|H|` hidden states. This is unavoidable in the worst case, since the problem is PSPACE-hard. In the reference oracle, the published cache with one processor finishes in seconds. The two-processor model did not finish within 200 seconds in Python when both `SF` conditions were kept.

### Fast path

If every reachable witness set has exactly one element, the hidden run is determined by the visible history. Then check the ordinary product graph for a cycle that satisfies `L_I` and violates one conjunct of `L_A`:

- violates `WF_u(A)`: `<<A>>_u` always enabled on the cycle and never taken
- violates `SF_u(A)`: `<<A>>_u` enabled somewhere on the cycle and never taken

This is exact, and it is what TLC's liveness checker already searches for. It covers history variables such as those in Disk Paxos.

## 5. Suggested changes in tlago

| Where | Change |
|---|---|
| `prepareRefinement` | Replace the `GetTemporals()` rejection with collection of `L_I`, applying R3 |
| `refinement.decompose` | Collect `WF`/`SF` conjuncts with their contexts into a new field, instead of failing |
| `refinementGraph` | Add stuttering self-loops for the fairness phase; keep the `(s, K)` pairs and their edges |
| `liveness_ast.go`, `liveness_expr.go` | Reuse the existing `ENABLED` and action leaves to compute marks. First test them on extended states (R4, R5) |
| `refinementGraph.check` | Run the fairness phase after `search` succeeds |
| `refinementGraph.report` | Print a lasso (R11) and the kind of violation (R12) |
| `tlc/lean_proof` | State a separate theorem. The current one covers safety only, and its finite-branching argument does not extend to fairness |

A workable order:

1. R1, plus the test suite with every fair case expecting "unsupported".
2. Implementation fairness only (`L_A` empty). For machine-closed specs, the existing safety search already gives the answer.
3. The fast path. Report "undetermined" when a witness set has more than one element.
4. The complete procedure.

## 6. Acceptance tests

An implementation passes when every verdict below matches.

### 6.1 Small cases

The modules are in `ee-oracle/fair/specs`. Each case was also run through four deliberately wrong checkers. The last column shows which of them get that case wrong.

- **safety:** ignores `L_A`
- **patchwork:** combines marks across different runs in the witness set
- **no hidden:** allows no hidden steps while the implementation stutters
- **SF as WF:** treats strong fairness as weak

| Case | Implementation | Abstraction, `h` hidden | Expected | Tests | Caught |
|---|---|---|---|---|---|
| 1a | `Toggle`, `WF(Tog)` | `F1`, `WF(Tog)` | holds | basic progress | |
| 1b | `Toggle`, none | `F1`, `WF(Tog)` | **violated** | implementation may stop | safety |
| 2a | `Idle` | `F2`, `WF(Tick)` | holds | endless hidden work | no hidden |
| 2b | `Toggle`, `WF(Tog)` | `F2`, `WF(Tick)` | **violated** | safety violation still found | |
| 3 | `Toggle`, `WF(Tog)` | `F3`, `WF(Switch)` | **violated** | no single fair run | safety, patchwork |
| 3s | `Toggle`, `WF(Tog)` | `F3`, none | holds | control for case 3 | |
| 4a | `Toggle`, `WF(Tog)` | `F4`, `WF(Tog)`, `WF(Stop)` | holds | enabled only on and off | |
| 4b | `Toggle`, `WF(Tog)` | `F4`, `WF(Tog)`, `SF(Stop)` | **violated** | strong fairness | safety, patchwork, SF as WF |
| 5a | `Idle` | `F5`, `H = {0,1}`, `WF(Act)` | holds | `ENABLED` depends on `h` | |
| 5b | `Idle` | `F5`, `H = {1}`, `WF(Act)` | **violated** | same, no escape | safety |
| 6a | `ToggleStop`, `WF(Next)` | `F6`, `WF(Next)`, `WF(Stop)` | holds | must predict an infinite future | |
| 6b | `ToggleStop`, none | `F6`, `WF(Next)`, `WF(Stop)` | **violated** | same, implementation may stall | safety |
| 7a | `ToggleStop1`, `WF(Tog)`, `SF(Stop)` | `F4`, `WF(Tog)`, `SF(Stop)` | holds | strong fairness in the implementation | |
| 7b | `ToggleStop1`, `WF(Tog)`, `WF(Stop)` | `F4`, `WF(Tog)`, `SF(Stop)` | **violated** | weak is not enough | safety, patchwork, SF as WF |
| 8a | `Toggle`, `WF(Tog)` | `F7`, `WF(Next)` | holds | hidden steps before each visible one | |
| 8b | `Toggle`, none | `F7`, `WF(Next)` | **violated** | hidden clock forces visible steps | safety, patchwork |

**Case 3 is the most important.** `x` may toggle only while `h = "wait"`, but `WF(Switch)` forces `h` to leave `"wait"`. At every moment some run is still waiting and another has just switched, so the witness set never empties and every mark keeps appearing. No single run does both.

**Case 6a** separates complete methods from simulation-based ones. The abstraction must decide at the start whether the run will ever stop, so no state-by-state matching works. "Undetermined" is acceptable here for an incomplete method; "violated" is not.

### 6.2 Published examples

| Refinement | Hidden | Expected | Confirmed by |
|---|---|---|---|
| Lamport's fair write-through cache (`MCLiveWriteThroughCache`), 2 processors | `mem, ctl, buf` | holds | TLC and tlago, explicit mapping |
| Same, `SF` on `RdMiss \/ DoWr` weakened to `WF` | `mem, ctl, buf` | **violated** | TLC and tlago with explicit mapping; oracle without one |
| Same as published, 1 processor | `mem, ctl, buf` | holds | oracle |
| Same, 1 processor, no fairness on `RdMiss \/ DoWr` | `mem, ctl, buf` | **violated** | oracle |
| Lamport and Merz, `NewLinearSnapshot!Spec => LinearSnapshot!Spec` | `mem, istate` | holds | oracle; TLC and tlago through `NewLinearSnapshotPS` |
| Same, no fairness on `EndRd` | `mem, istate` | **violated** | oracle verdict, plus the argument in section 7 |

- The cache is in `tlaplus/Examples`, `specifications/SpecifyingSystems/Liveness`. Its `Memory.tla` hides these three variables with `\EE`, for the safety spec only.
- The snapshot modules are already in tlago, under `tlc/test_vectors/ee_oracle/lamport_auxiliary`. The model here has one reader, one writer, two values, and `Len(rstate[j]) < 3`.
- With one processor, `WF` in place of `SF` still holds in the cache. The mutant needs two processors.

### 6.3 Tests still to write

These have no module in the harness yet:

- R4 with a hidden variable: map `x <- 0` over an action that only changes `x`, with `h` in its guard.
- R9: an implementation that is not machine closed.
- R6: an implementation with a constraint that prunes a fair action.
- R3: each rejected form, checking the error and the exit status.

### 6.4 Random testing

`fuzz.py` compares the oracle with a separately written checker that enumerates lassos. They agreed on 60,000 random systems (17,579 hold, 42,421 violated). To test tlago, generate small random TLA+ modules, run both, and compare verdicts.

Among 6,000 random systems, the wrong checkers were exposed this often:

| Wrong checker | Wrong verdicts in 6,000 |
|---|---|
| safety | 778 |
| no hidden | 312 |
| patchwork | 140 |
| SF as WF | 6 |

Random testing alone is weak at catching strong-fairness bugs. Keep cases 4b and 7b.

## 7. Limits of the original evidence

- The complete algorithm has a reference implementation and random testing behind it. Its correctness argument above is a sketch, not a machine-checked proof.
- The oracle reads `ENABLED` from the dumped graph, so it does not itself follow R6. Only the snapshot model has a constraint, and there it matters. The lasso printed for the violated case stops at a state where the constraint pruned an enabled `DoWr`, so that lasso is not a genuine counterexample. The verdict is still right: a reader that begins and then stutters forever, with the writer idle, satisfies the weakened implementation and violates `WF(EndOp(r1))` or `WF(DoOp(r1))`. A correct implementation must print a lasso of this kind. The "holds" verdict is unaffected, because missing edges only add implementation behaviors to check.
- Fairness has not been run through tlago's `-refinement` path, because tlago rejects it today. The tlago results in 6.2 come from its ordinary liveness checker with explicit mappings.

## Running the harness

```sh
cd ee-oracle/fair
JAR=/path/to/tla2tools.jar ./run_fair.sh
JAR=/path/to/tla2tools.jar EX=/path/to/tlaplus/Examples \
  LAMPORT=/path/to/tlago/tlc/test_vectors/ee_oracle/lamport_auxiliary ./run_public.sh
python3 fuzz.py 6000
```
