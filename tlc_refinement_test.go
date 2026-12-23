package tlago

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/glycerine/tlago/tlc"
)

// Each invocation gets fresh TLC globals, just like running the binary.
func TestRefinementCLIProcess(t *testing.T) {
	if i := slices.Index(os.Args, "--"); i >= 0 && os.Getenv("TLAGO_REFINEMENT_TEST") == "1" {
		os.Exit(RunCLI(os.Args[i+1:], os.Stdout, os.Stderr))
	}
}

func refinementCLI(t *testing.T, dir string, want int, args ...string) string {
	t.Helper()
	return refinementCLIWithTimeout(t, 6*time.Second, dir, want, args...)
}

func refinementCLIWithTimeout(t *testing.T, timeout time.Duration, dir string, want int, args ...string) string {
	t.Helper()
	ctx, cancel := context.WithTimeout(t.Context(), timeout)
	defer cancel()
	// The child runs in the generated model's directory. A test binary
	// invoked by relative path must still be locatable from there.
	exe, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	cmd := exec.CommandContext(ctx, exe, append([]string{"-test.run=^TestRefinementCLIProcess$", "--"}, args...)...)
	cmd.Env = append(os.Environ(), "TLAGO_REFINEMENT_TEST=1")
	cmd.Dir = dir
	out, err := cmd.CombinedOutput()
	if ctx.Err() != nil {
		t.Fatalf("tlago %v after %s: %v\n%s", args, timeout, ctx.Err(), out)
	}
	if cmd.ProcessState == nil || cmd.ProcessState.ExitCode() != want || (want == 0 && err != nil) {
		t.Fatalf("tlago %v returned %v, expected exit %d\n%s", args, err, want, out)
	}
	if want != 0 && strings.Contains(string(out), "No error has been found") {
		t.Fatalf("success reported on failure\n%s", out)
	}
	return string(out)
}

func writeRefinementFile(t *testing.T, dir, name, body string) {
	t.Helper()
	if err := os.WriteFile(filepath.Join(dir, name), []byte(body), 0600); err != nil {
		t.Fatal(err)
	}
}

func TestRefinementHistory(t *testing.T) {
	dir := t.TempDir()
	files := map[string]string{}
	for _, name := range []string{"History.tla", "History.cfg", "Abstract.tla"} {
		b, err := os.ReadFile(filepath.Join("examples", "refinement", name))
		if err != nil {
			t.Fatal(err)
		}
		files[name] = string(b)
		writeRefinementFile(t, dir, name, string(b))
	}
	out := refinementCLI(t, dir, 0, "-refinement", "-workers", "2", "-dump", "dot", "graph.dot", "History.tla")
	if !strings.Contains(out, "Checking refinement Refines") || !strings.Contains(out, "5 distinct states") {
		t.Fatal(out)
	}
	if data, err := os.ReadFile(filepath.Join(dir, "graph.dot")); err != nil || !strings.Contains(string(data), "xhist") {
		t.Fatalf("missing concrete dump: %s, %v", data, err)
	}

	// Use the unnamed theorem form and break the second visible step.
	writeRefinementFile(t, dir, "History.tla", strings.Replace(files["History.tla"], "Refines ==", "THEOREM Spec =>", 1))
	writeRefinementFile(t, dir, "History.cfg", "SPECIFICATION Spec\n")
	writeRefinementFile(t, dir, "Abstract.tla", strings.Replace(files["Abstract.tla"], "IF foo = 1 THEN 2 ELSE 1", "foo", 1))
	out = refinementCLI(t, dir, tlc.ExitStatusViolationLiveness, "mc", "-refinement", "-noTE", "History.tla")
	for _, part := range []string{"Checking refinement THEOREM", "State 1:", "xhist = <<0>>", "State 3:", "xhist = <<1, 2>>"} {
		if !strings.Contains(out, part) {
			t.Fatalf("missing %q\n%s", part, out)
		}
	}
	out = refinementCLI(t, dir, 0, "modelcheck", "History.tla")
	if strings.Contains(out, "Checking refinement") {
		t.Fatal(out)
	}
}

