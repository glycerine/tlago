# tlago

`tlago` parses TLA+ modules, checks their semantics with the Go port of SANY,
and runs the TLC model checker. The executable includes the standard modules
and bundled CommunityModules. Ordinary model checking runs without Java.

**Go and Java TLC agreed on 284 of 284 single-worker verdicts and
31 of 31 multi-worker verdicts** in the [regression comparisons](#java-tlc-parity).
Every multi-worker case matched in three rounds.

tlago supports exhaustive checking, simulation, liveness, counterexample
traces, checkpoint recovery, and distributed execution. See
[known limitations](#known-limitations) and [reporting issues](#reporting-issues).

The optional [refinement checker](#refinement-with-hidden-variables) adds
finite-state temporal hiding (`\EE`) to tlago.

## Get started

With Go 1.26 or newer, run these commands from the repository root.

```sh
go build -p 8 -o bin/tlago ./cmd/tlago
./bin/tlago -help
./bin/tlago -workers 2 examples/counter/Counter.tla
```

TLC finds `Counter.cfg` beside the module. The counter cycles through four
distinct states and satisfies `TypeOK`. To see a counterexample, select the
configuration that checks `BelowLimit`. This run exits with a nonzero status
when the counter reaches 3.

```sh
./bin/tlago -config examples/counter/CounterViolation.cfg examples/counter/Counter.tla
```

`make build` runs `go install ./cmd/tlago`. Use `tlago` if the Go installation
directory is on your `PATH`. In an unpacked release archive use `./tlago`
(`tlago.exe` on Windows). Run in a writable directory because TLC creates
metadata and can write trace-exploration files near the model.

To try your own model, start with a small one whose result you know. Run
`tlago check Spec.tla` to check the module, then `tlago Spec.tla` to run TLC
with `Spec.cfg`. When comparing with Java TLC, use the same configuration,
worker count and seed. Compare the verdict, state counts and counterexample.

## Java TLC parity

On December 22, 2026, two independent runs of the
[377-case single-worker comparison](tlc/test_vectors/verdicts.tsv) produced byte-identical
reports. The checker compares exit status, which properties failed, and
any additional postcondition failures. This catches disagreements that
an exit-code comparison alone would miss.

| Measurement | Go and Java TLC agreed |
| --- | ---: |
| Successful searches with distinct states and an empty queue | 194 / 194 |
| Violations, including safety, liveness and deadlock | 90 / 90 |
| **Model-checking verdicts** | **284 / 284** |
| Additional cases outside the verdict count | 93 / 93 |
| Generated, distinct and queued state counts where both reported them | 331 / 331 |

The 93 additional cases include 32 zero-state successes, one explicit early
stop and 60 errors. State counts are a separate measurement across the same
cases.

The [multi-worker comparison](tlc/PARITY.md#multi-worker-verdicts) uses
the Java tests' worker settings of 2, 3, 4, 10 and `auto` (8 here).
All 31 verdict cases and four separate error cases matched in each round.
The comparison allows workers to explore states in different orders.
When two temporal properties compete to fail first, both checkers replay
each counterexample and must agree on the property it violates.

These results cover local breadth-first search. Simulation, depth-first
search, distributed execution and the Go-only `\EE` extension are outside
these comparisons. Full Java TLC parity remains open. Four models still
produce different [coverage reports](tlc/PARITY.md#reproduce-the-differences).

Run either command from the repository root on Linux with Go, Java 21 and
Python 3.9 or newer installed. Both use the bundled Java TLC revision
`8f4bc8b`. The reports are `.cache/tlc-verdicts.jsonl` and
`.cache/tlc-multiworker.jsonl`.

```sh
taskset -c 0-7 python3 scripts/compare-tlc.py --verdicts
taskset -c 0-7 python3 scripts/compare-tlc.py --multi-worker
```

## Refinement with hidden variables

Use `-refinement` to check whether **every concrete behavior has a matching
abstract behavior** when some abstract variables are private. The
[history example](examples/refinement/History.tla) maps the abstract variable
`x` to the last element of `xhist`. The [abstract model](examples/refinement/Abstract.tla)
uses `foo` to predict the next value. After the initial 0 the implementation
can choose either 1 or 2, then alternates. Each trace may choose its own initial `foo`, and that
choice must remain consistent with every later step.

```sh
./bin/tlago -refinement -workers 2 examples/refinement/History.tla
```

Expect `Checking refinement Refines`, five distinct concrete states, and
successful completion. To try a failing version in a working copy, change the
assignment in `Abstract.tla` to `foo' = foo`. The checker prints the concrete
prefix where the first alternation becomes impossible and exits with status 13.

The example defines a named property in the implementation module.

```tla
Abstract(foo) == INSTANCE Abstract WITH x <- Last(xhist)
Refines == \EE foo : Abstract(foo)!Spec
```

Select the behavior and property in the [configuration](examples/refinement/History.cfg).

```text
SPECIFICATION Spec
PROPERTY Refines
```

You can also keep `SPECIFICATION Spec` alone in the configuration and write
the implication directly in the root module.

```tla
Abstract(foo) == INSTANCE Abstract WITH x <- Last(xhist)
THEOREM Spec => \EE foo : Abstract(foo)!Spec
```

With the flag, TLC checks each selected `\EE` property and each direct
`\EE` theorem whose antecedent names the configured specification.
A named property also works with `INIT` and `NEXT`. For a fully explicit mapping,
use the ordinary TLC `PROPERTY` mechanism without the flag.

### Scope and cost

- The abstract formula must expand to `Init /\ [][Next]_vars`, optionally with
  boxed state predicates such as `[]TypeOK`. Hide one or more variables with
  `\EE h, k : ...`. Include each in the stuttering subscript `vars`. Use ordinary
  TLC assignments or finite enumeration to give every hidden variable a value
  in `Init` and each enabled action. `UNCHANGED` works in actions.
- Use finite concrete and hidden state spaces. The checker retains the
  concrete graph admitted by model and action constraints. For each prefix
  it tracks all possible hidden states, including changes during concrete
  stuttering. It revisits a concrete state when the set of possibilities
  differs. The number of sets can grow exponentially. An unbounded hidden
  counter can prevent termination.
- Both specifications may include conjunctions of weak and strong fairness
  (`WF` and `SF`), including `\A` over a finite constant set. Other temporal
  conditions such as `<>P` or `P ~> Q` are unsupported in these conjunctions.
  Ordinary configured invariants and separate liveness properties still run
  through TLC. A matching theorem with a nested, unselected `\EE` produces
  a warning naming the theorem.
- Use a fresh local breadth-first run. Multiple workers are supported.
  Simulation, DFID, recovery, time limits, debugger runs, `VIEW`, and
  `SYMMETRY` are incompatible with this option. Without `-refinement` TLC
  skips the extra graph recording and witness search.

### Fairness under temporal hiding

In this example `h` records the previous value of `x`. Check `Toggle.tla`
with `SPECIFICATION Spec` and `PROPERTY Refines` in `Toggle.cfg`.

```tla
---- MODULE Toggle ----
VARIABLE x
Next == x' = IF x = 0 THEN 1 ELSE 0
Spec == x = 0 /\ [][Next]_x /\ WF_x(Next)
Refines == \EE h : h = 0 /\ [][Next /\ h' = x]_<<x,h>> /\ WF_x(Next)
====
```

`tlago -refinement Toggle.tla` succeeds. Remove `/\ WF_x(Next)` from
`Spec` alone and TLC reports a liveness violation. The implementation
can now stay at `x = 0` forever.

Each fair implementation behavior needs **one hidden run satisfying all
abstract conditions together**. A different witness taking a fair action
at every step is insufficient. Hidden actions may run indefinitely when the
implementation stops. Between concrete steps the checker allows any finite
number of hidden actions.

With only implementation fairness, the safety search checks a failing
prefix for a fair continuation before reporting it. With abstract fairness,
the checker also searches cycles, tracking which hidden states each path
connects. This search can take exponential time and space. Each side supports
up to 64 fairness conditions after expansion. Exceeding the limit gives an
undetermined result and a nonzero exit status.

A safety violation exhausts the possible hidden values. A liveness violation
means every prefix has a witness but no single run is fair. The trace ends
with a loop or stuttering. Constraints limit the verdict to the explored
graph. If a safety prefix has no fair continuation within a constraint,
the checker reports the prefix separately because leaving the bound may
allow a fair extension. Action enabledness always uses the unconstrained
action. Use `-deadlock` if terminal states are intentional.

See [the fairness specification](tlc/FAIRNESS.md) and
[the executable cases](tlc_refinement_fair_test.go). The latter include
Case 3 and an independent closed-walk check of 24 generated abstractions.

The [Lean 4 project](tlc/lean_proof/README.md) proves correctness of the
safety search and the [complete fair-cycle search](tlc/lean_proof/EE/Verdict.lean).
For the finite product graph supplied by the safety phase, both the general
search and the singleton shortcut accept exactly when each fair implementation
behavior admits one fair hidden run. These are proofs of mathematical models.
They assume complete graph recording, correct TLC evaluation and collision-free
fingerprints on the checked domains.

## Commands

Direct TLC flags, `modelcheck`, and `mc` share the same runner and accept
Java TLC command-line flags.

```sh
tlago -workers auto -config MC.cfg MC.tla
tlago modelcheck -workers auto -config MC.cfg MC.tla
tlago mc -workers auto -config MC.cfg MC.tla
```

| Command | Purpose |
| --- | --- |
| `parse FILE...` | Parse TLA+ modules. |
| `check FILE...` | Parse and check module semantics. |
| `modelcheck` / `mc` | Run TLC, the default command. |
| `repl-expr 'EXPR'` | Evaluate an expression, optionally with `-spec FILE`. |
| `checkimplfile` | Monitor implementation trace files. |
| `server`, `worker`, `fpserver`, `worker-fpserver` | Run distributed TLC roles. |
| `sany-xml` | Export the checked SANY graph as XML. |
| `apalache-json` | Export Apalache JSON IR. |

Run `tlago -help` for the flag reference or `tlago help modelcheck` for TLC
options. Use `-I DIR` to add a module search directory. TLC returns 0 on
success. Check the diagnostics and nonzero status to distinguish a violation
from a configuration or execution error.

For symbolic model checking, see [apalache-go](https://github.com/glycerine/apalache-go).

## Known limitations

- The [Java TLC comparison](#java-tlc-parity) covers a specific regression
  corpus. Coverage counts and source locations still differ on four models.
- Distributed roles use native Go protocols. Use the same tlago build for
  the coordinator, workers and fingerprint servers. Java RMI peers are
  incompatible, and testing covers only some network failures.
- Checkpoint updates span multiple files and stores. An interruption can
  leave a partial checkpoint. Keep an independent copy of important inputs
  and the last known good checkpoint.
- SANY XML and Apalache JSON exports can differ from their reference tools.
  JVM-specific instrumentation and some diagnostic details also differ.

## Reporting issues

[Open an issue](https://github.com/glycerine/tlago/issues) with the smallest
`.tla` and `.cfg` files that reproduce the problem, including required imports.
Include the command, tlago version or commit, operating system, architecture,
worker count, seed, exit status and console output. Describe the expected
result and what happened. If you compared with Java TLC, include its version
and result. Remove credentials and private data before sharing files or logs.

## Development

The [test inventory](tlc/TODO_TEST_PORT.md) records translations for 1,260 of
1,269 Java test-method contexts. Long stress tests remain outside routine runs.

`make test` runs the guarded `tlc` package suite. The end-to-end refinement
tests live in the root package. Both test commands use Python 3.

```sh
make test
python3 scripts/test-fast.py --package . --run '^TestRefinement'
make vet
```

[TestRefinementRandomHistory](tlc_refinement_random_test.go) generates eight
finite walks per run. For each walk it checks both directions of refinement.
Ordinary TLC checks the projection of the history-augmented walk. With
`-refinement`, TLC checks that every original behavior admits the hidden
history. A third run forbids one reachable history and checks the reported
counterexample, including the extra step needed by a delayed recorder.

The default seeds are 0 through 7. Set `TLAGO_EE_SEED` to the first seed of
another batch. Use `-v` to print the generated TLA+ modules for a single seed.

```sh
TLAGO_EE_SEED=128 python3 scripts/test-fast.py --package . --run '^TestRefinementRandomHistory$'
TLAGO_EE_SEED=131 taskset -c 0-7 go test . -count=1 -v -run '^TestRefinementRandomHistory$/^seed_131$'
```

The [offline refinement suite](tlc/test_vectors/ee_oracle/README.md)
checks all 19 supplied oracle verdicts and 15 more cases using Lamport and
Merz's original modules. Run `taskset -c 0-7 go test -tags=ee_oracle
-count=1 . -run '^TestEEOracleFair'` for the one-processor cache and bounded
snapshot with and without progress assumptions. Both two-processor cache
cases are skipped under the short-test limit. The `ee_oracle` tag keeps the larger models out of
routine tests. Allow up to 24 hours per case by disabling Go's package timer.

```sh
taskset -c 0-7 go test -tags=ee_oracle -p=1 -count=1 -timeout=0 -v . -run '^TestEEOracle'
```

### Preparing a release archive

Run `make test` and `make vet`, then `make dist`. The last command builds a
native binary and packages it with the examples, README, license and
[third-party notices](THIRD_PARTY_NOTICES.md) in `dist/`.

From `dist/`, verify the checksum with `sha256sum -c FILE.sha256` on Linux
or `shasum -a 256 -c FILE.sha256` on macOS. Replace `FILE.sha256` with the
generated checksum filename. Unpack the archive outside the checkout on
the target system and repeat the [counter checks](#get-started) using the
bundled executable. Preserve the licenses and notices when redistributing.

## License

Copyright © 2026 Jason E. Aten, Ph.D.

[MIT license](LICENSE)
