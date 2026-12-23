package tlc

import (
	"context"
	"fmt"
	"slices"
)

// Only fair abstractions need the individual transitions after the
// powerset search. Share the same successors between prefixes and the
// profile phase, so TLC evaluates each extended step just once.
type refinementStep struct {
	from, to uint64 // extended source and concrete destination
}

func (r *refinement) advance(from, to *TLCStateMut, w *witnesses, allowStutter bool) error {
	if r.successors == nil {
		return r.step(from, to, w, allowStutter)
	}
	key := refinementStep{from.FingerPrint(), to.FingerPrint()}
	states, ok := r.successors[key]
	if !ok {
		var direct witnesses
		if err := r.step(from, to, &direct, allowStutter); err != nil {
			return err
		}
		// Closure is at a fixed concrete state. Stuttering stays at
		// this same witness, which already satisfies every invariant.
		if !allowStutter {
			direct.insert(from)
		}
		states = direct.states
		r.successors[key] = states
	}
	for _, s := range states {
		w.insert(s)
	}
	return nil
}

type productEdge struct {
	refinementEdge
	dst int
}

// Rows and columns are indices in the source and destination witness sets.
// For each pair of endpoints keep *separate* entries for different sets of
// enabled SF conditions. Within one entry, union all possible marks. On a
// recurrent edge the alternatives can be taken on different laps, without
// changing either endpoint or introducing another SF obligation.
type profileEnd struct {
	dst     int
	enabled uint64
}

type fairProfile []map[profileEnd]uint64

func (p fairProfile) put(src int, end profileEnd, met uint64) bool {
	if p[src] == nil {
		p[src] = make(map[profileEnd]uint64)
	}
	old, ok := p[src][end]
	if ok && met&^old == 0 {
		return false
	}
	p[src][end] = old | met
	return true
}

func (p fairProfile) then(q fairProfile) fairProfile {
	out := make(fairProfile, len(p))
	for src, row := range p {
		for mid, left := range row {
			for end, right := range q[mid.dst] {
				out.put(src, profileEnd{end.dst, mid.enabled | end.enabled}, left|right)
			}
		}
	}
	return out
}

// Close one concrete stutter under any finite number of hidden steps.
// The direct relation already includes a stutter at every witness.
func (p fairProfile) close(ctx context.Context) error {
	for src, row := range p {
		var queue []profileEnd
		for end := range row {
			queue = append(queue, end)
		}
		for len(queue) > 0 {
			if err := ctx.Err(); err != nil {
				return err
			}
			mid := queue[0]
			queue = queue[1:]
			for end, right := range p[mid.dst] {
				key := profileEnd{end.dst, mid.enabled | end.enabled}
				if p.put(src, key, row[mid]|right) {
					queue = append(queue, key)
				}
			}
		}
	}
	return nil
}

func (p fairProfile) subset(q fairProfile) bool {
	for src, row := range p {
		if len(row) > len(q[src]) {
			return false
		}
		for end, met := range row {
			if other, ok := q[src][end]; !ok || met&^other != 0 {
				return false
			}
		}
	}
	return true
}

// The profile is a loop at (s,K). Every vertex of K is possible after
// the stem. A fair run exists iff one recurrent component can meet all
// conditions while following this same loop forever.
func (p fairProfile) fair(ctx context.Context, weak uint64) (bool, error) {
	graph := make(fairGraph, len(p))
	for src, row := range p {
		for end, met := range row {
			graph[src] = append(graph[src], fairArc{dst: end.dst, marks: fairMarks{met, end.enabled}})
		}
	}
	scc, _, err := graph.accepting(ctx, weak)
	return scc != nil, err
}

func (g *refinementGraph) directProfile(r *refinement, p, q *refinementPrefix) (fairProfile, error) {
	out := make(fairProfile, len(p.w.states))
	index := make(map[uint64]int, len(q.w.states))
	for i, s := range q.w.states {
		index[s.FingerPrint()] = i
	}
	for src, from := range p.w.states {
		if err := g.ctx.Err(); err != nil {
			return nil, err
		}
		successors, ok := r.successors[refinementStep{from.FingerPrint(), q.to}]
		if !ok {
			return nil, fmt.Errorf("missing refinement transitions")
		}
		for _, to := range successors {
			dst, ok := index[to.FingerPrint()]
			if !ok {
				return nil, fmt.Errorf("inconsistent refinement successor set")
			}
			m, err := r.fair.marks(r.tool, from, to)
			if err != nil {
				return nil, err
			}
			out.put(src, profileEnd{dst, m.enabled}, m.met)
		}
	}
	return out, nil
}

