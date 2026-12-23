package tlago

import (
	"fmt"
	"math/rand/v2"
	"strings"
	"testing"

	"github.com/glycerine/tlago/tlc"
)

// FAIRNESS.md §6.1. Each abstraction is instantiated separately so ENABLED
// must distinguish the mapped state from a freely chosen primed variable.
func TestRefinementFair(t *testing.T) {
	const toggle = `Tog == x # 2 /\ x' = IF x = 0 THEN 1 ELSE 0
`
	const progress = ` /\ WF_x(Tog)`
	const f1 = `Init == h = 0
Tog == x' = (IF x = 0 THEN 1 ELSE 0) /\ UNCHANGED h
Next == Tog
Spec == Safe /\ WF_vars(Tog)`
	const f2 = `Init == h = 0
Tick == UNCHANGED x /\ h' = IF h = 0 THEN 1 ELSE 0
Next == Tick
Spec == Safe /\ WF_vars(Tick)`
	const f3 = `Init == h = "wait"
Switch == h = "wait" /\ h' = "done" /\ UNCHANGED x
Tog == h = "wait" /\ x' = (IF x = 0 THEN 1 ELSE 0) /\ UNCHANGED h
Next == Tog \/ Switch
Spec == Safe /\ WF_vars(Switch)`
	const f4 = `Init == h \in {0,1}
Tog == x # 2 /\ x' = (IF x = 0 THEN 1 ELSE 0) /\ UNCHANGED h
Stop == x = 1 /\ x' = 2 /\ UNCHANGED h
Next == Tog \/ Stop
Spec == Safe /\ WF_vars(Tog) /\ SF_vars(Stop)`
	const f5 = `Init == h \in {0,1}
Act == h = 1 /\ x = 0 /\ x' = 1 /\ UNCHANGED h
Next == Act
Spec == Safe /\ WF_vars(Act)`
	const f6 = `Init == h \in {0,1}
Tog == x # 2 /\ x' = (IF x = 0 THEN 1 ELSE 0) /\ UNCHANGED h
Stop == h = 1 /\ x # 2 /\ x' = 2 /\ UNCHANGED h
Next == Tog \/ Stop
Spec == Safe /\ WF_vars(Next) /\ WF_vars(Stop)`
	const f7 = `Init == h = 0
Tick == h = 0 /\ UNCHANGED x /\ h' = 1
Tog == h = 1 /\ x' = (IF x = 0 THEN 1 ELSE 0) /\ h' = 0
Next == Tick \/ Tog
Spec == Safe /\ WF_vars(Next)`
	const both = `Tog \/ Stop`
	const live = "liveness violation"
	const safe = "safety violation"
	for _, tc := range []struct{ name, next, fair, abs, want string }{
		{"1a", "Tog", progress, f1, ""},
		{"1b", "Tog", "", f1, live},
		{"2a", "UNCHANGED x", "", f2, ""},
		{"2b", "Tog", progress, f2, safe},
		{"3", "Tog", progress, f3, live},
		{"3s", "Tog", progress, strings.Replace(f3, ` /\ WF_vars(Switch)`, "", 1), ""},
		{"4a", "Tog", progress, strings.Replace(f4, "SF_", "WF_", 1), ""},
		{"4b", "Tog", progress, f4, live},
		{"4b unique", "Tog", progress, strings.Replace(f4, "{0,1}", "{0}", 1), live},
		{"5a", "UNCHANGED x", "", f5, ""},
		{"5b", "UNCHANGED x", "", strings.Replace(f5, "{0,1}", "{1}", 1), live},
		{"6a", both, ` /\ WF_x(Next)`, f6, ""},
		{"6b", both, "", f6, live},
		{"7a", both, progress + ` /\ SF_x(Stop)`, f4, ""},
		{"7b", both, progress + ` /\ WF_x(Stop)`, f4, live},
		{"8a", "Tog", progress, f7, ""},
		{"8b", "Tog", "", f7, live},
		{"constant mapping", "Tog", progress, strings.Replace(f5, "{0,1}", "{1}", 1), live},
	} {
		t.Run(tc.name, func(t *testing.T) {
			dir := t.TempDir()
			guard, mapping := "x = 1", "x"
			if strings.HasPrefix(tc.name, "6") {
				guard = "x # 2"
			}
			if tc.name == "constant mapping" {
				mapping = "0"
			}
			writeRefinementFile(t, dir, "Inner.tla", `---- MODULE Inner ----
VARIABLES x,h
vars == <<x,h>>
`+strings.Replace(tc.abs, "Spec ==", `Safe == Init /\ [][Next]_vars
Spec ==`, 1)+"\n====\n")
			writeRefinementFile(t, dir, "Model.tla", `---- MODULE Model ----
VARIABLE x
`+toggle+`Stop == `+guard+` /\ x' = 2
Next == `+tc.next+`
Spec == x = 0 /\ [][Next]_x`+tc.fair+`
I(h) == INSTANCE Inner WITH x <- `+mapping+`
Refines == \EE h : I(h)!Spec
====
`)
			writeRefinementFile(t, dir, "Model.cfg", "SPECIFICATION Spec\nPROPERTY Refines\n")
			status := 0
			if tc.want != "" {
				status = tlc.ExitStatusViolationLiveness
			}
			out := refinementCLI(t, dir, status, "-refinement", "-noTE", "-deadlock", "Model.tla")
			if !strings.Contains(out, "Checking refinement Refines") || !strings.Contains(out, tc.want) ||
				(status != 0 && !strings.Contains(out, "Stuttering") && !strings.Contains(out, "Back to state")) ||
				(tc.name == "3" && !strings.Contains(out, "Back to state")) {
				t.Fatal(out)
			}
		})
	}
}

