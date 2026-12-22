# `\EE` examples to check

The idea under test: take published TLA+ specs with auxiliary history variables, hide those variables with `\EE`, and confirm that the refinement still holds.

The approach works, and there are enough public specs to do it. Six usable spec families were found and run. The accompanying test harness, `ee-oracle.zip`, runs 19 `\EE` checks with known answers in about 40 seconds. All 19 gave the expected verdict from a clean unzip.

## Two tests, not one

If `SpecH` is `Spec` plus a history variable `h`:

1. **Erasure:** `Spec => \EE h : SpecH`. This is the test in the original idea. The reverse, `(\EE h : SpecH) => Spec`, only needs ordinary TLC, so it doesn't exercise the `\EE` feature.
2. **Abstraction:** `Impl => \EE internal : Abs!Spec`. TLC can already check `ImplH => Abs!Spec` using the auxiliary variables as the mapping. If that passes and the auxiliary variables are legitimate, the `\EE` version must hold **without** them.

The second is the stronger test, and it means TLC does give a partial oracle.

## Specs to use

| Spec | Check | Largest hidden set |
|---|---|---|
| [Lock / LockHS](https://github.com/tlaplus/Examples/tree/master/specifications/locks_auxiliary_vars) | `Lock => \EE h_turn, s : LockHS` | 3 |
| [Disk Paxos](https://github.com/tlaplus/Examples/tree/master/specifications/diskpaxos) | `DiskSynod => \EE chosen, allInput : HDiskSynod` | 1 |
| [Disk Paxos](https://github.com/tlaplus/Examples/tree/master/specifications/diskpaxos) | `DiskSynod => \EE chosen, allInput : Synod` (needs the fix below) | 1 |
| [Write-through cache](https://github.com/tlaplus/Examples/tree/master/specifications/SpecifyingSystems/CachingMemory) | `WriteThroughCache => \EE mem, ctl, buf : InternalMemory` | 10 |
| [Lamport's NQSpec](https://github.com/tlaplus/tlaplus/tree/master/tlatools/org.lamport.tlatools/test-model/simulation/NQSpec) | `NQSpec => \EE queue, enqInner, deqInner : QSpec` | 9 |
| [Lorin Hochstein's queue](https://github.com/lorin/tla-prophecy) | `POFifo => \EE queue, enqInner, deqInner : Fifo` | 24 |
| [TwoPhase](https://github.com/tlaplus/Examples/tree/master/specifications/TwoPhase) | `TwoPhase => \EE v : Alternate` | 1 |

"Largest hidden set" is the most hidden states that were possible at once in the small models used. Where it's 1, a checker that wrongly tracks a single witness still passes. **The two queues are the best tests**, because their published mappings need prophecy variables.

Start with Lamport and Merz's toy examples from [Auxiliary Variables in TLA+](https://arxiv.org/abs/1703.05121), which cover history, prophecy and stuttering separately. Their originals come as a single zip on [Lamport's site](http://lamport.azurewebsites.net/tla/auxiliary/auxiliary.html). That zip could not be downloaded when the harness was built, so the harness has small rewrites instead of the authors' files.

## Cases that should fail

A checker that always says "true" passes everything above. The harness includes four mutants, plus one published pair that fails:

- `EWD840 => \EE history : AnimSpec` ([source](https://github.com/tlaplus/Examples/tree/master/specifications/ewd840))

The comments call the two equivalent apart from the history variable and a narrower `AnimInit`. That narrower `AnimInit` makes this direction false.

## Problems in the published specs

- **`Synod.tla`:** `IFail` says `allInput = ...` where it needs `allInput' = ...`. TLC rejects the refinement as published and passes it with the prime added. The harness patches this.
- **`POFifopq.tla`:** misaligned conjuncts let a `\A` swallow the `UNCHANGED`, so it breaks with one dequeuer. It passes with two, or once realigned.
- **`QueueRepProphecy.tla`:** the refinement is commented out, so skip it.
- **`LockHS => Peterson`:** every Peterson variable is mapped, so hiding them all leaves nothing visible and the check is vacuous.

## How the harness checks

TLC dumps both state graphs, and a 97-line Python script (`eecheck.py`) checks trace inclusion over the visible variables. It can also be pointed at random small specs to fuzz an implementation.

The script uses a subset construction: it tracks the set of hidden states consistent with the visible history. If the implementation under test does the same, the two share an algorithm, so TLC's mapping checks are the more independent evidence.

## Limits

- Safety only, on finite graphs and small models.
- Fairness under `\EE` is untested. No good public example turned up for it.