func (g *refinementGraph) checkFairWitnesses(r *refinement) (*refinementPrefix, error) {
	graph := make(fairGraph, len(r.product))
	single := len(g.implementation.conditions) < 64
	for i, p := range r.product {
		if len(p.w.states) != 1 {
			single = false
		}
		for _, e := range p.out {
			if err := g.ctx.Err(); err != nil {
				return nil, err
			}
			m, err := g.implementation.marks(r.tool, g.states[p.to], g.states[e.to])
			if err != nil {
				return nil, err
			}
			graph[i] = append(graph[i], fairArc{e.dst, m, e.refinementEdge})
		}
	}
	if single {
		return g.uniqueWitnesses(r, graph)
	}

	// Each edge consumes one concrete step, then a finite block of hidden
	// steps. The previous block (or initial closure) covers steps before it.
	closure := make([]fairProfile, len(graph))
	for i, p := range r.product {
		self, err := g.directProfile(r, p, p)
		if err != nil {
			return nil, err
		}
		if err := self.close(g.ctx); err != nil {
			return nil, err
		}
		closure[i] = self
	}
	profiles := make([][]fairProfile, len(graph))
	for i, row := range graph {
		for _, e := range row {
			profile := closure[e.dst]
			if i != e.dst {
				step, err := g.directProfile(r, r.product[i], r.product[e.dst])
				if err != nil {
					return nil, err
				}
				profile = step.then(profile)
			}
			profiles[i] = append(profiles[i], profile)
		}
	}
	r.successors = nil
	return g.profileCycles(r, graph, profiles)
}

// With singleton sets the concrete prefix fixes the extended state. A
// violating suffix avoids one abstract mark forever. For SF it must also
// enable the condition infinitely often, encoded as one extra weak bit.
func (g *refinementGraph) uniqueWitnesses(r *refinement, graph fairGraph) (*refinementPrefix, error) {
	abstract := make([][]fairMarks, len(graph))
	for i, row := range graph {
		for _, e := range row {
			m, err := r.fair.marks(r.tool, r.product[i].w.states[0], r.product[e.dst].w.states[0])
			if err != nil {
				return nil, err
			}
			abstract[i] = append(abstract[i], m)
		}
	}
	for k := range r.fair.conditions {
		bit := uint64(1) << k
		var extra uint64
		if r.fair.weak&bit == 0 {
			extra = 1 << len(g.implementation.conditions)
		}
		filtered := make(fairGraph, len(graph))
		for i, row := range graph {
			for j, e := range row {
				m := abstract[i][j]
				if m.met&bit != 0 {
					continue
				}
				if m.enabled&bit != 0 {
					e.marks.met |= extra
				}
				filtered[i] = append(filtered[i], e)
			}
		}
		weak := g.implementation.weak | extra
		scc, start, err := filtered.accepting(g.ctx, weak)
		if err != nil {
			return nil, err
		}
		if scc != nil {
			bad := r.product[start]
			bad.loop, bad.liveness = scc.cycle(start, weak), true
			return bad, nil
		}
	}
	return nil, g.ctx.Err()
}

type profileWalk struct {
	parent   *profileWalk
	edge     fairArc
	concrete fairMarks
	abstract fairProfile
}

// Substitution of a harder walk preserves a counterexample under every
// common continuation: the implementation is at least as fair and the
// abstraction has fewer choices, with no additional available marks.
func (w *profileWalk) dominates(v *profileWalk) bool {
	return v.concrete.met&^w.concrete.met == 0 &&
		w.concrete.enabled&^v.concrete.enabled == 0 && w.abstract.subset(v.abstract)
}

// Any violating omega-regular behavior has an ultimately periodic
// counterexample. The powerset component is deterministic, so after a
// finite stem some whole number of periods returns to the same (s,K).
// Explore nonempty paths modulo their finite summaries. Each cycle can
// be rotated to its lowest numbered vertex.
func (g *refinementGraph) profileCycles(r *refinement, graph fairGraph, profiles [][]fairProfile) (*refinementPrefix, error) {
	groups, err := graph.components(g.ctx)
	if err != nil {
		return nil, err
	}
	id := make([]int, len(graph))
	for i, group := range groups {
		for _, v := range group {
			id[v] = i
		}
	}
	for start, p := range r.product {
		seen := make(map[int][]*profileWalk)
		queue := []*profileWalk{{edge: fairArc{dst: start}}}
		for len(queue) > 0 {
			if err := g.ctx.Err(); err != nil {
				return nil, err
			}
			w := queue[0]
			queue = queue[1:]
			src := w.edge.dst
		edges:
			for i, e := range graph[src] {
				if e.dst < start || id[e.dst] != id[start] {
					continue
				}
				profile := profiles[src][i]
				if w.abstract != nil {
					profile = w.abstract.then(profile)
				}
				v := &profileWalk{w, e, w.concrete.plus(e.marks), profile}
				for _, old := range seen[e.dst] {
					if old.dominates(v) {
						continue edges
					}
				}
				if e.dst == start && v.concrete.accepts(g.implementation.weak) {
					ok, err := profile.fair(g.ctx, r.fair.weak)
					if err != nil {
						return nil, err
					}
					if !ok {
						for cur := v; cur.parent != nil; cur = cur.parent {
							p.loop = append(p.loop, cur.edge.step)
						}
						slices.Reverse(p.loop)
						p.liveness = true
						return p, nil
					}
				}
				seen[e.dst] = append(slices.DeleteFunc(seen[e.dst], v.dominates), v)
				queue = append(queue, v)
			}
		}
	}
	return nil, g.ctx.Err()
}
