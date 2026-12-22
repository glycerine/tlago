---- MODULE History ----
EXTENDS Sequences
VARIABLE xhist

Last(s) == s[Len(s)]
Init == xhist = <<0>>
Next == IF Last(xhist) = 0
        THEN \E n \in {1, 2} : xhist' = Append(xhist, n)
        ELSE xhist' = <<Last(xhist), IF Last(xhist) = 1 THEN 2 ELSE 1>>
Spec == Init /\ [][Next]_xhist

Abstract(foo) == INSTANCE Abstract WITH x <- Last(xhist)
Refines == \EE foo : Abstract(foo)!Spec
====
