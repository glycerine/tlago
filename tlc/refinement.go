package tlc

import (
	"context"
	"encoding/binary"
	"fmt"
	"slices"
	"sync"
)

// refinementGraph observes only transitions admitted by TLC's constraints.
// Record even edges to seen states. Their destination may have a different
// set of possible witnesses when reached along this particular prefix.
type refinementGraph struct {
	IStateWriter
	ctx            context.Context
	checks         []*refinement
	implementation fairness
	constrained    bool
	noFairSuffix   map[uint64]bool
	mu             sync.Mutex
	initial        []uint64
	states         map[uint64]*TLCStateMut
	edges          map[uint64][]refinementEdge
}

type refinementEdge struct {
	to     uint64
	action *Action
}

func (g *refinementGraph) IsNoop() bool { return false }

func (g *refinementGraph) WriteInitState(s *TLCStateMut) error {
	fp := s.FingerPrint()
	g.mu.Lock()
	g.initial = append(g.initial, fp)
	g.states[fp] = s.Copy()
	g.mu.Unlock()
	return g.IStateWriter.WriteInitState(s)
}

func (g *refinementGraph) WriteTransition(from, to *TLCStateMut, status StateVisitStatus, a *Action, predicates ...SemanticNode) error {
	if status != StateVisitNotInModel {
		src, dst := from.FingerPrint(), to.FingerPrint()
		g.mu.Lock()
		if status == StateVisitUnseen {
			g.states[dst] = to.Copy()
		}
		g.edges[src] = append(g.edges[src], refinementEdge{dst, a})
		g.mu.Unlock()
	}
	return g.IStateWriter.WriteTransition(from, to, status, a, predicates...)
}

func refinementOp(n SemanticNode, opcode int) *OpApplNode {
	if a, ok := n.(*OpApplNode); ok && GetOpCode(a.Operator.Name) == opcode {
		return a
	}
	return nil
}

func (t *TLC) prepareRefinement(ctx context.Context) (func(), error) {
	_, timeBound := stopAfterFromJavaProperty()
	if t.Mode == RunModeSimulate || t.DFIDMode || t.FromCheckpoint != nil || t.StopAfter > 0 ||
		timeBound || t.DebugPort >= 0 || toolProbabilisticEnabled() {
		return nil, fmt.Errorf("-refinement requires a fresh, exhaustive breadth-first run")
	}
	tool := t.Tool
	if tool.HasSymmetry() || tool.GetViewSpec() != nil {
		return nil, fmt.Errorf("-refinement requires complete concrete states without SYMMETRY or VIEW")
	}
	impl := &refinement{tool: tool}
	for _, a := range tool.GetTemporals() {
		if err := impl.decompose(a.ownedPred(), a.ownedContext(), true); err != nil {
			return nil, fmt.Errorf("implementation: %w", err)
		}
	}
	g := &refinementGraph{
		ctx: ctx, IStateWriter: t.StateWriter,
		implementation: impl.fair, constrained: tool.HasStateOrActionConstraints(),
		states: make(map[uint64]*TLCStateMut),
		edges:  make(map[uint64][]refinementEdge),
	}
	var properties []*Action
	if isNil(g.IStateWriter) {
		g.IStateWriter = NewNoopStateWriter()
	}

	// Only remove the selected properties from the ordinary liveness pass.
	// Restore the caller's tool even if initialization or checking fails.
	props, names := &tool.ImpliedTemporals, &tool.ImpliedTempNames
	if p := tool.GetSpecProcessor(); p != nil {
		props, names = &p.ImpliedTemporals, &p.ImpliedTempNames
		properties = refinementTheorems(p)
	}
	ordinary, ordinaryNames := []*Action{}, []string{}
	for i, a := range *props {
		if refinementOp(a.ownedPred(), OpcodeTE) != nil {
			properties = append(properties, a)
		} else {
			ordinary = append(ordinary, a)
			ordinaryNames = append(ordinaryNames, (*names)[i])
		}
	}
	if len(properties) == 0 {
		return nil, fmt.Errorf("-refinement requires a PROPERTY starting with \\EE or THEOREM Spec => \\EE ... matching SPECIFICATION Spec")
	}
	if len(tool.GetActions()) == 0 {
		return nil, fmt.Errorf("-refinement requires a concrete next-state relation")
	}
	for _, property := range properties {
		r := &refinement{tool: tool, name: property.GetName()}
		if err := r.compile(property); err != nil {
			return nil, fmt.Errorf("%s: %w", r.name, err)
		}
		g.checks = append(g.checks, r)
	}
	oldProps, oldNames, oldWriter := *props, *names, t.StateWriter
	*props, *names, t.StateWriter = ordinary, ordinaryNames, g
	return func() { *props, *names, t.StateWriter = oldProps, oldNames, oldWriter }, nil
}

