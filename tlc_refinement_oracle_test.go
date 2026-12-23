//go:build ee_oracle

package tlago

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/glycerine/tlago/tlc"
)

const oracleActionViolation = "Action property Refines is violated"
const eeOracleDir = "tlc/test_vectors/ee_oracle"

// These models run outside the short suite. Use go test -timeout=0 so
// the package timer does not interrupt an individual model check.
const eeOracleTimeout = 24 * time.Hour

type oraclePair struct {
	impl, abs, hidden string
	property          string // Each ! qualifies an operator of the abstract instance.
}

// Build the property in a fresh module. All variables left out of hidden
// retain the original name-based mapping. Fresh names matter for the cache,
// where the concrete and abstract ctl and buf must be independent.
func (p oraclePair) module(extra string) string {
	var params, subs []string
	for _, name := range strings.Fields(p.hidden) {
		params = append(params, "private_"+name)
		subs = append(subs, name+" <- private_"+name)
	}
	args := strings.Join(params, ", ")
	return fmt.Sprintf(`---- MODULE Compare ----
EXTENDS %s
%s
AbstractStep(%s) == INSTANCE %s WITH %s
Refines == \EE %s : %s
====
`, p.impl, extra, args, p.abs, strings.Join(subs, ", "), args,
		strings.ReplaceAll(p.property, "!", "AbstractStep("+args+")!"))
}

