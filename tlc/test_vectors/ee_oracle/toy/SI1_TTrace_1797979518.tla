---- MODULE SI1_TTrace_1797979518 ----
EXTENDS Sequences, TLCExt, Toolbox, Naturals, TLC, SI1

_expression ==
    LET SI1_TEExpression == INSTANCE SI1_TEExpression
    IN SI1_TEExpression!expression
----

_trace ==
    LET SI1_TETrace == INSTANCE SI1_TETrace
    IN SI1_TETrace!trace
----

_inv ==
    ~(
        TLCGet("level") = Len(_TETrace)
        /\
        x = (<<1>>)
    )
----

_init ==
    /\ x = _TETrace[1].x
----

_next ==
    /\ \E i,j \in DOMAIN _TETrace:
        /\ \/ /\ j = i + 1
              /\ i = TLCGet("level")
        /\ x  = _TETrace[i].x
        /\ x' = _TETrace[j].x

\* Uncomment the ASSUME below to write the states of the error trace
\* to the given file in Json format. Note that you can pass any tuple
\* to `JsonSerialize`. For example, a sub-sequence of _TETrace.
    \* ASSUME
    \*     LET J == INSTANCE Json
    \*         IN J!JsonSerialize("SI1_TTrace_1797979518.json", _TETrace)

=============================================================================

 Note that you can extract this module `SI1_TEExpression`
  to a dedicated file to reuse `expression` (the module in the 
  dedicated `SI1_TEExpression.tla` file takes precedence 
  over the module `SI1_TEExpression` below).

---- MODULE SI1_TEExpression ----
EXTENDS Sequences, TLCExt, Toolbox, Naturals, TLC, SI1

expression == 
    [
        \* To hide variables of the `SI1` spec from the error trace,
        \* remove the variables below.  The trace will be written in the order
        \* of the fields of this record.
        x |-> x
        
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
\*---- MODULE SI1_TETrace ----
\*EXTENDS IOUtils, TLC, SI1
\*
\*trace == IODeserialize("SI1_TTrace_1797979518.bin", TRUE)
\*
\*=============================================================================
\*

---- MODULE SI1_TETrace ----
EXTENDS TLC, SI1

trace == 
    <<
    ([x |-> "no"]),
    ([x |-> <<1>>])
    >>
----


=============================================================================

---- CONFIG SI1_TTrace_1797979518 ----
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
\* Generated on Tue Dec 22 22:45:19 UTC 2026