func TestRefinementImplementationFairness(t *testing.T) {
	const violation = tlc.ExitStatusViolationLiveness
	const invalid = tlc.ExitStatusError
	for _, tc := range []struct {
		name, fair, property, more string
		status                     int
		msg                        string
	}{
		{"non machine closed", `WF_x(Escape)`, "Fails", "", 0, "Checking refinement"},
		{"fair stop", `WF_x(Next)`, "Fails", "", violation, "Back to state"},
		{"bounded action", `WF_x(Next)`, "BadInit", "ACTION_CONSTRAINT Stay", violation, "No fair continuation"},
		{"bounded state", `SF_x(Next)`, "BadInit", "CONSTRAINT Zero", violation, "No fair continuation"},
		{"constant domain", `LET P == \A i \in {0,1} : WF_x(Move(i)) IN P`, "Fails", "", violation, "Back to state"},
		{"ordinary liveness violation", `WF_x(Next)`, "OK Never", "", violation, "Temporal property Never was violated"},
		{"pruned fair edge", `WF_x(Next)`, "Stuck", "CONSTRAINT Zero", 0, "Checking refinement"},
		{"theorem warning", `WF_x(Next)`, "OK", "", 0, "Warning: skipping Partial"},
		{"ordinary liveness", `WF_x(Next)`, "OK Visits", "", 0, "Checking refinement"},
		{"eventually", `<>(x = 1)`, "OK", "", invalid, "unsupported refinement formula at"},
		{"always eventually", `[]<>(x = 1)`, "OK", "", invalid, "unsupported refinement formula at"},
		{"leads to", `(x = 0) ~> (x = 1)`, "OK", "", invalid, "unsupported refinement formula at"},
		{"disjunction", `WF_x(Next) \/ SF_x(Next)`, "OK", "", invalid, "unsupported refinement formula at"},
		{"negation", `~WF_x(Next)`, "OK", "", invalid, "unsupported refinement formula at"},
		{"implication", `WF_x(Next) => WF_x(Next)`, "OK", "", invalid, "unsupported refinement formula at"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			dir := t.TempDir()
			writeRefinementFile(t, dir, "Model.tla", refinementModel+`Escape == x' = 2
Zero == x = 0
Stay == UNCHANGED x
Move(i) == x = i /\ Next
Visits == []<>(x = 1)
Never == <>(x = 2)
Stuck == \EE h : h = 0 /\ [][UNCHANGED h]_<<x,h>> /\ WF_x(Next)
Fair == Spec /\ (`+tc.fair+`)
OK == \EE h : h = 0 /\ [][UNCHANGED h]_<<x,h>>
Fails == \EE h : h = 0 /\ [][FALSE]_<<x,h>>
BadInit == \EE h : h \in {} /\ [][FALSE]_<<x,h>>
THEOREM Partial == Fair => (\EE h : h = 0 /\ [][FALSE]_<<x,h>>) /\ WF_x(Next)
====
`)
			writeRefinementFile(t, dir, "Model.cfg", "SPECIFICATION Fair\nPROPERTY "+tc.property+"\n"+tc.more+"\n")
			out := refinementCLI(t, dir, tc.status, "-refinement", "-deadlock", "-noTE", "Model.tla")
			if !strings.Contains(out, tc.msg) || (tc.more != "" && !strings.Contains(out, "within the configured constraints")) {
				t.Fatal(out)
			}
		})
	}
}

// A fair concrete toggle has just one behavior up to stuttering. Generate
// six-state abstractions (two visible values and three hidden values),
// then enumerate closed walks directly in that graph, without constructing
// witness sets, profiles, or strongly connected components.
type randomFairEdge struct {
	from, to     int
	weak, strong bool
}

