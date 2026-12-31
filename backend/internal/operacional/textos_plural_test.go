package operacional

import "testing"

func TestTextos_MilharEPlural(t *testing.T) {
	casos := map[string]string{
		avesBr(1):                           "1 ave",
		avesBr(25000):                       "25.000 aves",
		naoCouberam(1, "vacina", "vacinas"): "+ 1 vacina no Granjex que não coube nesta página.",
		naoCouberam(3, "orientação", "orientações"): "+ 3 orientações no Granjex que não couberam nesta página.",
		pontosAtrasados(1, "Aviário 1"):             "1 ponto de isca, armadilha ou cascudinho do galpão Aviário 1 está com a inspeção atrasada.",
	}
	for got, quer := range casos {
		if got != quer {
			t.Errorf("texto = %q, quer %q", got, quer)
		}
	}
}