const refinementModel = `---- MODULE Model ----
VARIABLE x
Init == x = 0
Next == x' = IF x = 0 THEN 1 ELSE 0
Spec == Init /\ [][Next]_x
`

func TestRefinementProperties(t *testing.T) {
	const violation = tlc.ExitStatusViolationLiveness
	const invalid = tlc.ExitStatusError
	for _, tc := range []struct {
		name, property string
		status         int
		message        string
	}{
		{"initial mismatch", `\EE h : (x = 1 /\ h = 0) /\ [][UNCHANGED h]_<<x,h>>`, violation, "violated by the initial state"},
		{"empty initial domain", `\EE h : h \in {} /\ [][UNCHANGED h]_<<x,h>>`, violation, "violated by the initial state"},
		{"keep later initial choice", `\EE h : h \in {0,1} /\ [][h = 1 /\ UNCHANGED h]_<<x,h>>`, 0, "Checking refinement Refines"},
		{"LET guard sees later witness", `\EE h : LET Ready == (h = 1) IN h \in {0,1} /\ [][IF Ready THEN UNCHANGED h ELSE FALSE]_<<x,h>>`, 0, "Checking refinement Refines"},
		{"LET invariant filters each witness", `\EE h : LET Ready == (h = 0) IN h \in {0,1} /\ [][h = 1 /\ UNCHANGED h]_<<x,h>> /\ []Ready`, violation, "State 2:"},
		{"keep later next choice", `\EE h : h = 0 /\ [][(x' # x /\ (x = 0 \/ h = 1) /\ h' \in {0,1})]_<<x,h>>`, 0, "Checking refinement Refines"},
		{"consistent choices across cycle", `\EE h : h = 0 /\ [][(x' # x /\ h = 0 /\ h' = IF x = 0 THEN 0 ELSE 1)]_<<x,h>>`, violation, "State 4:"},
		{"multiple variables", `\EE a,b : (a = 0 /\ b = TRUE) /\ [][(a = x /\ b = (x = 0) /\ a' = x' /\ b' = ~b)]_<<x,a,b>>`, 0, "Checking refinement Refines"},
		{"nested quantifiers", `\EE a : \EE b : (a = 0 /\ b = TRUE) /\ [][UNCHANGED <<a,b>>]_<<x,a,b>>`, 0, "Checking refinement Refines"},
		{"mapped stuttering", `\EE h : h = 0 /\ [][FALSE]_<<(x \in {0,1}),h>>`, 0, "Checking refinement Refines"},
		{"stutter reads later hidden slot", `\EE h : h = 0 /\ [][FALSE]_<<h = 0,h>>`, 0, "Checking refinement Refines"},
		{"stutter still checks mapped value", `\EE h : h = 0 /\ [][FALSE]_<<x = h,h>>`, violation, "State 2:"},
		{"stutter changes kind", `\EE h : h = 0 /\ [][FALSE]_<<(IF x = 0 THEN "None" ELSE <<x>>),h>>`, violation, "State 2:"},
		{"stutter through tuple operator", `\EE h : LET V(k) == <<(x \in {0,1}),k>> IN h = 0 /\ [][FALSE]_<<V(h)>>`, 0, "Checking refinement Refines"},
		{"must change visible value", `\EE h : h = 0 /\ [][FALSE]_<<x,h>>`, violation, "State 2:"},
		{"hidden closure between steps", `\EE h : h = 0 /\ [][(UNCHANGED x /\ h' = IF h = 0 THEN 1 ELSE 2) \/ (h = 2 /\ x' # x /\ h' = 0)]_<<x,h>>`, 0, "Checking refinement Refines"},
		{"unreachable hidden value", `\EE h : h = 0 /\ [][(UNCHANGED x /\ h' = 1) \/ (h = 2 /\ x' # x /\ h' = 0)]_<<x,h>>`, violation, "State 2:"},
		{"filter initial witnesses", `\EE h : h \in {0,1} /\ [][h = 1 /\ UNCHANGED h]_<<x,h>> /\ [](h = 0)`, violation, "State 2:"},
		{"monitor hidden steps", `\EE h : h = 0 /\ [][(UNCHANGED x /\ h' = 1) \/ (h = 1 /\ x' # x /\ h' = 0)]_<<x,h>> /\ [](h = 0)`, violation, "State 2:"},
		{"monitor visible steps", `\EE h : h = 0 /\ [][h' = x']_<<x,h>> /\ [](h = x)`, 0, "Checking refinement Refines"},
		{"unassigned initial", `\EE h : x = 0 /\ [][UNCHANGED h]_<<x,h>>`, invalid, "must be assigned"},
		{"unassigned successor", `\EE h : h = 0 /\ [][x' # x]_<<x,h>>`, invalid, "must be assigned"},
		{"missing from subscript", `\EE h : h = 0 /\ [][UNCHANGED h]_x`, invalid, "stuttering subscript"},
		{"unsupported eventuality", `\EE h : h = 0 /\ [][UNCHANGED h]_<<x,h>> /\ <>(h = 1)`, invalid, "unsupported refinement formula"},
		{"no safety relation", `\EE h : h = 0`, invalid, "expected \\EE"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			dir := t.TempDir()
			writeRefinementFile(t, dir, "Model.tla", refinementModel+"Refines == "+tc.property+"\n====\n")
			writeRefinementFile(t, dir, "Model.cfg", "SPECIFICATION Spec\nPROPERTY Refines\n")
			out := refinementCLI(t, dir, tc.status, "modelcheck", "-noTE", "-refinement", "Model.tla")
			if !strings.Contains(out, tc.message) || strings.Contains(out, "was changed while") {
				t.Fatal(out)
			}
		})
	}
}

