package operacional

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
)

func dia(s string) time.Time {
	t, _ := time.Parse(layoutData, s)
	return t
}

func TestSemaforoCloro(t *testing.T) {
	// Faixa 1,0 a 3,0 ppm: margem amarela = 20% de 2,0 = 0,4.
	casos := []struct {
		ppm  float64
		want string
	}{
		{1.0, SemaforoVerde}, {2.0, SemaforoVerde}, {3.0, SemaforoVerde},
		{0.6, SemaforoAmarelo}, {3.4, SemaforoAmarelo},
		{0.59, SemaforoVermelho}, {3.41, SemaforoVermelho}, {0, SemaforoVermelho}, {8, SemaforoVermelho},
	}
	for _, c := range casos {
		assert.Equal(t, c.want, SemaforoCloro(c.ppm, 1.0, 3.0), "ppm %.2f", c.ppm)
	}
}

func TestStatusHigienizacao(t *testing.T) {
	hoje := dia("2026-12-03")
	p := func(s string) *time.Time { d := dia(s); return &d }
	assert.Equal(t, "nunca", StatusHigienizacao(nil, hoje))
	assert.Equal(t, "em_dia", StatusHigienizacao(p("2026-12-03"), hoje), "vence hoje ainda esta em dia")
	assert.Equal(t, "em_dia", StatusHigienizacao(p("2027-01-01"), hoje))
	assert.Equal(t, "atrasada", StatusHigienizacao(p("2026-12-02"), hoje))
}

func TestSituacaoPonto(t *testing.T) {
	hoje := dia("2026-12-10")
	ult := dia("2026-12-03")
	// periodicidade 7 dias: vence em 10/12; hoje e o ultimo dia.
	assert.Equal(t, SituacaoEmDia, SituacaoPonto(&ult, dia("2026-01-01"), 7, hoje))
	assert.Equal(t, SituacaoAtrasado, SituacaoPonto(&ult, dia("2026-01-01"), 7, dia("2026-12-11")))
	// sem inspecao: conta a partir da criacao do ponto.
	assert.Equal(t, SituacaoEmDia, SituacaoPonto(nil, dia("2026-12-05"), 7, hoje))
	assert.Equal(t, SituacaoAtrasado, SituacaoPonto(nil, dia("2026-11-20"), 7, hoje))
}
