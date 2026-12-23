# Java TLC parity audit

December 22, 2026

**Go and Java TLC agreed on 284 of 284 single-worker verdicts and
[31 of 31 multi-worker verdicts](#multi-worker-verdicts).** These are
separate measurements of local breadth-first search. Full parity remains
open, including four coverage differences below.

## Model-checking verdicts

Run from the repository root with Go, Java 21 and Python 3.9 or later.

```sh
taskset -c 0-7 python3 scripts/compare-tlc.py --verdicts
```

The [manifest](test_vectors/verdicts.tsv) lists 377 distinct commands across
304 fixture directories, including 220 directories with verdicts. Each
case names an existing Go translation of a Java test. The selection covers
short local breadth-first checks with known inputs, including 100 legacy
suite commands. It excludes simulation, DFID, multi-worker and distributed
execution, custom Java test overrides, generated trace rechecks, the Go-only `\EE` extension and long workloads. The selection
is a regression corpus, with no claim of statistical sampling or completeness.

| Primary outcome | Java and Go matches |
| --- | ---: |
| Success with distinct states and an empty queue | 194 |
| Invariant violation in an initial state | 8 |
| Invariant violation during exploration | 18 |
| Initial property violation | 2 |
| Action property violation | 5 |
| Temporal property violation | 47 |
| Deadlock | 2 |
| Failed assertion | 2 |
| Failed postcondition | 2 |
| Unwitnessed `_POSSIBLE` predicate | 4 |
| **Verdicts** | **284** |

The denominator excludes 93 additional comparisons. All 32 zero-state
successes matched. [TLCSet](test_vectors/models/TLCSet/TLCSet.tla) explicitly
requests termination and succeeded with one state queued on each side.
The other 60 checks ended in parsing, configuration, evaluation or other
errors. Matching errors earn no verdict credit. For example, exit 10 can
mean an assumption failed to evaluate. The six such cases are counted
among the 60 errors. The harness checks those exits and error presence
without claiming equivalent diagnostics.

### What the comparison checks

The [runner](../scripts/compare-tlc.py) verifies the bundled Java revision
`8f4bc8b73ad1202774a6bf70143436f8ba50aab0` and builds Go from the working
tree. Each side gets a private copy of the original fixture, one worker,
seed 1, fingerprint polynomial 0, no periodic checkpoint, and no automatic
trace exploration. As in the model test harness, `-deadlock` disables
deadlock checking where specified. The [comparison code](../scripts/tlc_verdicts.py)
applies the test settings for cyclic overrides, action composition, partial
liveness checks and the serialized string input. `TLCSet` reads coverage
from the model, so that invocation enables coverage.

The manifest pins each Java exit, the ordered verdict message codes and
the case's membership in the denominator. Both CLIs must start BFS and
finish. The comparison checks the exit and all verdict messages, including
the failed property name, the assertion text and any subsequent postcondition
failure. It normalizes the timestamp in generated command-line invariant
names. The four `AssertError` fixtures that compare literal error text use
plain output because `-tool` changes the text they inspect. All four require
an explicit success message and final statistics.

The command fails on a changed baseline, disagreement, missing result or
nine-second per-process timeout. State counts are independent diagnostics.
All 331 pairs reporting final statistics agreed on generated, distinct and
queued states. Equal counts alone cannot establish equality of reachable
state sets. Counterexample bytes, coverage rows and runtime-specific
diagnostics are outside this verdict check.

The default report is `.cache/tlc-verdicts.jsonl`. Each line identifies the
case and arguments, with both results or a failure. Use repeatable `--case`
arguments and a separate report to investigate individual models.

```sh
taskset -c 0-7 python3 scripts/compare-tlc.py --verdicts \
  --case TestJavaLivenessOneBitMutexNoSymmetry --case TestJavaTLCSet \
  --report .cache/tlc-verdicts-focused.jsonl
```

### Disagreements found and fixed

* `OneBitMutexNoSymmetry`, `BlockingQueuePoisonApple`, `MCEWD687a` and
  `Prisoners` returned exit 13 on both sides. Only Go also failed a
  postcondition inspecting the counterexample. Interning names before
  the model values changed state fingerprints and cycle selection. The
  CLI starts each check with a fresh table, and SANY rebinds built-in
  names when it builds the context.
* With coverage enabled, Java succeeded on `TLCSet` while Go returned 10.
  A native Git hash with a zero release commit count violated the model's
  revision assumption. Local builds now expose the development tag to
  `TLCGet("revision")` when the count is zero and no revision was supplied.
  The CLI banner still identifies the native build.

This evidence comes from running the two executables. The [Lean proofs](lean_proof/README.md)
cover the refinement algorithms. They do not prove equivalence of the Java
and Go evaluators or model checkers.

## Multi-worker verdicts

The [multi-worker manifest](test_vectors/multiworker.tsv) covers 35 existing
Java test cases across 19 fixture directories. **31 verdicts and four
diagnostic cases matched in all three rounds.** A case gets credit once,
only if every round and required replay passes.

```sh
taskset -c 0-7 python3 scripts/compare-tlc.py --multi-worker
```

| Java worker setting | Verdict cases | Separate errors |
| --- | ---: | ---: |
| 2 | 7 | 0 |
| 3 | 2 | 0 |
| 4 | 5 | 2 |
| 10 | 1 | 0 |
| `auto` or available processors (8 here) | 16 | 2 |
| **Total** | **31** | **4** |

The 31 comprise five successes, ten invariant violations, 13 temporal
property violations, one `-continue` run that reports both `Inv1` and
`Inv2` despite exit 0, and two generated trace rechecks. Each generated
model must reproduce the `_inv` violation with four workers. The original
runs are checked too. `PrintTraceRace` and `TSnapShot` fail while evaluating
invariants. `Github317` and `Github317a` report an incompletely specified
action and an invalid sequence operation. Those four errors earn no
verdict credit. `DistributedTrace` is a local four-worker invariant
violation in both CLIs. Its inherited JUnit success assertion remains
[unresolved](#nine-unresolved-java-contexts).

### Selection and checks

At the pinned revision, 24 classes override `ModelCheckerTestCase`'s
one-worker default. The comparison includes 20 of them. It excludes
the ignored `TLCGetNonDeterminismTest`, the two slow `RandomSubsetNextT4`
cases and `DepthFirstTerminate`, which rejects multiple workers in DFID.
The other 15 cases come from the active `DumpLoadTraceTest` methods
that dump with `auto` and reload with one worker. JSON and TLC formats
are separate cases. The two ignored `AliasSub` cases remain excluded.
The five `Github971` tests use queue barriers in JUnit and their Go
translations. The CLI runs use the same configurations with natural
scheduling. The original barrier tests were also run separately.

The [comparison](../scripts/tlc_multiworker.py) uses the same pinned jar,
private fixtures and nine-second process limit as the single-worker run.
It fixes the seed at 1 except for `RandomElementT4`'s 15041980, uses
fingerprint polynomial 4 for dump/load and 0 otherwise, and disables
periodic checkpoints. The recovery case restores the original Java
checkpoint and requires recovery to complete. The CLI comparison omits
coverage and graph dumps. It generates trace specs only for the two
rechecks. Every run must report the expected worker count, a completed
BFS invocation and nonempty state statistics. The ten-worker case keeps
ten workers on the same eight CPUs.

* Compare the exit and the unordered collection of verdicts, including
  property names, repeated violations and postcondition failures.
  `Example1` must report both the temporal and postcondition violations.
* For [MC.cfg](test_vectors/models/CodePlexBug08/MC.cfg), `Xshrinks` and
  its negation can fail on different behaviors. Either can finish first.
  Each engine must reproduce its own violation. The other engine must
  also report the same property, exit and state counts on that exact
  trace. Both JSON and TLC dumps are checked in both directions.
* Require the manifest's generated, distinct and queued counts on 18
  fixed searches. `Github866` runs until every worker updates a register.
  Require its postcondition and an empty queue. Counts for interrupted
  searches and diagnostic errors are recorded separately. Worker order,
  depth, counterexample bytes and work before the first error can differ.

The report `.cache/tlc-multiworker.jsonl` records both sides for each case
and round. A mismatch or timeout fails the command. To focus on the
competing liveness workers, for example, run

```sh
taskset -c 0-7 python3 scripts/compare-tlc.py --multi-worker --repeat 5 \
  --case TestJavaLivenessMCDumpLoadTraceJSONAutoWorkers \
  --case TestJavaLivenessMCDumpLoadTraceTLCAutoWorkers \
  --report .cache/tlc-multiworker-mc.jsonl
```

Repeated runs sample worker schedules. They cannot establish equivalence
for every interleaving. This comparison covers local BFS only and does
not exercise the distributed protocol or multi-threaded simulation.

## Reproduce the differences

Run the [comparison](../scripts/compare-tlc.py) from the repository root with
Python 3, Go and Java 21 installed. It builds a fresh executable and uses
the [bundled TLC jar](../test_vectors/java-sany/tla2tools.jar). The script
checks the jar's revision and runs each checker on a separate temporary copy
of the same existing fixture. It needs no network access.

```sh
taskset -c 0-7 python3 scripts/compare-tlc.py
```

The command exits 1 while differences remain. It prints a unified diff of
coverage rows, omitting the time header and normalizing generated millisecond
IDs. Each model uses one worker, seed 1 and fingerprint polynomial 0. Each
CLI invocation has a nine-second limit. A timeout or missing result is an
error.

| Fixture | Generated / distinct / queued in both | Observed difference |
| --- | --- | --- |
| [test4](test_vectors/models/LegacySuiteTest4/test4.tla#L52) | 11 / 1 / 0 | Line 52, columns 41–60 shows `1:136` in Java and `1:81` in Go. |
| [test46](test_vectors/models/LegacySuiteTest46/test46.tla#L24) | 121 / 6 / 0 | Line 24, columns 32–78 shows 121,696 evaluations in Java and 120,464 in Go. Other counts differ too. |
| [test216](test_vectors/models/LegacySuiteTest216/test216.tla#L16) | 28 / 7 / 0 | The reports attribute evaluations of theorem references to different source ranges. Java prints 36 rows and Go prints 38. |
| [PossibleCountsTest](test_vectors/models/PossibleCountsTest/PossibleCountsTest.tla) | 4 / 3 / 0 | Java shows the generated `_Possible` tracking expressions. Go uses native tracking nodes. The reports contain 42 and 7 rows respectively. |

The fifth comparison replays [Github858](../tlc_github_858_java_test.go) on
[EWD998](test_vectors/models/EWD998/EWD998.tla) with the original simulation
and trace formats. Both CLIs exit 12 on the expected `Lvl` violation and
write byte-identical JSON and TLA+ action traces. Earlier Go code assigned
the automatic binary trace path to both modules' `_TLCTraceFile` constants.
The bridge now preserves each declaration and binds it in the owning module.
The IOUtils result record also resolves its field names against the active
intern table after a test resets it. The comparison checks the files because
the original state-100 assertion alone passed even when export failed.
Simulation work totals can vary while the reported counterexample stays equal.

## Scope of verification

The [upstream revision](https://github.com/tlaplus/tlaplus/tree/8f4bc8b73ad1202774a6bf70143436f8ba50aab0/tlatools/org.lamport.tlatools/test/tlc2)
matches `X-Git-Revision` in the jar. The audit compiled the 699 `test/tlc2`
Java source files against that jar, JUnit 4.12 and Hamcrest 1.3. Enumeration
included inherited JUnit 4 methods and JUnit 3 test methods on concrete
classes. An inherited method counts once per concrete class, before parameter
expansion. The audit matched all 626 active classes to the [inventory](TODO_TEST_PORT.md)
and checked that its linked Go files exist.

| Measurement | Result |
| --- | --- |
| Active Java contexts | 1,269 across 626 classes |
| Upstream ignored contexts | 39, excluded from active counts |
| Recorded translations | 1,260 of 1,269 |
| Successful Java reference executions | 549 invocations covering 533 contexts across 403 classes |
| Passing Java/Go pairs matched by model test name and linked Go file | 372 including 101 legacy suite pairs |
| Routine Go `tlc` suite | 17,892 passed, 15 skipped |
| Root TLC and related checks, counting only top-level tests | 590 passed, 94 skipped, 3 interrupted by the watchdog |
| Separate Go refinement checks | 48 passed |

These rows overlap. Java parameter rows, Go subtests and method translations
use different units. The audit did not revalidate every translated assertion.
The Java reference runs used the original test models with a separate
JVM per class. Go root checks ran in guarded batches. Three `RandomSubset`
cases passed before the trace fix and hit the 9.5-second guard on the rerun.
Their generated-trace tests ran the original checks successfully on the
updated code. The interrupted runs remain separate from the pass count.

Of 312 passing pairs that printed final state counts in both logs, 310 agreed
on generated, distinct and queued states. `Github866Test` waits for all
workers to evaluate the next-state relation. `RandomElementT4Test` uses
four workers and explicitly allows a schedule-dependent trace. Their counts
differed. Depth differed for `DiameterTest`, `Github866Test` and
`TLCGetAllTest`, also multi-worker cases. These observations alone do not
establish an incorrect reachable state set.

## Nine unresolved Java contexts

Four unmodified Java cases and their [Go translations](../tlc_source_reconciliation_java_test.go)
failed the inherited success assertion with the same TLC exit statuses.
The diagnostic command intentionally reports failures.

```sh
GOFLAGS=-tags=tlc_reconcile taskset -c 0-7 python3 scripts/test-fast.py --package . --run '^TestJava.*Reconciliation$'
```

| Java class | TLC exit in both | Observed behavior |
| --- | ---: | --- |
| `AssertExpressionStack` | 14 | Assertion failure and an unexpected trace exploration spec |
| `DepthFirstTerminate` | 255 | DFID rejected the original multiple-worker setting |
| `DistributedTrace` | 12 | Invariant violation and an unexpected trace exploration spec |
| `LivenessSymmetryWarning` | 13 | Liveness violation after the expected warning |

Four distributed model tests inherit an unconditional false assumption in
`DistributedTLCTestCase.setUp`. `InliningTest` requires HotSpot compiler
events in Java Flight Recorder. Neither group earns passing credit.
The audit excluded disabled long workloads. Java RMI interoperability,
arbitrary network partitions and all checkpoint failure phases remain
outside the verified behavior. The Go-specific `\EE` extension has its
[own verification](test_vectors/ee_oracle/README.md).