func TestRefinementGraph(t *testing.T) {
	// Both initial branches reach x=3. Only the branch through x=2 loses
	// its witness on the next edge. Unioning witnesses at x=3 would pass.
	const model = `---- MODULE Model ----
VARIABLE x
Init == x = 0
Next == CASE x = 0 -> x' \in {1,2}
          [] x \in {1,2} -> x' = 3
          [] OTHER -> x' = 4
Spec == Init /\ [][Next]_x
Limit == x # 2
LimitAction == x' # 2
Refines == \EE h : h = 0 /\ [][(x' # x /\ (x # 3 \/ h = 1)
                                    /\ h' = IF x = 0 THEN x' ELSE h)]_<<x,h>>
====
`
	dir := t.TempDir()
	writeRefinementFile(t, dir, "Model.tla", model)
	cfg := "SPECIFICATION Spec\nPROPERTY Refines\n"
	writeRefinementFile(t, dir, "Model.cfg", cfg)
	out := refinementCLI(t, dir, tlc.ExitStatusViolationLiveness, "-refinement", "-noTE", "-workers", "2", "Model.tla")
	for _, part := range []string{"x = 0", "x = 2", "x = 3", "x = 4"} {
		i := strings.Index(out, part)
		if i < 0 {
			t.Fatalf("missing %q in trace\n%s", part, out)
		}
		out = out[i+len(part):]
	}
	for _, constraint := range []string{"CONSTRAINT Limit", "ACTION_CONSTRAINT LimitAction"} {
		writeRefinementFile(t, dir, "Model.cfg", cfg+constraint+"\n")
		refinementCLI(t, dir, 0, "-refinement", "Model.tla")
	}
}

