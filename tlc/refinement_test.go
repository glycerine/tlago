package tlc

import (
	"context"
	"errors"
	"slices"
	"sync"
	"testing"
)

// Build a two-valued hidden variable with an unchanged next action. Use a
// concrete variable of the same spelling to check binding by symbol identity.
func refinementFixture(t *testing.T) (*Tool, *Action, *TLCStateMut) {
	t.Helper()
	UniqueStringInitialize()
	FP64Init()
	SetTLCStateTool(nil)
	SetStateVariables([]string{"h"})
	h := NewFormalParamSymbolNode("h", 0)
	ref := NewOpApplNode(h)
	init := NewBuiltinOpApplNode(OpIn, ref, NewValueNode(NewSetEnumValue([]Value{IntZero, IntOne}, true)))
	next := NewBuiltinOpApplNode(OpUnchanged, ref)
	box := NewBuiltinOpApplNode(OpBox, NewBuiltinOpApplNode(OpSA, next, ref))
	q := NewBuiltinOpApplNode(OpTE, NewBuiltinOpApplNode(OpLand, init, box))
	q.UnbdedQuantSymbols = []*SymbolNode{h}
	check := NewAction(q, EmptyContext, "Hiding")
	tool := NewTool()
	tool.SetActions([]*Action{NewUnnamedAction(next, EmptyContext)})
	tool.ImpliedTemporals = []*Action{check}
	tool.ImpliedTempNames = []string{"Hiding"}
	return tool, check, NewEmptyState().Bind(h.Name, NewIntValue(42))
}

func TestRefinementPrivateSlots(t *testing.T) {
	tool, property, s := refinementFixture(t)
	r := &refinement{tool: tool}
	if err := r.compile(property); err != nil {
		t.Fatal(err)
	}
	var w witnesses
	if err := r.start(s, &w); err != nil {
		t.Fatal(err)
	}
	if len(w.states) != 2 || len(s.values) != 1 || UniqueStringVariableCount() != 1 || len(EmptyState.values) != 1 {
		t.Fatalf("witness count %d, concrete layout %v, empty %v", len(w.states), s.values, EmptyState.values)
	}
	hidden := r.hidden[0].Name
	if hidden.VarLoc() != 1 || hidden.DefnLoc() != -1 || hidden == UniqueStringOf("h") {
		t.Fatal("hidden variable leaked into the concrete variable table")
	}
	var reverse witnesses
	for i := 1; i >= 0; i-- {
		state := w.states[i]
		if state.LookupName("h").(*IntValue).Val != 42 || state.Lookup(hidden).(*IntValue).Val != int32(i) {
			t.Fatalf("concrete or hidden value was overwritten: %v", state.values)
		}
		if err := r.step(state, s, &reverse, true); err != nil {
			t.Fatal(err)
		}
		if i == 1 && w.key() == reverse.key() {
			t.Fatal("a strict subset must have a different key")
		}
	}
	if len(reverse.states) != 2 || reverse.key() != w.key() {
		t.Fatal("duplicate stuttering or enumeration order affected witness identity")
	}
}

func TestRefinementRestoresTool(t *testing.T) {
	tool, property, _ := refinementFixture(t)
	ordinary := NewAction(NewBuiltinOpApplNode(OpDiamond, NewValueNode(BoolTrue)), EmptyContext, "Live")
	tool.ImpliedTemporals = append(tool.ImpliedTemporals, ordinary)
	tool.ImpliedTempNames = append(tool.ImpliedTempNames, "Live")
	writer := NewNoopStateWriter()
	runner := NewTLC(Options{Tool: tool, Refinement: true, StateWriter: writer, DFIDModeSet: true})
	restore, err := runner.prepareRefinement(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	if !slices.Equal(tool.GetImpliedTemporals(), []*Action{ordinary}) || !slices.Equal(tool.GetImpliedTemporalNames(), []string{"Live"}) {
		t.Fatal("ordinary liveness property or attribution lost")
	}
	restore()
	if runner.StateWriter != writer || !slices.Equal(tool.GetImpliedTemporals(), []*Action{property, ordinary}) || !slices.Equal(tool.GetImpliedTemporalNames(), []string{"Hiding", "Live"}) {
		t.Fatal("runner or tool modified after refinement")
	}
}

func TestRefinementConcurrentEdges(t *testing.T) {
	tool, property, s := refinementFixture(t)
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	g := &refinementGraph{IStateWriter: NewNoopStateWriter(), ctx: ctx, states: map[uint64]*TLCStateMut{}, edges: map[uint64][]refinementEdge{}}
	if err := g.WriteInitState(s); err != nil {
		t.Fatal(err)
	}
	fp := s.FingerPrint()
	var wg sync.WaitGroup
	for i := range 8 {
		wg.Go(func() {
			dst := NewEmptyState().Bind(UniqueStringOf("h"), NewIntValue(int32(i)))
			for _, status := range []StateVisitStatus{StateVisitUnseen, StateVisitSeen, StateVisitNotInModel} {
				if err := g.WriteTransition(s, dst, status, nil); err != nil {
					t.Error(err)
				}
			}
		})
	}
	wg.Wait()
	if len(g.edges[fp]) != 16 || len(g.states) != 9 {
		t.Fatalf("got %d edges and %d states", len(g.edges[fp]), len(g.states))
	}
	r := &refinement{tool: tool}
	if err := r.compile(property); err != nil {
		t.Fatal(err)
	}
	if bad, err := g.search(r); bad != nil || err != nil {
		t.Fatalf("unexpected failure %v, %v", bad, err)
	}
	cancel()
	if _, err := g.search(r); !errors.Is(err, context.Canceled) {
		t.Fatalf("expected cancellation, got %v", err)
	}
}
