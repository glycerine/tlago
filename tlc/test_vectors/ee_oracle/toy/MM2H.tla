---- MODULE MM2H ----
EXTENDS MM2
VARIABLE h
SpecH == Init /\ h = {} /\ [][(In /\ h' = h) \/ (Out /\ h' = h \cup {x[1]})]_<<x,turn,min,max,h>>
M == INSTANCE MM1 WITH y <- h
Ref == M!Spec
====