// The implication's antecedent must denote the behavior being explored.
// Other theorems remain proof statements and are not TLC obligations.
func refinementTheorems(p *SpecProcessor) []*Action {
	if p.SpecificationName == "" || p.RootModule == nil {
		return nil
	}
	var properties []*Action
	for _, th := range p.RootModule.GetTheorems() {
		imp := refinementOp(th.GetTheorem(), OpcodeImplies)
		if imp == nil || len(imp.Args) != 2 {
			continue
		}
		lhs, ok := imp.Args[0].(*OpApplNode)
		if !ok || len(lhs.Args) != 0 || lhs.Operator.Name.String() != p.SpecificationName {
			continue
		}
		name := "THEOREM " + semanticNodeLocationString(th)
		if th.GetName() != nil {
			name = th.GetName().String()
		}
		if refinementOp(imp.Args[1], OpcodeTE) == nil {
			if containsRefinement(imp.Args[1], make(map[SemanticNode]bool)) {
				ToolIOPrintln("Warning: skipping " + name + ": consequent contains \\EE but is not a supported refinement property")
			}
			continue
		}
		properties = append(properties, NewAction(imp.Args[1], EmptyContext, name))
	}
	return properties
}

func containsRefinement(n SemanticNode, seen map[SemanticNode]bool) bool {
	if isNil(n) || seen[n] {
		return false
	}
	seen[n] = true
	if a, ok := n.(*OpApplNode); ok {
		if GetOpCode(a.Operator.Name) == OpcodeTE || (a.Operator.Definition != nil && containsRefinement(a.Operator.Definition, seen)) {
			return true
		}
	}
	for _, child := range SemanticListOfChildren(n) {
		if containsRefinement(child, seen) {
			return true
		}
	}
	return false
}

// A witness is a completed TLC state with the concrete values pre-bound and
// one private slot per existentially quantified variable. Keeping the bindings
// in the semantic context preserves INSTANCE substitutions, including primes
// on nontrivial expressions such as Last(xhist).
type refinement struct {
	name       string
	invariants []*Action
	tool       *Tool
	hidden     []*SymbolNode
	init       []*Action
	next       *Action
	subscript  SemanticNode
	fair       fairness
	product    []*refinementPrefix
	successors map[refinementStep][]*TLCStateMut
}

func (r *refinement) compile(property *Action) error {
	body, c := property.ownedPred(), property.ownedContext()
	for {
		ee := refinementOp(body, OpcodeTE)
		if ee == nil {
			break
		}
		for _, formal := range ee.UnbdedQuantSymbols {
			// Keep private slots out of the shared variable and definition
			// tables, even when an imported declaration has the same name.
			name := &UniqueString{s: formal.Name.String(), loc: len(stateVariables) + len(r.hidden), unregistered: true, privateSlot: true}
			v := &SymbolNode{Name: name, Kind: SymbolVariableDecl, Declaration: true}
			r.hidden = append(r.hidden, v)
			c = c.Cons(formal, r.tool.GetVal(NewOpApplNode(v), EmptyContext, false))
		}
		body = ee.Args[0]
	}
	if err := r.decompose(body, c, false); err != nil {
		return err
	}
	if len(r.hidden) == 0 || len(r.init) == 0 || r.next == nil {
		return fmt.Errorf("expected \\EE variables : Init /\\ [][Next]_vars")
	}
	return nil
}

