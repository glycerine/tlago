package tlago

import (
	"fmt"
	"math/rand/v2"
	"os"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/glycerine/tlago/tlc"
)

// A shuffled cycle makes every vertex reachable and live. Shortcuts give
// different histories for the same vertex. The forbidden window starts
// either in Init or exactly one edge away, to exercise window eviction.
type historyWalk struct {
	initial, forbidden                 []int
	edges                              [][]int
	delayed, newestFirst, trackVisited bool
}

func randomHistoryWalk(seed uint64) historyWalk {
	r := rand.New(rand.NewPCG(seed, 17))
	n := 3 + r.IntN(4)
	cycle := r.Perm(n)
	w := historyWalk{
		initial:      cycle[:1+r.IntN(2)],
		edges:        make([][]int, n),
		delayed:      seed&1 != 0,
		newestFirst:  seed&2 != 0,
		trackVisited: seed&4 != 0,
	}
	for i, x := range cycle {
		w.edges[x] = []int{cycle[(i+1)%n]}
		if i == 0 || r.IntN(2) == 0 {
			w.edges[x] = append(w.edges[x], cycle[(i+2+r.IntN(n-2))%n])
		}
	}
	x := w.initial[r.IntN(len(w.initial))]
	if r.IntN(2) == 0 {
		x = cycle[len(w.initial)] // successor of the last initial vertex
	}
	w.forbidden = []int{x}
	for range 2 + r.IntN(3) {
		dest := w.edges[x]
		x = dest[r.IntN(len(dest))]
		w.forbidden = append(w.forbidden, x)
	}
	return w
}

func historyValues(xs []int) string {
	values := make([]string, len(xs))
	for i, x := range xs {
		values[i] = strconv.Itoa(x)
	}
	return strings.Join(values, ", ")
}

func (w historyWalk) walkModule() string {
	var choices []string
	for x, dest := range w.edges {
		choices = append(choices, fmt.Sprintf("x = %d -> {%s}", x, historyValues(dest)))
	}
	return fmt.Sprintf(`---- MODULE Walk ----
EXTENDS Sequences, Naturals
VARIABLE x
Init == x \in {%s}
Next == x' \in (CASE %s) \/ UNCHANGED x
Spec == Init /\ [][Next]_x
====
`, historyValues(w.initial), strings.Join(choices, "\n                 [] "))
}

// Recorded extends the very same walk. A history update either accompanies
// each change of x, or must catch up in a hidden-only step before x can
// change again. The latter exercises closure even at vertices on a cycle.
func (w historyWalk) recordedModule() string {
	bad := slices.Clone(w.forbidden)
	width := len(bad)
	latest := "history[Len(history)]"
	update := fmt.Sprintf("Append(IF Len(history) = %d THEN Tail(history) ELSE history, v)", width)
	if w.newestFirst {
		slices.Reverse(bad)
		latest = "history[1]"
		update = fmt.Sprintf(`<<v>> \o (IF Len(history) = %d THEN SubSeq(history, 1, %d) ELSE history)`, width, width-1)
	}
	vars := "history"
	init := `Init /\ history = <<x>>`
	move := `Next /\ x' # x`
	valid := fmt.Sprintf(`Len(history) \in 1..%d`, width)
	catchUp := `UNCHANGED x /\ history' = Record(x)`
	if w.trackVisited {
		vars += ", visited"
		init += ` /\ visited = {x}`
		move += ` /\ visited' = visited \cup {x'}`
		catchUp += ` /\ UNCHANGED visited`
		valid += ` /\ Latest \in visited /\ x \in visited`
	}
	next := move + ` /\ history' = Record(x')`
	if w.delayed {
		next = fmt.Sprintf(`\/ Latest = x /\ %s /\ UNCHANGED history
         \/ Latest # x /\ %s`, move, catchUp)
	} else {
		valid += ` /\ Latest = x`
	}
	return fmt.Sprintf(`---- MODULE Recorded ----
EXTENDS Walk
VARIABLES %s
Latest == %s
Record(v) == %s
HInit == %s
HNext == %s
HSpec == HInit /\ [][HNext]_<<Latest, x, %s>>
Valid == %s
Avoid == history # <<%s>>
====
`, vars, latest, update, init, next, vars, valid, historyValues(bad))
}