func oracleRead(t *testing.T, path string) string {
	t.Helper()
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

func oracleSources(t *testing.T, dir string, paths ...string) {
	t.Helper()
	for _, path := range paths {
		files, err := filepath.Glob(filepath.Join(path, "*.tla"))
		if err != nil || len(files) == 0 {
			t.Fatalf("no modules in %s (%v)", path, err)
		}
		for _, file := range files {
			if !strings.Contains(file, "_TTrace_") {
				writeRefinementFile(t, dir, filepath.Base(file), oracleRead(t, file))
			}
		}
	}
}

// Apply run.sh's two fixes and two mutations only to private test copies.
func oracleEdit(t *testing.T, dir, module, old, replacement string) {
	t.Helper()
	name := module + ".tla"
	body := oracleRead(t, filepath.Join(dir, name))
	if strings.Count(body, old) != 1 {
		t.Fatalf("expected one occurrence of %q in %s", old, name)
	}
	writeRefinementFile(t, dir, name, strings.Replace(body, old, replacement, 1))
}

func checkOracle(t *testing.T, dir, module, cfg, violation string) {
	t.Helper()
	writeRefinementFile(t, dir, "Compare.tla", module)
	writeRefinementFile(t, dir, "Compare.cfg", cfg+"\nPROPERTY Refines\n")
	status, expected := 0, "No error has been found"
	if violation != "" {
		status, expected = tlc.ExitStatusViolationLiveness, violation
	}
	out := refinementCLIWithTimeout(t, eeOracleTimeout, dir, status, "-deadlock", "-noTE", "-workers", "1", "-refinement", "Compare.tla")
	if !strings.Contains(out, "Checking refinement Refines") || !strings.Contains(out, expected) ||
		(violation == oracleActionViolation && !strings.Contains(out, "State 2:")) {
		t.Fatalf("%s\n%s", module, out)
	}
}

// The 19 verdicts in run.sh, checked directly by tlago, without a network,
// Java process or graph dump. A CLI error is never a negative verdict.
func TestEEOracle(t *testing.T) {
	const examples = "test_vectors/Examples/specifications/"
	for _, tc := range []struct {
		group, config string
		pair          oraclePair
		violation     string
	}{
		{"toy", "MM2", oraclePair{"MM2", "MM1", "y", "!Spec"}, ""},
		{"toy", "MM1", oraclePair{"MM1", "MM2", "min max", "!Spec"}, ""},
		{"toy", "MM2", oraclePair{"MM2", "MM2H", "h", "!SpecH"}, ""},
		{"toy", "MM2bad", oraclePair{"MM2bad", "MM1", "y", "!Spec"}, oracleActionViolation},
		{"toy", "SI1", oraclePair{"SI1", "SI2", "z", "!Spec"}, ""},
		{"toy", "SI1", oraclePair{"SI1", "SI2bad", "z", "!Spec"}, oracleActionViolation},
		{"toy", "H1", oraclePair{"H1", "H2", "m", "!Spec"}, ""},
		{"locks", "Lock", oraclePair{"Lock", "LockHS", "h_turn s", "!SpecHS"}, ""},
		{"two", "MCTwo", oraclePair{"MCTwo", "MCAlt", "v", "!Spec"}, ""},
		{"wtc", "WTC", oraclePair{"MCWriteThroughCache", "InternalMemory", "mem ctl buf", "!ISpec"}, ""},
		{"wtc", "WTCn", oraclePair{"MCWriteThroughCache", "InternalMemory", "mem ctl buf", "!ISpec"}, oracleActionViolation},
		{"fifo", "POFifo", oraclePair{"POFifo", "MCFifo", "queue enqInner deqInner", `!Spec /\ []!Bnd`}, ""},
		{"fifo", "POFifoBad", oraclePair{"POFifo", "MCFifo", "queue enqInner deqInner", `!Spec /\ []!Bnd`}, oracleActionViolation},
		{"nq", "NQSpec", oraclePair{"NQSpec", "Q", "queue enqInner deqInner", `!Spec /\ []!Bnd`}, ""},
		{"nq", "NQSpec", oraclePair{"NQSpec", "NQI", "p Q s enqInner deqInner", "!SpecI"}, ""},
		{"synod", "DS", oraclePair{"DS", "AS", "chosen allInput", "!Spec"}, ""},
		{"synod", "DS", oraclePair{"DS", "HS", "chosen allInput", "!HSpec"}, ""},
		{"ewd", "EB", oraclePair{"EWD840", "EA", "history", "!AS"}, "Property Refines is violated by the initial state"},
		{"ewd", "EA", oraclePair{"EA", "EWD840", "", ""}, ""},
	} {
		t.Run(tc.config+"_to_"+tc.pair.abs, func(t *testing.T) {
			dir := t.TempDir()
			wrap := filepath.Join(eeOracleDir, "wrap", tc.group)
			if tc.group == "toy" {
				wrap = filepath.Join(eeOracleDir, "toy")
			}
			if tc.group != "locks" && tc.group != "wtc" {
				oracleSources(t, dir, wrap)
			}
			if tc.group == "locks" || tc.group == "two" {
				for _, name := range []string{"TLAPS.tla", "NaturalsInduction.tla"} {
					writeRefinementFile(t, dir, name, oracleRead(t, "stdlib/tlaps/"+name))
				}
			}
			cfg := oracleRead(t, filepath.Join(wrap, tc.config+".cfg"))
			var extra string
			switch tc.group {
			case "locks":
				oracleSources(t, dir, examples+"locks_auxiliary_vars")
			case "two":
				oracleSources(t, dir, examples+"TwoPhase")
			case "wtc":
				oracleSources(t, dir, examples+"SpecifyingSystems/CachingMemory")
				if tc.violation != "" {
					oracleEdit(t, dir, "WriteThroughCacheInstanced", "cache[q][r.adr]#NoVal", "FALSE")
				}
			case "fifo":
				oracleSources(t, dir, eeOracleDir+"/fifo")
				extra = "CONSTANT NoData"
				cfg += "\nCONSTANT NoData=NoData"
				if tc.violation != "" {
					oracleEdit(t, dir, "POFifo", `\A el2 \in elts: ~(IsBefore(el2,el))`, "TRUE")
				}
			case "nq":
				oracleSources(t, dir, "tlc/test_vectors/models/SimulationNQSpec")
				if tc.pair.abs == "NQI" {
					extra = "CONSTANT OracleTop"
					cfg += "\nCONSTANTS OracleTop=top top <- [NQSpecImpliesQSpec] OracleTop"
				}
			case "synod":
				oracleSources(t, dir, examples+"diskpaxos")
				oracleEdit(t, dir, "Synod", `allInput = allInput \cup {ip}`, `allInput' = allInput \cup {ip}`)
				oracleEdit(t, dir, "MC_HDiskSynod", "Cardinality(s) * 2 > N", "Cardinality(s) * 2 > Cardinality(Disk)")
			case "ewd":
				oracleSources(t, dir, examples+"ewd840")
				// The reverse projection has no hidden variables. EB.cfg
				// selects Init and Next, omitting EWD840's fairness.
				if tc.config == "EA" {
					writeRefinementFile(t, dir, "Compare.tla", `---- MODULE Compare ----
EXTENDS EA
Projection == Init /\ [][Next]_vars
====
`)
					writeRefinementFile(t, dir, "Compare.cfg", cfg+"\nPROPERTY Projection\n")
					out := refinementCLIWithTimeout(t, eeOracleTimeout, dir, 0, "-deadlock", "-noTE", "-workers", "1", "Compare.tla")
					if !strings.Contains(out, "No error has been found") {
						t.Fatal(out)
					}
					return
				}
			}
			checkOracle(t, dir, tc.pair.module(extra), cfg, tc.violation)
		})
	}
}

// Original Lamport and Merz modules, with finite Toolbox domains and
// safety conjuncts. No edits to the TLA+ sources are required.
func TestEEOracleLamport(t *testing.T) {
	const minMax = `SPECIFICATION Spec
CONSTANTS Lo=Lo Hi=Hi Both=Both None=None
          Infinity=Infinity MinusInfinity=MinusInfinity
          Int <- FiniteInts`
	const sendInt = `SPECIFICATION Spec
CONSTANTS NotInt=NotInt Int <- FiniteInts`
	const sendSet = `SPECIFICATION SpecU
CONSTANTS Data={d1,d2} NonData=NonData`
	const sendSeq = `SPECIFICATION SpecU
CONSTANTS Data={d1,d2,d3} NonData=NonData
CONSTRAINT Short`
	const snapshots = `
CONSTANTS Readers={r1,r2} Writers={w1,w2} RegVals={v1,v2} InitRegVal=v1
          NotRegVal=NotRegVal NotMemVal=NotMemVal Nat <- FiniteNat
CONSTRAINT Short`
	const afek = `FiniteNat == 0..2
Short == \A i \in Writers : wrNum[i] < 2`
	const linear = `FiniteNat == 0..2
Short == \A i \in Readers : Len(rstate[i]) < 3`
	for _, tc := range []struct {
		pair       oraclePair
		cfg, extra string
	}{
		{oraclePair{"MinMax2", "MinMax1", "y", "!Spec"}, minMax, "FiniteInts == -2..2"},
		{oraclePair{"MinMax1", "MinMax2", "min max", "!Spec"}, minMax, "FiniteInts == -2..2"},
		{oraclePair{"MinMax2", "MinMax2H", "h", "!SpecH"}, minMax, "FiniteInts == -2..2"},
		{oraclePair{"SendInt1", "SendInt2", "z", "!Spec"}, sendInt, "FiniteInts == -3..3"},
		{oraclePair{"SendInt1", "SendInt1P", "p", "!SpecP"}, sendInt, "FiniteInts == -3..3"},
		{oraclePair{"SendSetUndo", "SendSetUndoP", "p", "!SpecUP"}, sendSet, ""},
		{oraclePair{"SendSetUndo", "SendSet", "y", "!Spec"}, sendSet, ""},
		{oraclePair{"SendSeqUndo", "SendSeqUndoP", "p", "!SpecUP"}, sendSeq, "Short == Len(y) < 3"},
		{oraclePair{"SendSeqUndo", "SendSeq", "y", `!Spec /\ [](Len(private_y) < 3)`}, sendSeq, "Short == Len(y) < 3"},
		{oraclePair{"Hour", "HourMin", "m", "!Spec"}, "SPECIFICATION Spec\nCONSTANT Nat <- FiniteNat", "FiniteNat == 0..60"},
		{oraclePair{"Hour", "Hour", "s", "!SpecS"}, "SPECIFICATION Spec\nCONSTANT Nat <- FiniteNat", "FiniteNat == 0..60"},
		{oraclePair{"AfekSimplified", "AfekSimplifiedH", "h", "!SpecH"}, "SPECIFICATION Spec" + snapshots, afek},
		{oraclePair{"AfekSimplified", "NewLinearSnapshot", "mem rstate wstate", "!SafeSpec"}, "SPECIFICATION Spec" + snapshots, afek},
		{oraclePair{"NewLinearSnapshot", "NewLinearSnapshotPS", "p s", "!SafeSpecPS"}, "SPECIFICATION SafeSpec" + snapshots, linear},
		{oraclePair{"NewLinearSnapshot", "LinearSnapshot", "mem istate", "!SafeSpec"}, "SPECIFICATION SafeSpec" + snapshots, linear},
	} {
		t.Run(tc.pair.impl+"_to_"+tc.pair.abs, func(t *testing.T) {
			dir := t.TempDir()
			oracleSources(t, dir, eeOracleDir+"/lamport_auxiliary")
			// The Toolbox assigns model values separately to the unbounded
			// CHOOSE operators in the instantiated target module.
			var overrides []string
			switch tc.pair.abs {
			case "MinMax2":
				overrides = []string{"Infinity", "MinusInfinity"}
			case "SendInt2":
				overrides = []string{"NotInt"}
			case "LinearSnapshot", "NewLinearSnapshot":
				overrides = []string{"NotMemVal", "NotRegVal"}
			}
			cfg, extra := tc.cfg, tc.extra
			for _, name := range overrides {
				extra += "\nCONSTANT Oracle" + name
				cfg += fmt.Sprintf("\nCONSTANTS Oracle%s=%s %s <- [%s] Oracle%s", name, name, name, tc.pair.abs, name)
			}
			module := tc.pair.module(extra)
			if tc.pair.impl == "Hour" {
				// Hour declares s even though the base Spec uses only h.
				module = strings.Replace(module, "EXTENDS Hour", `EXTENDS Integers
VARIABLE h
Clock == INSTANCE Hour WITH s <- h
Spec == Clock!Spec`, 1)
			}
			checkOracle(t, dir, module, cfg, "")
		})
	}
}

// FAIRNESS.md §6.2. Use the published modules and the same private
// INSTANCE parameters as the safety oracles. The weakened specifications
// change only their implementation fairness assumptions.
func TestEEOracleFairCache(t *testing.T) {
	const src = "test_vectors/Examples/specifications/SpecifyingSystems/Liveness"
	for _, tc := range []struct {
		name          string
		two, weakened bool
	}{
		{"one", false, false}, {"one_without_progress", false, true},
		{"two", true, false}, {"two_weak", true, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if tc.two {
				t.Skip("test is too slow")
			}
			dir := t.TempDir()
			oracleSources(t, dir, src)
			_, constants, ok := strings.Cut(oracleRead(t, src+"/MCLiveWriteThroughCache.cfg"), "\nCONSTANTS\n")
			if !ok {
				t.Fatal("missing published constants")
			}
			spec, extra, violation := "LSpec", "", ""
			if !tc.two {
				constants = strings.Replace(constants, "{p1, p2}", "{p1}", 1)
			}
			if tc.weakened {
				spec, violation = "Weakened", "Refinement liveness violation"
				condition := ""
				if tc.two {
					condition = ` /\ WF_vars(RdMiss(p) \/ DoWr(p))`
				}
				extra = `Weakened == Spec /\ (\A p \in Proc : WF_vars(Rsp(p) \/ DoRd(p))` + condition + `)
                 /\ WF_vars((QCond /\ MemQWr) \/ MemQRd)`
			}
			pair := oraclePair{"MCLiveWriteThroughCache", "LiveInternalMemory", "mem ctl buf", "!LISpec"}
			checkOracle(t, dir, pair.module(extra), "SPECIFICATION "+spec+"\nCONSTANTS\n"+constants, violation)
		})
	}
}

