---- MODULE MM2bad ----
EXTENDS Integers
CONSTANT Vals
VARIABLES x, turn, min, max
Inf == 99
Init == x = "None" /\ turn = "in" /\ min = Inf /\ max = -Inf
In  == turn = "in" /\ turn' = "out" /\ x' \in {<<v>> : v \in Vals} /\ UNCHANGED <<min,max>>
Out == /\ turn = "out" /\ turn' = "in"
       /\ min' = IF x[1] <= min + 1 THEN x[1] ELSE min
       /\ max' = IF x[1] > max THEN x[1] ELSE max
       /\ x' = IF x[1] = max' THEN IF x[1] = min' THEN "Both" ELSE "Hi"
                              ELSE IF x[1] = min' THEN "Lo" ELSE "None"
Next == In \/ Out
Spec == Init /\ [][Next]_<<x,turn,min,max>>
====