// Expand only the temporal skeleton. Leave state predicates and actions to
// TLC's usual generators, including their finite enumeration rules.
func (r *refinement) decompose(n SemanticNode, c *Context, fairOnly bool) error {
	t := r.tool
	if !fairOnly && t.GetLevelBound(n, c) <= TLCLevelState {
		r.init = append(r.init, NewUnnamedAction(n, c))
		return nil
	}
	switch a := n.(type) {
	case *SubstInNode:
		c1 := c
		for _, sub := range a.Substs {
			c1 = c1.Cons(sub.GetOp(), t.GetVal(sub.GetExpr(), c, false))
		}
		return r.decompose(a.GetBody(), c1, fairOnly)
	case *LabelNode:
		return r.decompose(a.Body, c, fairOnly)
	case *LetInNode:
		return r.decompose(a.Body, letDefinitionsContext(c, a.Lets, a.Bindings...), fairOnly)
	case *OpApplNode:
		switch GetOpCode(a.Operator.Name) {
		case OpcodeLand, OpcodeCL:
			for _, arg := range a.Args {
				if err := r.decompose(arg, c, fairOnly); err != nil {
					return err
				}
			}
			return nil
		case OpcodeNop:
			return r.decompose(a.Args[0], c, fairOnly)
		case OpcodeWF, OpcodeSF:
			return r.fair.add(a, c)
		case OpcodeBF:
			for _, bound := range a.GetBdedQuantBounds() {
				if t.GetLevelBound(bound, c) != TLCLevelConstant {
					return fmt.Errorf("fairness requires constant bounds at %s", semanticNodeLocationString(bound))
				}
			}
			enum, err := t.Contexts(a, c, EmptyState, EmptyState, EvalClear, DoNotRecordCostModel)
			if err != nil {
				return fmt.Errorf("fairness at %s: %w", semanticNodeLocationString(n), err)
			}
			for c1 := enum.NextElement(); c1 != nil; c1 = enum.NextElement() {
				if err := r.decompose(a.Args[0], c1, true); err != nil {
					return err
				}
			}
			return enum.Err()
		case OpcodeBox:
			if fairOnly {
				break
			}
			if box := refinementOp(a.Args[0], OpcodeSA); box != nil && r.next == nil {
				components := collectSubscriptVariables(r.tool, box.Args[1], c, true)
				for _, v := range r.hidden {
					if !slices.Contains(components, v) {
						return fmt.Errorf("hidden variable %s must be a component of the stuttering subscript", v.Name)
					}
				}
				r.next = NewUnnamedAction(box.Args[0], c)
				r.subscript = box.Args[1]
				return nil
			}
			if t.GetLevelBound(a.Args[0], c) <= TLCLevelState {
				r.invariants = append(r.invariants, NewUnnamedAction(a.Args[0], c))
				return nil
			}
		case 0:
			value := t.LookupSymbolValue(a.Operator, c, false)
			if lazy, ok := value.(*LazyValue); ok {
				return r.decompose(lazy.ownedExpr(), lazy.ownedContext(), fairOnly)
			}
			if def, ok := value.(*OpDefNode); ok && !def.GetInRecursive() {
				c1, err := t.GetOpContext(def, a.Args, c, false)
				if err != nil {
					return err
				}
				return r.decompose(def.GetBody(), c1, fairOnly)
			}
		}
	}
	return fmt.Errorf("unsupported refinement formula at %s, expected a conjunction of WF or SF for fairness", semanticNodeLocationString(n))
}

func (r *refinement) extend(s *TLCStateMut) *TLCStateMut {
	out := s.Copy()
	out.values = append(out.values, make([]Value, len(r.hidden))...)
	return out
}

type witnesses struct {
	states []*TLCStateMut
	seen   map[uint64]bool
}

func (r *refinement) add(w *witnesses, s *TLCStateMut) error {
	if !s.AllAssigned() {
		return fmt.Errorf("every hidden variable must be assigned in Init and each enabled Next branch")
	}
	// A boxed state predicate must hold even at inserted hidden steps.
	for _, inv := range r.invariants {
		ok, err := r.tool.IsValidState(inv, s)
		if err != nil || !ok {
			return err
		}
	}
	w.insert(s)
	return nil
}

func (w *witnesses) insert(s *TLCStateMut) {
	fp := s.FingerPrint()
	if w.seen == nil {
		w.seen = make(map[uint64]bool)
	}
	if !w.seen[fp] {
		w.seen[fp] = true
		w.states = append(w.states, s.Copy())
	}
}

