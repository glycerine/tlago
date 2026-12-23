package tlc

import (
	"context"
	"fmt"
	"slices"
)

// A closed walk is fair iff every weak condition is met (disabled or
// taken), and every strong condition enabled on the walk is taken.
// Keeping enabled separate avoids guessing a subset of SF commitments.
type fairMarks struct {
	met, enabled uint64
}

func (m fairMarks) plus(n fairMarks) fairMarks {
	return fairMarks{m.met | n.met, m.enabled | n.enabled}
}

func (m fairMarks) accepts(weak uint64) bool {
	return (weak|m.enabled)&^m.met == 0
}

type fairCondition struct {
	enabled, taken *LiveExprNode
}

type fairness struct {
	weak       uint64
	conditions []fairCondition
}

func (f *fairness) add(a *OpApplNode, c *Context) error {
	if len(f.conditions) >= 64 {
		return fmt.Errorf("refinement undetermined: more than 64 fairness conditions on one side at %s", semanticNodeLocationString(a))
	}
	if GetOpCode(a.Operator.Name) == OpcodeWF {
		f.weak |= 1 << len(f.conditions)
	}
	sub, body := a.Args[0], a.Args[1]
	f.conditions = append(f.conditions, fairCondition{
		newLiveStateEnabled(body, c, sub, false),
		newLiveAction(body, c, sub, false),
	})
	return nil
}

// ENABLED uses a fresh functional successor and a branched context. In
// particular primed INSTANCE variables are free even for constant mappings.
// Only the action leaf sees the actual (possibly extended) successor.
func (f *fairness) marks(t *Tool, from, to *TLCStateMut) (fairMarks, error) {
	var m fairMarks
	for i, cond := range f.conditions {
		bit := uint64(1) << i
		enabled, err := cond.enabled.Eval(t, from, nil)
		if err != nil {
			return m, err
		}
		if f.weak&bit != 0 {
			if !enabled {
				m.met |= bit
			}
		} else if enabled {
			m.enabled |= bit
		}
		taken, err := cond.taken.Eval(t, from, to)
		if err != nil {
			return m, err
		}
		if taken {
			m.met |= bit
		}
	}
	return m, nil
}

type fairArc struct {
	dst   int
	marks fairMarks
	step  refinementEdge
}

type fairGraph [][]fairArc

// Tarjan's algorithm. Components include singletons without a self-loop.
func (g fairGraph) components(ctx context.Context) ([][]int, error) {
	var stack []int
	var groups [][]int
	index, low := make([]int, len(g)), make([]int, len(g))
	on := make([]bool, len(g))
	count := 0
	var visit func(int) error
	visit = func(v int) error {
		if err := ctx.Err(); err != nil {
			return err
		}
		count++
		index[v], low[v], on[v] = count, count, true
		stack = append(stack, v)
		for _, e := range g[v] {
			w := e.dst
			if index[w] == 0 {
				if err := visit(w); err != nil {
					return err
				}
				low[v] = min(low[v], low[w])
			} else if on[w] {
				low[v] = min(low[v], index[w])
			}
		}
		if low[v] == index[v] {
			var group []int
			for {
				w := stack[len(stack)-1]
				stack = stack[:len(stack)-1]
				on[w] = false
				group = append(group, w)
				if w == v {
					break
				}
			}
			groups = append(groups, group)
		}
		return nil
	}
	for v := range g {
		if index[v] == 0 {
			if err := visit(v); err != nil {
				return nil, err
			}
		}
	}
	return groups, nil
}

