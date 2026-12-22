---- MODULE HS ----
EXTENDS MC_HDiskSynod
HSpec == HInit /\ [][HNext]_<<vars,chosen,allInput>>
Ref == IS(chosen,allInput)!ISpec
====
