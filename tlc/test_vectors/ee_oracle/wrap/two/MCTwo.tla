---- MODULE MCTwo ----
EXTENDS TwoPhase
XI(a) == a = 0
XA(i,a,b) == b = (a + 1 + i) % 3
Ref == A!Spec
====
