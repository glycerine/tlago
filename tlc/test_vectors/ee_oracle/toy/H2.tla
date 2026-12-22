---- MODULE H2 ----
EXTENDS Naturals
VARIABLES h, m
Spec == h = 0 /\ m = 0 /\ [][m' = (m+1)%5 /\ h' = IF m=4 THEN (h+1)%4 ELSE h]_<<h,m>>
====
