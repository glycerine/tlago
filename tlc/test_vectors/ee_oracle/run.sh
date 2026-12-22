#!/bin/bash
# Fetches upstream specs at pinned commits, dumps state graphs with TLC, checks each \EE pair.
# Needs: java, python3, git, curl.   Env: SRC=dir with existing clones (optional)
set -e; cd "$(dirname "$0")"; H=$PWD; SRC=${SRC:-$H/src}; mkdir -p "$SRC" work
get(){ d=$SRC/${1/\//_}; [ -d $d ] || { git init -q $d; git -C $d fetch -q --depth 1 https://github.com/$1 $2; git -C $d checkout -q FETCH_HEAD; }; }
get tlaplus/Examples 59fd4c8af32d7e4d6787a5547a8955a0e0aa893e; get tlaplus/tlaplus 7c00e6c4f31e587b17fdd8a9a619ddd150d2bd6e; get lorin/tla-prophecy 764fd974441d78594b86aaa32a6870eb58e0ca2c; get tlaplus/tlapm 342a744003437958b7c80e11933a8eb55b8f83e3
[ -f $SRC/tla2tools.jar ] || curl -sSLo $SRC/tla2tools.jar https://github.com/tlaplus/tlaplus/releases/download/v1.8.0/tla2tools.jar
E=$SRC/tlaplus_Examples/specifications; L=$SRC/tlaplus_tlapm/library
W(){ mkdir -p work/$1; cp "${@:2}" work/$1/; [ -d wrap/$1 ] && cp wrap/$1/* work/$1/; true; }
W toy toy/*; W locks $E/locks_auxiliary_vars/* $L/{TLAPS,NaturalsInduction}.tla
W two $E/TwoPhase/*.tla $L/TLAPS.tla; W wtc $E/SpecifyingSystems/CachingMemory/*
W fifo $SRC/lorin_tla-prophecy/{POFifo,POFifop,POFifopq,Fifo}.tla
W nq $SRC/tlaplus_tlaplus/tlatools/org.lamport.tlatools/test-model/simulation/NQSpec/*.tla
W synod $E/diskpaxos/*; W ewd $E/ewd840/*.tla $L/TLAPS.tla
# Synod.tla upstream lacks a prime in IFail; MC majority test compares with N instead of |Disk|
sed -i.o "s/allInput = allInput \\\\cup {ip}/allInput' = allInput \\\\cup {ip}/" work/synod/Synod.tla
sed -i.o 's/Cardinality(s) \* 2 > N/Cardinality(s) * 2 > Cardinality(Disk)/' work/synod/MC_HDiskSynod.tla
# mutants (expected FAILS)
sed 's/MODULE POFifo /MODULE POFifoBad /; s/\/\\ \\A el2 \\in elts: ~(IsBefore(el2,el))/\/\\ TRUE/' work/fifo/POFifo.tla > work/fifo/POFifoBad.tla
cp -r work/wtc work/wtcbad; sed -i.o 's/cache\[q\]\[r.adr\] *# *NoVal/FALSE/' work/wtcbad/WriteThroughCacheInstanced.tla
dump(){ (cd work/$1; java -cp $SRC/tla2tools.jar:. tlc2.TLC -deadlock -workers 1 -metadir md_$3 -config $3.cfg -dump dot $3.dot $2 > $3.log 2>&1 || { echo "TLC failed: $1/$3"; tail -5 $3.log; }); }
bad=0
ck(){ r=$(python3 eecheck.py work/$2/$3.dot work/$2/$4.dot $5 2>&1 | head -1); [ "${r%% *}" = $1 ] && s=ok || { s=MISMATCH; bad=1; }; printf '%-8s want=%s %s => %s [%s]  %s\n' $s $1 $3 $4 $5 "$r"; }
for m in MM1 MM2 MM2H MM2bad SI1 SI2 SI2bad H1 H2; do dump toy $m $m; done
ck HOLDS toy MM2 MM1 x,turn; ck HOLDS toy MM1 MM2 x,turn; ck HOLDS toy MM2 MM2H x,turn,min,max; ck FAILS toy MM2bad MM1 x,turn
ck HOLDS toy SI1 SI2 x; ck FAILS toy SI1 SI2bad x; ck HOLDS toy H1 H2 h
dump locks Lock Lock; dump locks LockHS LockHS; ck HOLDS locks Lock LockHS pc,lock
dump two MCTwo MCTwo; dump two MCAlt MCAlt; ck HOLDS two MCTwo MCAlt x
dump wtc MCWriteThroughCache WTC; dump wtc MCInternalMemory IM; ck HOLDS wtc WTC IM memInt
dump wtcbad MCWriteThroughCache WTCn; dump wtcbad MCInternalMemory IM; ck FAILS wtcbad WTCn IM memInt
for m in POFifo POFifoBad MCFifo; do dump fifo $m $m; done; ck HOLDS fifo POFifo MCFifo enq,deq; ck FAILS fifo POFifoBad MCFifo enq,deq
for m in Q NQSpec NQI; do dump nq $m $m; done; ck HOLDS nq NQSpec Q enq,deq; ck HOLDS nq NQSpec NQI enq,deq,after,adding
dump synod DS DS; dump synod AS AS; dump synod HS HSn; ck HOLDS synod DS AS input,output; ck HOLDS synod DS HSn input,output,disk,dblock,phase,disksWritten,blocksRead
dump ewd EWD840 EB; dump ewd EA EA; ck FAILS ewd EB EA active,color,tpos,tcolor; ck HOLDS ewd EA EB active,color,tpos,tcolor
exit $bad
