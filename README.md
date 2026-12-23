# tlago

`tlago` parses TLA+ modules, checks their semantics with the Go port of SANY,
and runs the TLC model checker. The executable includes the standard modules
and bundled CommunityModules. Ordinary model checking runs without Java.

**Alpha release.** Exhaustive checking, simulation, liveness, counterexample
traces, checkpoint recovery, and distributed roles are implemented.
**Full Java TLC parity has not been reached.** The
[December 2026 comparison](tlc/PARITY.md) found four models with matching
verdicts and state counts but different coverage reports. The
[test inventory](tlc/TODO_TEST_PORT.md) records translations for 1,260 of
1,269 Java test-method contexts. Long stress tests remain outside routine runs.
Distributed roles use native Go protocols and require matching tlago builds.
See [ALPHA.md](ALPHA.md) for limitations and how to report discrepancies.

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
- This extension covers safety refinement. Fairness assumptions and general
  temporal formulas under `\EE` are unsupported. Ordinary configured invariants
  and separate liveness properties still run through TLC.
- Use a fresh local breadth-first run. Multiple workers are supported.
  Simulation, DFID, recovery, time limits, debugger runs, `VIEW`, and
  `SYMMETRY` are incompatible with this option. Without `-refinement` TLC
  skips the extra graph recording and witness search.

The [Lean 4 proof](tlc/lean_proof/README.md) establishes termination,
soundness and completeness for an executable model of this safety checker.
It assumes complete graph recording, correct TLC evaluation and
collision-free fingerprints on the finite domains being checked.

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

## Development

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
Merz's original modules. The `ee_oracle` tag keeps the larger models out of
routine tests. Allow up to 24 hours per case by disabling Go's package timer.

```sh
taskset -c 0-7 go test -tags=ee_oracle -p=1 -count=1 -timeout=0 -v . -run '^TestEEOracle'
```

`make dist` uses Python 3 to package the binary, examples, and
[third-party notices](THIRD_PARTY_NOTICES.md) in `dist/`.

## License

Copyright © 2026 Jason E. Aten, Ph.D.

[MIT license](LICENSE)