// All starting vertices are reachable by construction. If a strong
// condition is enabled but never taken inside an SCC, a fair suffix must
// eventually avoid every edge enabling it. Remove just those edges and
// recompute SCCs. Conversely, a strongly connected set can visit any
// finite list of internal edges in one closed walk.
func (g fairGraph) accepting(ctx context.Context, weak uint64) (fairGraph, int, error) {
	for {
		groups, err := g.components(ctx)
		if err != nil {
			return nil, 0, err
		}
		id := make([]int, len(g))
		for i, group := range groups {
			for _, v := range group {
				id[v] = i
			}
		}
		next := make(fairGraph, len(g))
		retry := false
		for i, group := range groups {
			var m fairMarks
			anyEdge := false
			for _, v := range group {
				for _, e := range g[v] {
					if id[e.dst] == i {
						anyEdge = true
						m = m.plus(e.marks)
					}
				}
			}
			if !anyEdge || weak&^m.met != 0 {
				continue
			}
			remove := m.enabled &^ m.met
			for _, v := range group {
				for _, e := range g[v] {
					if id[e.dst] == i && e.marks.enabled&remove == 0 {
						next[v] = append(next[v], e)
					}
				}
			}
			if remove == 0 {
				return next, group[0], nil
			}
			retry = true
		}
		if !retry {
			return nil, 0, nil
		}
		g = next
	}
}

// Build a certificate in the surviving SCC. Each round heads to an edge
// meeting one outstanding obligation, then returns to the start at the end.
func (g fairGraph) cycle(start int, weak uint64) []refinementEdge {
	var path []refinementEdge
	var m fairMarks
	at := start
	for {
		need := (weak | m.enabled) &^ m.met
		if len(path) > 0 && need == 0 && at == start {
			return path
		}
		parent := map[int]int{at: at}
		incoming := make(map[int]fairArc)
		queue := []int{at}
	search:
		for len(queue) > 0 {
			v := queue[0]
			queue = queue[1:]
			for _, e := range g[v] {
				if (need == 0 && e.dst == start) || e.marks.met&need != 0 {
					segment := []fairArc{e}
					for v != at {
						segment = append(segment, incoming[v])
						v = parent[v]
					}
					slices.Reverse(segment)
					for _, edge := range segment {
						path = append(path, edge.step)
						m = m.plus(edge.marks)
					}
					at = e.dst
					break search
				}
				if _, ok := parent[e.dst]; !ok {
					parent[e.dst], incoming[e.dst] = v, e
					queue = append(queue, e.dst)
				}
			}
		}
	}
}

// An empty witness set is absorbing. Only on encountering one do we need
// to examine implementation fairness for a safety-only property. A fair
// continuation can start its loop anywhere reachable from this prefix.
func (g *refinementGraph) fairContinuation(t *Tool, bad *refinementPrefix) (*refinementPrefix, error) {
	if len(g.implementation.conditions) == 0 {
		bad.loop = []refinementEdge{{to: bad.to}}
		return bad, nil
	}
	if g.noFairSuffix[bad.to] {
		return nil, nil
	}
	queue := []*refinementPrefix{bad}
	index := map[uint64]int{bad.to: 0}
	var graph fairGraph
	for i := 0; i < len(queue); i++ {
		if err := g.ctx.Err(); err != nil {
			return nil, err
		}
		p := queue[i]
		var arcs []fairArc
		edges := g.edges[p.to]
		for j := -1; j < len(edges); j++ {
			e := refinementEdge{to: p.to}
			if j >= 0 {
				e = edges[j]
			}
			dst, ok := index[e.to]
			if !ok {
				dst = len(queue)
				index[e.to] = dst
				queue = append(queue, &refinementPrefix{parent: p, refinementEdge: e})
			}
			m, err := g.implementation.marks(t, g.states[p.to], g.states[e.to])
			if err != nil {
				return nil, err
			}
			arcs = append(arcs, fairArc{dst, m, e})
		}
		graph = append(graph, arcs)
	}
	scc, start, err := graph.accepting(g.ctx, g.implementation.weak)
	if err != nil {
		return nil, err
	}
	if scc != nil {
		p := queue[start]
		p.loop = scc.cycle(start, g.implementation.weak)
		return p, nil
	}
	if g.constrained {
		return bad, nil
	}
	if g.noFairSuffix == nil {
		g.noFairSuffix = make(map[uint64]bool)
	}
	for fp := range index {
		g.noFairSuffix[fp] = true
	}
	return nil, nil
}
