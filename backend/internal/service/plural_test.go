package service

import "testing"

func TestPlural_ConcordaComAContagem(t *testing.T) {
	casos := []struct {
		n    int
		quer string
	}{{0, "0 lançamentos"}, {1, "1 lançamento"}, {2, "2 lançamentos"}}
	for _, c := range casos {
		if got := Plural(c.n, "lançamento", "lançamentos"); got != c.quer {
			t.Errorf("Plural(%d) = %q, quer %q", c.n, got, c.quer)
		}
	}
}
