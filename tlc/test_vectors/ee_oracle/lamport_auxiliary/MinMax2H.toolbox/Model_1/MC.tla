---- MODULE MC ----
EXTENDS MinMax2H, TLC

\* CONSTANT definition @modelParameterDefinitions:2
CONSTANT def_ov_147712752950269000
----
\* CONSTANT definition @modelParameterDefinitions:3
CONSTANT def_ov_147712752951270000
----
\* CONSTANT definition @modelParameterDefinitions:4
CONSTANT def_ov_147712752952271000
----
\* CONSTANT definition @modelParameterDefinitions:5
CONSTANT def_ov_147712752953272000
----
\* CONSTANT definition @modelParameterDefinitions:6
def_ov_147712752954273000 ==
-2..2
----
\* SPECIFICATION definition @modelBehaviorSpec:0
spec_147712752955274000 ==
SpecH
----
\* PROPERTY definition @modelCorrectnessProperties:0
prop_147712752956275000 ==
M!Spec
----
=============================================================================
\* Modification History
\* Created Sat Oct 22 02:12:09 PDT 2016 by lamport