func (w historyWalk) modelModule() string {
	params, args, bind := "history", "trail", `\EE trail :`
	if w.trackVisited {
		params, args = "history, visited", "trail, seen"
		bind = `\EE trail, seen :`
		if w.delayed {
			bind = `\EE trail : \EE seen :`
		}
	}
	return fmt.Sprintf(`---- MODULE Model ----
EXTENDS Walk
Logged(%s) == INSTANCE Recorded
Refines == %s Logged(%s)!HSpec /\ []Logged(%s)!Valid
Broken == %s Logged(%s)!HSpec /\ []Logged(%s)!Valid /\ []Logged(%s)!Avoid
====
`, params, bind, args, args, bind, args, args, args)
}

func (w historyWalk) checkTrace(t *testing.T, out string) {
	t.Helper()
	var path []int
	for line := range strings.Lines(out) {
		if strings.HasPrefix(line, "x = ") {
			x, err := strconv.Atoi(strings.TrimSpace(strings.TrimPrefix(line, "x = ")))
			if err != nil {
				t.Fatal(out)
			}
			path = append(path, x)
		}
	}
	// A delayed recorder can postpone the forbidden update until the
	// next change is requested. Any outgoing edge forces that update.
	if w.delayed {
		last := w.forbidden[len(w.forbidden)-1]
		if len(path) == 0 || !slices.Contains(w.edges[last], path[len(path)-1]) {
			t.Fatalf("expected one more edge after %v\n%s", w.forbidden, out)
		}
		path = path[:len(path)-1]
	}
	// If the window starts outside Init, filling it evicts the initial
	// vertex. Either initial vertex with an edge to the window is valid.
	if first := w.forbidden[0]; !slices.Contains(w.initial, first) {
		if len(path) == 0 || !slices.Contains(w.initial, path[0]) || !slices.Contains(w.edges[path[0]], first) {
			t.Fatalf("expected an initial edge into %v\n%s", w.forbidden, out)
		}
		path = path[1:]
	}
	if !strings.Contains(out, "Checking refinement Broken") ||
		!strings.Contains(out, "Action property Broken is violated") || !slices.Equal(path, w.forbidden) {
		t.Fatalf("expected forbidden history %v\n%s", w.forbidden, out)
	}
}

func TestRefinementRandomHistory(t *testing.T) {
	// Eight consecutive seeds cover every combination of recording modes.
	var start uint64
	if s := os.Getenv("TLAGO_EE_SEED"); s != "" {
		var err error
		start, err = strconv.ParseUint(s, 10, 64)
		if err != nil {
			t.Fatal(err)
		}
	}
	for i := range uint64(8) {
		seed := start + i
		t.Run(fmt.Sprintf("seed_%d", seed), func(t *testing.T) {
			dir := t.TempDir()
			w := randomHistoryWalk(seed)
			module := func(name, body string) {
				t.Logf("%s\n%s", name, body)
				writeRefinementFile(t, dir, name, body)
			}
			module("Walk.tla", w.walkModule())
			module("Recorded.tla", w.recordedModule())
			module("Model.tla", w.modelModule())

			// Projection of the augmented spec implies the original spec.
			writeRefinementFile(t, dir, "Recorded.cfg", "SPECIFICATION HSpec\nPROPERTY Spec\nINVARIANT Valid\n")
			reverse := refinementCLI(t, dir, 0, "-noTE", "-workers", "1", "Recorded.tla")
			if !strings.Contains(reverse, "No error has been found") {
				t.Fatal(reverse)
			}

			// Every original behavior must also have a consistent history.
			args := []string{"-refinement", "-noTE", "-workers", "1", "Model.tla"}
			writeRefinementFile(t, dir, "Model.cfg", "SPECIFICATION Spec\nPROPERTY Refines\n")
			out := refinementCLI(t, dir, 0, args...)
			if !strings.Contains(out, "No error has been found") ||
				!strings.Contains(out, "Checking refinement Refines") ||
				!strings.Contains(out, fmt.Sprintf(", %d distinct states found", len(w.edges))) {
				t.Fatal(out)
			}

			writeRefinementFile(t, dir, "Model.cfg", "SPECIFICATION Spec\nPROPERTY Broken\n")
			w.checkTrace(t, refinementCLI(t, dir, tlc.ExitStatusViolationLiveness, args...))
		})
	}
}