func admitsFairToggle(edges []randomFairEdge) bool {
	var reachable, weakEnabled, strongEnabled [6]bool
	reachable[0] = true
	for range reachable {
		for _, e := range edges {
			if reachable[e.from] {
				reachable[e.to] = true
			}
			if e.weak {
				weakEnabled[e.from] = true
			}
			if e.strong {
				strongEnabled[e.from] = true
			}
		}
	}
	type walk struct {
		at                                                         int
		toggled, disabledWeak, tookWeak, enabledStrong, tookStrong bool
	}
	for start, ok := range reachable {
		if !ok {
			continue
		}
		queue := []walk{{at: start}}
		seen := make(map[walk]bool)
		for len(queue) > 0 {
			w := queue[0]
			queue = queue[1:]
			if w.at == start && w.toggled && (w.disabledWeak || w.tookWeak) && (!w.enabledStrong || w.tookStrong) {
				return true
			}
			if seen[w] {
				continue
			}
			seen[w] = true
			for _, e := range edges {
				if e.from != w.at {
					continue
				}
				queue = append(queue, walk{e.to, w.toggled || e.from/3 != e.to/3,
					w.disabledWeak || !weakEnabled[e.from], w.tookWeak || e.weak,
					w.enabledStrong || strongEnabled[e.from], w.tookStrong || e.strong})
			}
		}
	}
	return false
}

func TestRefinementFairRandom(t *testing.T) {
	for seed := uint64(0); seed < 24; seed++ {
		t.Run(fmt.Sprint(seed), func(t *testing.T) {
			rng := rand.New(rand.NewPCG(seed, 37))
			var edges []randomFairEdge
			var all, weak, strong []string
			for i := range 6 {
				for j := range 6 {
					if i == j || rng.IntN(4) != 0 {
						continue
					}
					e := randomFairEdge{i, j, rng.IntN(2) == 0, rng.IntN(2) == 0}
					edges = append(edges, e)
					value := fmt.Sprintf("<<%d,%d,%d,%d>>", i/3, i%3, j/3, j%3)
					all = append(all, value)
					if e.weak {
						weak = append(weak, value)
					}
					if e.strong {
						strong = append(strong, value)
					}
				}
			}
			module := refinementModel + fmt.Sprintf(`Fair == Spec /\ WF_x(Next)
Act(h,S) == \E e \in S : x = e[1] /\ h = e[2] /\ x' = e[3] /\ h' = e[4]
Refines == \EE h : LET v == <<x,h>>
                       Live == WF_v(Act(h,{%s})) /\ SF_v(Act(h,{%s}))
                   IN h = 0 /\ [][Act(h,{%s})]_v /\ Live
====
`, strings.Join(weak, ","), strings.Join(strong, ","), strings.Join(all, ","))
			dir := t.TempDir()
			writeRefinementFile(t, dir, "Model.tla", module)
			writeRefinementFile(t, dir, "Model.cfg", "SPECIFICATION Fair\nPROPERTY Refines\n")
			want := tlc.ExitStatusViolationLiveness
			if admitsFairToggle(edges) {
				want = 0
			}
			t.Logf("expected exit %d\n%s", want, module)
			refinementCLI(t, dir, want, "-refinement", "-noTE", "Model.tla")
		})
	}
}

func TestRefinementFairRejections(t *testing.T) {
	for _, expr := range []string{
		`<>(h = 1)`, `[]<>(h = 1)`, `(h = 0) ~> (h = 1)`,
		`WF_x(Next) \/ SF_x(Next)`, `~WF_x(Next)`,
		`WF_x(Next) => WF_x(Next)`, `\A i \in {0} : <>(h = i)`,
	} {
		t.Run(expr, func(t *testing.T) {
			dir := t.TempDir()
			writeRefinementFile(t, dir, "Model.tla", refinementModel+`Refines == \EE h : LET Extra == (`+expr+`)
                   IN h = 0 /\ [][UNCHANGED h]_<<x,h>> /\ Extra
====
`)
			writeRefinementFile(t, dir, "Model.cfg", "SPECIFICATION Spec\nPROPERTY Refines\n")
			out := refinementCLI(t, dir, tlc.ExitStatusError, "-refinement", "Model.tla")
			if !strings.Contains(out, "unsupported refinement formula at line") {
				t.Fatal(out)
			}
		})
	}
	t.Run("resource limit", func(t *testing.T) {
		dir := t.TempDir()
		writeRefinementFile(t, dir, "Model.tla", strings.Replace(refinementModel, "VARIABLE x", "EXTENDS Naturals\nVARIABLE x", 1)+`Fair == Spec /\ \A i \in 1..65 : WF_x(Next)
Refines == \EE h : h = 0 /\ [][UNCHANGED h]_<<x,h>>
====
`)
		writeRefinementFile(t, dir, "Model.cfg", "SPECIFICATION Fair\nPROPERTY Refines\n")
		out := refinementCLI(t, dir, tlc.ExitStatusError, "-refinement", "Model.tla")
		if !strings.Contains(out, "undetermined") {
			t.Fatal(out)
		}
	})
}
