# \EE test oracle
`./run.sh` fetches the public specs at pinned commits, has TLC (v1.8.0) dump both state graphs, and checks
`Impl => \EE hidden : Abs` with `eecheck.py`, a subset construction over the visible variables.
Each line shows expected and actual verdicts; the exit code is nonzero on a mismatch.

Limits: safety only (fairness ignored), finite graphs, exact visible-value match. A state constraint on Abs can cause false failures.
`toy/` holds small rewrites of examples described in Lamport & Merz, "Auxiliary Variables in TLA+"; they are not the authors' files.
`wrap/` holds model configs and wrappers for upstream specs. run.sh patches two lines of the disk Paxos specs (see comments).