func TestRefinementSelection(t *testing.T) {
	dir := t.TempDir()
	writeRefinementFile(t, dir, "Model.tla", refinementModel+`Refines == \EE h : h = 0 /\ [][UNCHANGED h]_<<x,h>>
Fails == \EE h : h = 0 /\ [][FALSE]_<<x,h>>
AlwaysZero == x = 0
Live == <>(x = 2)
Fair == Spec /\ WF_x(Next)
THEOREM Fair => \EE h : h = 0 /\ [][FALSE]_<<x,h>>
====
`)
	for _, tc := range []struct {
		name, cfg string
		args      []string
		status    int
		message   string
	}{
		{"mismatched theorem", "SPECIFICATION Spec", nil, tlc.ExitStatusError, "matching SPECIFICATION"},
		{"two checks", "SPECIFICATION Spec\nPROPERTY Refines Fails", nil, tlc.ExitStatusViolationLiveness, "Action property Fails"},
		{"ordinary invariant", "SPECIFICATION Spec\nPROPERTY Refines\nINVARIANT AlwaysZero", nil, tlc.ExitStatusViolationSafety, "AlwaysZero"},
		{"ordinary liveness", "SPECIFICATION Spec\nPROPERTY Refines Live", nil, tlc.ExitStatusViolationLiveness, "Temporal property Live was violated"},
		{"fair implementation", "SPECIFICATION Fair\nPROPERTY Refines", nil, tlc.ExitStatusViolationLiveness, "Back to state"},
		{"view", "SPECIFICATION Spec\nPROPERTY Refines\nVIEW AlwaysZero", nil, tlc.ExitStatusError, "SYMMETRY or VIEW"},
		{"simulation", "SPECIFICATION Spec\nPROPERTY Refines", []string{"-simulate", "num=1"}, tlc.ExitStatusError, "breadth-first"},
		{"dfid", "SPECIFICATION Spec\nPROPERTY Refines", []string{"-dfid", "1"}, tlc.ExitStatusError, "breadth-first"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			writeRefinementFile(t, dir, "Model.cfg", tc.cfg+"\n")
			args := append([]string{"-refinement", "-noTE"}, tc.args...)
			out := refinementCLI(t, dir, tc.status, append(args, "Model.tla")...)
			if !strings.Contains(out, tc.message) {
				t.Fatal(out)
			}
		})
	}
}

func TestRefinementPartialMapping(t *testing.T) {
	dir := t.TempDir()
	abstract, err := os.ReadFile(filepath.Join("examples", "refinement", "Abstract.tla"))
	if err != nil {
		t.Fatal(err)
	}
	writeRefinementFile(t, dir, "Abstract.tla", string(abstract))
	writeRefinementFile(t, dir, "Model.cfg", "INIT Init\nNEXT Next\nPROPERTY Refines\n")
	// Only the history is observable. Changing bar alone must permit an
	// abstract stutter, and every initial choice still needs a witness.
	const model = `---- MODULE Model ----
EXTENDS Sequences
VARIABLES xhist, bar
Last(s) == s[Len(s)]
Init == bar \in BOOLEAN /\ xhist = <<0>>
Next == \/ UNCHANGED xhist /\ bar' = ~bar
        \/ xhist' = <<IF Last(xhist) = 1 THEN 2 ELSE 1>> /\ UNCHANGED bar
Abstract(foo) == INSTANCE Abstract WITH x <- Last(xhist)
Refines == \EE foo : Abstract(foo)!Spec
====
`
	writeRefinementFile(t, dir, "Model.tla", model)
	out := refinementCLI(t, dir, 0, "-refinement", "-workers", "2", "Model.tla")
	if !strings.Contains(out, "6 distinct states") {
		t.Fatal(out)
	}
	writeRefinementFile(t, dir, "Model.tla", strings.Replace(model, "<<0>>", "<<IF bar THEN 1 ELSE 0>>", 1))
	out = refinementCLI(t, dir, tlc.ExitStatusViolationLiveness, "-refinement", "-noTE", "Model.tla")
	if !strings.Contains(out, "violated by the initial state") || !strings.Contains(out, "bar = TRUE") {
		t.Fatal(out)
	}
}
