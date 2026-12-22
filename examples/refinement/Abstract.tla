---- MODULE Abstract ----
VARIABLES x, foo

Init == x = 0 /\ foo \in {1, 2}
Next == /\ x' = foo
        /\ foo' = IF foo = 1 THEN 2 ELSE 1
Spec == Init /\ [][Next]_<<x, foo>>
====
