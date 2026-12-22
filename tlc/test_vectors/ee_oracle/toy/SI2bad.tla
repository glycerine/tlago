---- MODULE SI2bad ----
CONSTANT Vals
VARIABLES x, z
W == {<<v>> : v \in Vals}
Init == x = <<>> /\ z \in W
Next == IF x = <<>> THEN x' = z /\ z' = <<>> ELSE x' = <<>> /\ z' = <<1>>
Spec == Init /\ [][Next]_<<x,z>>
====
