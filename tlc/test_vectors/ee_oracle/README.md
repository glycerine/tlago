# \EE test oracle

## Run the Go TLC checks

From the repository root, run the [Go tests](../../../tlc_refinement_oracle_test.go)
against the checked-in modules. The tests build temporary TLA+ wrappers and run
the shared TLC CLI with one worker. They require neither Java nor a download.

```sh
taskset -c 0-7 go test -tags=ee_oracle -p=1 -count=1 -timeout=0 -v . -run '^TestEEOracle'
```

The original safety cases have a 24-hour deadline per child process. The build tag separates these
checks from the routine suite, and `-timeout=0` turns off the shorter Go
package deadline. The complete run took about 86 minutes on the development
machine. To replay just the two-reader, two-writer Afek abstraction,
use `-run '^TestEEOracleLamport$/^AfekSimplified_to_NewLinearSnapshot$'`.

### Fairness cases

Run the [fairness specification](../../FAIRNESS.md) examples separately with

```sh
taskset -c 0-7 go test -tags=ee_oracle -count=1 -v . -run '^TestEEOracleFair'
```

The one-processor write-through cache and one-reader, one-writer snapshot
must refine their fair abstractions. Removing cache miss and write progress
or reader completion must produce a liveness violation. The snapshot
counterexample must show a reader starting and then stuttering with the
writer idle. Two-processor cache checks are retained with a slow-test skip.
The [small cases and generated models](../../../tlc_refinement_fair_test.go)
run without the build tag.

### Expected results

`TestEEOracle` uses the 19 verdicts in [run.sh](run.sh). Fourteen refinements
hold. The MinMax, SendInt, cache and FIFO mutants must report an action
violation with a trace. EWD840 must report an initial state that fails the
animation's narrower initialization. These five tests require exit 13 from
the refinement check. The reverse animation projection has no hidden variable
and runs as an ordinary TLC safety property. The other 18 use `-refinement`.

The tests use the supplied concrete configs. Abstract queue bounds become
boxed predicates inside `\EE` so they also apply to hidden steps. Fresh
parameters keep same-named variables such as `ctl` and `buf` independent.
Only temporary copies receive the two Disk Paxos corrections and the FIFO
and cache mutations from `run.sh`. The other two mutants are supplied in
[toy](toy). See [the case descriptions](EE_EXAMPLES_TO_CHECK.md).

`TestEEOracleLamport` checks 15 positive cases in the
[original modules](lamport_auxiliary/README.md). Each row starts with a
concrete specification and hides the indicated variables in the target.

| Concrete module | Abstract module and hidden variables |
| --- | --- |
| MinMax2 | MinMax1 (`y`), MinMax2H (`h`) |
| MinMax1 | MinMax2 (`min, max`) |
| SendInt1 | SendInt2 (`z`), SendInt1P (`p`) |
| SendSetUndo | SendSetUndoP (`p`), SendSet (`y`) |
| SendSeqUndo | SendSeqUndoP (`p`), SendSeq (`y`) |
| Hour | HourMin (`m`), Hour's `SpecS` (`s`) |
| AfekSimplified | AfekSimplifiedH (`h`), NewLinearSnapshot (`mem, rstate, wstate`) |
| NewLinearSnapshot | NewLinearSnapshotPS (`p, s`), LinearSnapshot (`mem, istate`) |

These checks concern finite safety models. They omit fairness and symmetry
reduction. The snapshot cases use two readers, two writers, two register
values and the supplied `Model_1` bounds. Afek limits each writer's `wrNum`
to less than 2. NewLinearSnapshot limits each reader's `rstate` length to
less than 3. The comparison checks the original specifications directly
through `INSTANCE`. It does not run every Toolbox invariant or proof.

### Sources

The Go tests read the repository's Examples, SimulationNQSpec and TLAPS
modules alongside [wrap](wrap) and [toy](toy). [Fifo.tla](fifo/Fifo.tla)
and [POFifo.tla](fifo/POFifo.tla) come from
[lorin/tla-prophecy at the revision pinned in run.sh](https://github.com/lorin/tla-prophecy/tree/764fd974441d78594b86aaa32a6870eb58e0ca2c)
with its [Apache 2.0 license](fifo/LICENSE).

## Original graph oracle

`./run.sh` fetches the public specs at pinned commits, has TLC (v1.8.0) dump both state graphs, and checks
`Impl => \EE hidden : Abs` with `eecheck.py`, a subset construction over the visible variables.
Each line shows expected and actual verdicts; the exit code is nonzero on a mismatch.

Limits: safety only (fairness ignored), finite graphs, exact visible-value match. A state constraint on Abs can cause false failures.
`toy/` holds small rewrites of examples described in Lamport & Merz, "Auxiliary Variables in TLA+"; they are not the authors' files.
`wrap/` holds model configs and wrappers for upstream specs. run.sh patches two lines of the disk Paxos specs (see comments).
