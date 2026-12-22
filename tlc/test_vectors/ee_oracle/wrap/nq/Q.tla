---- MODULE Q ----
EXTENDS QSpec
MyInit == TLCSet(42,1) /\ Init
Bnd == Len(queue) <= 4
====
