package tlc

import (
	"fmt"
	"math"
	"math/bits"
	"testing"
)

// Original OffHeapIndexerParameterizedTest.roundHalfEven and data; duplicate
// rows are retained, and all five inherited methods run for each applicable row.
func javaOffHeapIndexerRows() []struct {
	positions int64
	fpBits    int
} {
	rows := make([]struct {
		positions int64
		fpBits    int
	}, 0, 21762)
	const multiple int64 = 8 * 1024 * 1024 * 1024
	add := func(positions int64, fpBits int) {
		rows = append(rows, struct {
			positions int64
			fpBits    int
		}{positions, fpBits})
	}
	for fpBits := 1; fpBits > 0; fpBits-- {
		for i := 1; i < 32; i++ {
			for j := 2; j < 32; j++ {
				add(((int64(math.MaxInt64)>>uint(j))/multiple)*multiple+int64(i)*(1<<30), fpBits)
			}
		}
		for k := 1 << 7; k > 0; k-- {
			add(int64(k)*(1<<27), fpBits)
		}
		for posBits := 63 - fpBits; posBits > 16; posBits-- {
			add(int64(1)<<uint(posBits), fpBits)
		}
	}
	return rows
}

// Apply the Java assumptions before registering subtests so inapplicable
// inputs produce no skip events. Keep the original row numbers and construct
// a fresh indexer on every call, as the source subclasses do.
func runJavaOffHeapIndexerParameterized(t *testing.T, kind OffHeapIndexerKind) {
	t.Helper()
	for row, input := range javaOffHeapIndexerRows() {
		newIndexer := NewInfinitePrecisionOffHeapIndexer
		switch kind {
		case OffHeapIndexerBitshifting:
			if bits.OnesCount64(uint64(input.positions)) != 1 {
				continue
			}
			newIndexer = NewBitshiftingOffHeapIndexer
		case OffHeapIndexerMult1024:
			if !Mult1024IndexerIsSupported(input.positions) || bits.TrailingZeros64(uint64(input.positions)) <= input.fpBits {
				continue
			}
			newIndexer = NewMult1024OffHeapIndexer
		}
		t.Run(fmt.Sprintf("row%d/positions%d/fpBits%d", row, input.positions, input.fpBits), func(t *testing.T) {
			getIndexer := func() *OffHeapIndexer {
				return newIndexer(input.positions, input.fpBits)
			}
			t.Run("testZero", func(t *testing.T) {
				if got := getIndexer().GetIdx(0); got != 0 {
					t.Fatalf("index=%d, want0", got)
				}
			})
			t.Run("testOne", func(t *testing.T) {
				if got := getIndexer().GetIdx(1); got != 0 {
					t.Fatalf("index=%d, want0", got)
				}
			})
			t.Run("testLongMin", func(t *testing.T) {
				highFP := ^uint64(0) >> uint(input.fpBits)
				if got := getIndexer().GetIdx(highFP); got != input.positions-1 {
					t.Fatalf("index=%d, want%d", got, input.positions-1)
				}
			})
			t.Run("testLongMax", func(t *testing.T) {
				highFP := uint64(math.MaxInt64) >> uint(input.fpBits)
				if got := getIndexer().GetIdx(highFP); got != input.positions/2-1 {
					t.Fatalf("index=%d, want%d", got, input.positions/2-1)
				}
			})
			t.Run("testSome", func(t *testing.T) {
				upper := int64(math.MaxInt64) >> uint(input.fpBits)
				const n = 1 << 10
				step := upper / n
				var l int64
				for i := int64(0); i < n && i < upper; i++ {
					h := i * step
					low := getIndexer().GetIdx(uint64(l))
					high := getIndexer().GetIdx(uint64(h))
					if low > high {
						t.Fatalf("index(%d)=%d > index(%d)=%d", l, low, h, high)
					}
					l = h
				}
			})
		})
	}
}

// Original OffHeapInfPrecisionIndexerParameterizedTest: five inherited methods.
func TestJavaOffHeapInfPrecisionIndexerParameterized(t *testing.T) {
	runJavaOffHeapIndexerParameterized(t, OffHeapIndexerInfinitePrecision)
}

// Original OffHeapMult1024IndexerParameterizedTest: five inherited methods.
func TestJavaOffHeapMult1024IndexerParameterized(t *testing.T) {
	runJavaOffHeapIndexerParameterized(t, OffHeapIndexerMult1024)
}

// Original OffHeapBitshiftingIndexerParameterizedTest: five inherited methods.
func TestJavaOffHeapBitshiftingIndexerParameterized(t *testing.T) {
	runJavaOffHeapIndexerParameterized(t, OffHeapIndexerBitshifting)
}
