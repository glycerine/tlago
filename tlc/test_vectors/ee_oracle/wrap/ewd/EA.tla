------------------------------- MODULE EA -------------------------------
EXTENDS EWD840, TLC, Sequences, Integers

\* In order to show messages, we need a (auxiliary) history variable to remember
\* the occurrence of a SendMsg step including the sender and receiver of a message.
\* The spec below is equivalent to EWD840 except for the history variable, and 
\* AnimInit more constraint to reduce the number of initial states.
VARIABLES history

AnimInit == 
  /\ active \in [Node -> BOOLEAN]
  /\ color \in [Node -> Color]
  /\ tpos = N - 1 \* The token is initially always at N - 1.
  /\ tcolor = "black"
  /\ history = <<0, 0, "init">>
  
AnimInitiateProbe ==
  /\ InitiateProbe
  /\ history' = <<history[1], history[2], "InitiateProbe">>
  
AnimPassToken(i) == 
  /\ PassToken(i)
  /\ history' = <<history[1], history[2], "PassToken">>

AnimSystem == 
  /\ AnimInitiateProbe \/ \E i \in Node \ {0} : AnimPassToken(i)

AnimSendMsg(i) ==
  /\ active[i]
  /\ \E j \in Node \ {i} :
        /\ active' = [active EXCEPT ![j] = TRUE]
        /\ color' = [color EXCEPT ![i] = IF j>i THEN "black" ELSE @]
        /\ history' = <<i, j, "SendMsg">>
  /\ UNCHANGED <<tpos, tcolor>>

AnimDeactivate(i) ==
  /\ Deactivate(i)
  /\ history' = <<history[1], history[2], "Deactivate">>

AnimEnvironment == \E i \in Node : AnimSendMsg(i) \/ AnimDeactivate(i)
                  
AnimNext == AnimSystem \/ AnimEnvironment

Animvars == <<active, color, tpos, tcolor, history>>

AS == AnimInit /\ [][AnimNext]_<<active, color, tpos, tcolor, history>>
====
