---- MODULE SI2 ----
CONSTANT Vals
VARIABLES x, z
W == {<<v>> : v \in Vals}
Init == x = <<>> /\ z \in W
Next == IF x = <<>> THEN x' = z /\ z' = <<>> ELSE x' = <<>> /\ z' \in W
Spec == Init /\ [][Next]_<<x,z>>
====
