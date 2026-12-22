---- MODULE SI1 ----
CONSTANT Vals
VARIABLE x
Init == x = <<>>
Next == IF x = <<>> THEN x' \in {<<v>> : v \in Vals} ELSE x' = <<>>
Spec == Init /\ [][Next]_x
====
