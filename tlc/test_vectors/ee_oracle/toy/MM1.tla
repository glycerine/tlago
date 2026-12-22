---- MODULE MM1 ----
EXTENDS Integers
CONSTANT Vals
VARIABLES x, turn, y
Mx(S) == CHOOSE t \in S : \A u \in S : t >= u
Mn(S) == CHOOSE t \in S : \A u \in S : t <= u
Init == x = "None" /\ turn = "in" /\ y = {}
In  == turn = "in" /\ turn' = "out" /\ x' \in {<<v>> : v \in Vals} /\ y' = y
Out == /\ turn = "out" /\ turn' = "in" /\ y' = y \cup {x[1]}
       /\ x' = IF x[1] = Mx(y') THEN IF x[1] = Mn(y') THEN "Both" ELSE "Hi"
                                ELSE IF x[1] = Mn(y') THEN "Lo" ELSE "None"
Next == In \/ Out
Spec == Init /\ [][Next]_<<x,turn,y>>
====