// A set has no enumeration order. Encode the sorted TLC fingerprints without
// hashing the entire set down to another single fingerprint.
func (w *witnesses) key() string {
	fps := make([]uint64, 0, len(w.seen))
	for fp := range w.seen {
		fps = append(fps, fp)
	}
	slices.Sort(fps)
	key := make([]byte, 0, 8*len(fps))
	for _, fp := range fps {
		key = binary.LittleEndian.AppendUint64(key, fp)
	}
	return string(key)
}

func (r *refinement) start(s *TLCStateMut, w *witnesses) error {
	collect := NewStateFunctor(func(state *TLCStateMut) (any, error) { return nil, r.add(w, state) })
	rest := EmptyActionItemList
	for i := len(r.init) - 1; i > 0; i-- {
		rest = rest.ConsAction(r.init[i], ActionItemPred)
	}
	a := r.init[0]
	return r.tool.GetInitStatesForPredicate(a.Pred, rest, a.Con, r.extend(s), collect, DoNotRecordCostModel)
}

func (r *refinement) step(from, to *TLCStateMut, w *witnesses, allowStutter bool) error {
	a := r.next
	collect := NewNextStateFunctor(func(_ *TLCStateMut, _ *Action, s *TLCStateMut) (any, error) { return nil, r.add(w, s) })
	collect.preboundConcrete = true
	_, err := r.tool.GetNextStatesForPredicate(a, a.Pred, EmptyActionItemList, a.Con, from, r.extend(to), collect, DoNotRecordCostModel)
	if err != nil || !allowStutter {
		return err
	}

	// compile requires every hidden variable to occur as a component of
	// the subscript, so UNCHANGED has exactly one candidate hidden tuple.
	// Bind it before evaluation: an earlier component can read a later
	// variable, for example <<h = 0, h>>. Next still enumerates freely.
	same := r.extend(to)
	copy(same.values[len(to.values):], from.values[len(to.values):])
	// A state change can also change the kind of a component (e.g. a
	// string sentinel and a tuple in MinMax). Comparing unlike kinds
	// with TLC's ordinary equality can raise a type error. Distinct
	// fingerprints rule out stuttering without such a comparison.
	before, err := r.tool.Eval(r.subscript, a.Con, from, EmptyState, EvalClear, DoNotRecordCostModel)
	if err != nil {
		return err
	}
	after, err := r.tool.Eval(r.subscript, a.Con, same, nil, EvalClear, DoNotRecordCostModel)
	if err != nil || before.FingerPrint(FP64New()) != after.FingerPrint(FP64New()) {
		return err
	}
	ok, err := before.Equal(after)
	if err != nil || !ok {
		return err
	}
	return r.add(w, same)
}

type refinementPrefix struct {
	refinementEdge
	parent   *refinementPrefix
	w        witnesses
	out      []productEdge
	loop     []refinementEdge
	liveness bool
}

// Explore the product of the concrete graph and the powerset of hidden
// states. A prefix fails exactly when it has no consistent witness left.
// For finite safety specifications, nonempty sets at every depth imply
// an infinite witness by finite branching (Koenig's lemma).
func (g *refinementGraph) search(r *refinement) (*refinementPrefix, error) {
	seen := make(map[string]int)
	if len(r.fair.conditions) > 0 {
		r.successors = make(map[refinementStep][]*TLCStateMut)
		defer func() { r.successors = nil; r.product = nil }()
	}
	var queue []*refinementPrefix
	visit := func(parent *refinementPrefix, e refinementEdge) (*refinementPrefix, error) {
		s := g.states[e.to]
		if s == nil {
			return nil, fmt.Errorf("incomplete concrete state graph")
		}
		p := &refinementPrefix{refinementEdge: e, parent: parent}
		if parent == nil {
			if err := r.start(s, &p.w); err != nil {
				return nil, err
			}
		} else {
			for _, from := range parent.w.states {
				if err := r.advance(from, s, &p.w, true); err != nil {
					return nil, err
				}
			}
		}
		if len(p.w.states) == 0 {
			return g.fairContinuation(r.tool, p)
		}
		// Temporal hiding permits insertion of finite sequences of steps
		// which change only hidden variables. Close to a fixed point.
		for i := 0; i < len(p.w.states); i++ {
			if err := g.ctx.Err(); err != nil {
				return nil, err
			}
			if err := r.advance(p.w.states[i], s, &p.w, false); err != nil {
				return nil, err
			}
		}
		// Each witness fingerprint also includes the concrete state.
		key := p.w.key()
		dst, known := seen[key]
		if !known {
			dst = len(r.product)
			seen[key] = dst
			queue = append(queue, p)
			if len(r.fair.conditions) > 0 {
				r.product = append(r.product, p)
				p.out = append(p.out, productEdge{refinementEdge{to: p.to}, dst})
			}
		}
		if parent != nil && len(r.fair.conditions) > 0 && parent.to != e.to {
			parent.out = append(parent.out, productEdge{e, dst})
		}
		return nil, nil
	}
	for _, fp := range g.initial {
		if bad, err := visit(nil, refinementEdge{to: fp}); bad != nil || err != nil {
			return bad, err
		}
	}
	for len(queue) > 0 {
		p := queue[0]
		queue[0] = nil
		queue = queue[1:]
		for _, e := range g.edges[p.to] {
			if bad, err := visit(p, e); bad != nil || err != nil {
				return bad, err
			}
		}
		// Descendants only need the incoming edge for trace printing.
		if len(r.fair.conditions) == 0 {
			p.w = witnesses{}
		}
	}
	if len(r.product) > 0 {
		return g.checkFairWitnesses(r)
	}
	return nil, g.ctx.Err()
}