func TestEEOracleFairSnapshot(t *testing.T) {
	const extra = `FiniteNat == 0..2
Short == \A i \in Readers : Len(rstate[i]) < 3
CONSTANTS OracleNotMemVal, OracleNotRegVal
Weakened == SafeSpec /\ \A i \in Writers : WF_vars(DoWr(i)) /\ WF_vars(EndWr(i))`
	const cfg = `
CONSTANTS Readers={r1} Writers={w1} RegVals={v1,v2} InitRegVal=v1
          NotRegVal=NotRegVal NotMemVal=NotMemVal Nat <- FiniteNat
CONSTANTS OracleNotMemVal=NotMemVal NotMemVal <- [LinearSnapshot] OracleNotMemVal
CONSTANTS OracleNotRegVal=NotRegVal NotRegVal <- [LinearSnapshot] OracleNotRegVal
CONSTRAINT Short
PROPERTY Refines
`
	for _, spec := range []string{"Spec", "Weakened"} {
		t.Run(spec, func(t *testing.T) {
			dir := t.TempDir()
			oracleSources(t, dir, eeOracleDir+"/lamport_auxiliary")
			pair := oraclePair{"NewLinearSnapshot", "LinearSnapshot", "mem istate", "!Spec"}
			writeRefinementFile(t, dir, "Compare.tla", pair.module(extra))
			writeRefinementFile(t, dir, "Compare.cfg", "SPECIFICATION "+spec+cfg)
			want := 0
			if spec == "Weakened" {
				want = tlc.ExitStatusViolationLiveness
			}
			out := refinementCLI(t, dir, want, "-deadlock", "-noTE", "-refinement", "Compare.tla")
			if !strings.Contains(out, "Checking refinement Refines") || (want != 0 &&
				(!strings.Contains(out, "BeginRd(r1)") || !strings.Contains(out, "Stuttering") ||
					strings.Contains(out, "BeginWr("))) {
				t.Fatal(out)
			}
		})
	}
}
