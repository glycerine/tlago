---- MODULE H1 ----
EXTENDS Naturals
VARIABLE h
Spec == h = 0 /\ [][h' = (h+1)%4]_h
====