func (g *refinementGraph) check() int {
	if g.constrained {
		ToolIOPrintln("Refinement checks cover only behaviors within the configured constraints.")
	}
	for _, r := range g.checks {
		name := r.name
		ToolIOPrintln("Checking refinement " + name)
		bad, err := g.search(r)
		if err != nil {
			return PrintError(ECGeneral, "Refinement undetermined for "+name+": "+err.Error())
		}
		if bad != nil {
			return g.report(name, bad)
		}
	}
	return NoError
}

func (g *refinementGraph) report(name string, bad *refinementPrefix) int {
	code := ECTLCActionPropertyViolatedBehavior
	if bad.liveness {
		code = PrintError(ECTLCTemporalPropertyViolated, name)
		ToolIOPrintln("Refinement liveness violation: hidden values fit every prefix but no single hidden run is fair.")
	} else {
		ToolIOPrintln("Refinement safety violation: no hidden value fits the prefix.")
		if bad.parent == nil {
			code = PrintError(ECTLCPropertyViolatedInitial, name, g.states[bad.to].String())
		}
	}
	if code == ECTLCActionPropertyViolatedBehavior {
		PrintError(code, name)
	}
	if bad.liveness {
		PrintError(ECTLCCounterExample)
	} else {
		PrintError(ECTLCBehaviorUpToThisPoint)
	}
	var trace []refinementEdge
	for p := bad; p != nil; p = p.parent {
		trace = append(trace, p.refinementEdge)
	}
	slices.Reverse(trace)
	// A stutter inside a longer walk adds no implementation marks:
	// the next outgoing edge already includes the same source state.
	// Synthetic stutters have no TLC action to print.
	if len(bad.loop) > 1 {
		previous := bad.to
		loop := slices.DeleteFunc(bad.loop, func(e refinementEdge) bool {
			stutter := previous == e.to
			previous = e.to
			return stutter
		})
		if len(loop) == 0 {
			loop = []refinementEdge{{to: bad.to}}
		}
		bad.loop = loop
	}
	start := len(trace)
	if len(bad.loop) > 0 {
		trace = append(trace, bad.loop[:len(bad.loop)-1]...)
	}
	var prev *TLCStateMut
	for i, p := range trace {
		s := g.states[p.to].Copy()
		info := NewTLCStateInfo(s)
		if prev != nil {
			s.SetPredecessor(prev)
			info = NewTLCStateInfo(s, p.action)
		}
		info.StateNumber = int64(i + 1)
		PrintInvariantViolationStateTraceState(info, prev, i+1, i == len(trace)-1)
		prev = s
	}
	switch len(bad.loop) {
	case 0:
		ToolIOPrintln("No fair continuation within the constraints. Leaving the bound may extend this prefix.")
	case 1:
		PrintStutteringState(start)
	default:
		last := bad.loop[len(bad.loop)-1]
		PrintBackToState(NewTLCStateInfo(g.states[last.to], last.action), start)
	}
	return code
}
