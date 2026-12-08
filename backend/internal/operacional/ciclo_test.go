package operacional

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

func TestCalcularCiclo(t *testing.T) {
	saida, limp, desinf := dia("2026-12-01"), dia("2026-12-02"), dia("2026-12-03")
	base := CicloEntrada{VazioDias: 14, SaidaEm: &saida, Referencia: dia("2026-12-04")}

	c := CalcularCiclo(CicloEntrada{HaLoteAtivo: true, Referencia: dia("2026-12-04")})
	assert.Equal(t, CicloAlojado, c.Estado)
	assert.False(t, c.PodeAlojar, "com lote alojado nao se aloja outro")

	c = CalcularCiclo(CicloEntrada{VazioDias: 14, Referencia: dia("2026-12-04")})
	assert.Equal(t, CicloPronto, c.Estado, "galpao sem lote anterior")
	assert.True(t, c.PodeAlojar)

	c = CalcularCiclo(base)
	assert.Equal(t, CicloSaida, c.Estado)
	assert.False(t, c.PodeAlojar)
	assert.False(t, c.Iniciado)

	base.LimpezaEm = &limp
	c = CalcularCiclo(base)
	assert.Equal(t, CicloLimpeza, c.Estado)
	assert.True(t, c.Iniciado)

	base.DesinfeccaoEm = &desinf
	c = CalcularCiclo(base) // fim previsto: 17/12; hoje 04/12 -> 13 dias
	assert.Equal(t, CicloVazio, c.Estado)
	assert.Equal(t, 13, c.DiasRestantes)
	assert.Equal(t, "2026-12-17", *c.VazioFimPrev)
	assert.False(t, c.PodeAlojar)

	base.Referencia = dia("2026-12-17")
	c = CalcularCiclo(base)
	assert.Equal(t, CicloPronto, c.Estado, "no dia do fim o galpao esta pronto")
	assert.True(t, c.PodeAlojar)

	base.VazioDias = 0
	base.Referencia = dia("2026-12-03")
	assert.Equal(t, CicloPronto, CalcularCiclo(base).Estado, "vazio de 0 dia: pronto apos a desinfeccao")
}
