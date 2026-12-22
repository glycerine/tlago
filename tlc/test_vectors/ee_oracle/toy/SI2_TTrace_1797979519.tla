---- MODULE SI2_TTrace_1797979519 ----
EXTENDS Sequences, TLCExt, Toolbox, Naturals, TLC, SI2

_expression ==
    LET SI2_TEExpression == INSTANCE SI2_TEExpression
    IN SI2_TEExpression!expression
----

_trace ==
    LET SI2_TETrace == INSTANCE SI2_TETrace
    IN SI2_TETrace!trace
----

_inv ==
    ~(
        TLCGet("level") = Len(_TETrace)
        /\
        x = (<<1>>)
        /\
        z = ("no")
    )
----

_init ==
    /\ x = _TETrace[1].x
    /\ z = _TETrace[1].z
----

_next ==
    /\ \E i,j \in DOMAIN _TETrace:
        /\ \/ /\ j = i + 1
              /\ i = TLCGet("level")
        /\ x  = _TETrace[i].x
        /\ x' = _TETrace[j].x
        /\ z  = _TETrace[i].z
        /\ z' = _TETrace[j].z

\* Uncomment the ASSUME below to write the states of the error trace
\* to the given file in Json format. Note that you can pass any tuple
\* to `JsonSerialize`. For example, a sub-sequence of _TETrace.
    \* ASSUME
    \*     LET J == INSTANCE Json
    \*         IN J!JsonSerialize("SI2_TTrace_1797979519.json", _TETrace)

=============================================================================

 Note that you can extract this module `SI2_TEExpression`
  to a dedicated file to reuse `expression` (the module in the 
  dedicated `SI2_TEExpression.tla` file takes precedence 
  over the module `SI2_TEExpression` below).

---- MODULE SI2_TEExpression ----
EXTENDS Sequences, TLCExt, Toolbox, Naturals, TLC, SI2

expression == 
    [
        \* To hide variables of the `SI2` spec from the error trace,
        \* remove the variables below.  The trace will be written in the order
        \* of the fields of this record.
        x |-> x
        ,z |-> z
        
        \* Put additional constant-, state-, and action-level expressions here:
        \* ,_stateNumber |-> _TEPosition
        \* ,_xUnchanged |-> x = x'
        
        \* Format the `x` variable as Json value.
        \* ,_xJson |->
        \*     LET J == INSTANCE Json
        \*     IN J!ToJson(x)
        
        \* Lastly, you may build expressions over arbitrary sets of states by
        \* leveraging the _TETrace operator.  For example, this is how to
        \* count the number of times a spec variable changed up to the current
        \* state in the trace.
        \* ,_xModCount |->
        \*     LET F[s \in DOMAIN _TETrace] ==
        \*         IF s = 1 THEN 0
        \*         ELSE IF _TETrace[s].x # _TETrace[s-1].x
        \*             THEN 1 + F[s-1] ELSE F[s-1]
        \*     IN F[_TEPosition - 1]
    ]

=============================================================================



Parsing and semantic processing can take forever if the trace below is long.
 In this case, it is advised to uncomment the module below to deserialize the
 trace from a generated binary file.

\*
\*---- MODULE SI2_TETrace ----
\*EXTENDS IOUtils, TLC, SI2
\*
\*trace == IODeserialize("SI2_TTrace_1797979519.bin", TRUE)
\*
\*=============================================================================
\*

---- MODULE SI2_TETrace ----
EXTENDS TLC, SI2

trace == 
    <<
    ([x |-> "no",z |-> <<1>>]),
    ([x |-> <<1>>,z |-> "no"])
    >>
----


=============================================================================

---- CONFIG SI2_TTrace_1797979519 ----
CONSTANTS
    Vals = { 1 , 2 , 3 }

INVARIANT
    _inv

CHECK_DEADLOCK
    \* CHECK_DEADLOCK off because of PROPERTY or INVARIANT above.
    FALSE

INIT
    _init

NEXT
    _next

CONSTANT
    _TETrace <- _trace

ALIAS
    _expression
=============================================================================
\* Generated on Tue Dec 22 22:45:20 UTC 2026