---- MODULE DS ----
EXTENDS DiskSynod, TLC
CONSTANT BallotCountPerProcess
BallotImpl(p) == LET start == p * BallotCountPerProcess IN start .. (start + BallotCountPerProcess - 1)
IsMajorityImpl(s) == Cardinality(s) * 2 > 1
====
