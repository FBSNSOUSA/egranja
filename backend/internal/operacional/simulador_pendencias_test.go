package operacional

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// O custo total fecha com as parcelas e premissas em branco viram aviso.
func TestSimular_CustoDetalhadoEPendencias(t *testing.T) {
	p := Premissas{
		AvesAlojadas: 25000, IdadeAbateDias: 42, PesoFinalG: 2800, CA: 1.6,
		MortalidadePct: 2, CustosFixos: 1000, CustosLancados: 2850.4,
		Remuneracao: Regra{Tipo: "por_kg"},
	}
	r, err := Simular(p)
	require.NoError(t, err)
	assert.Equal(t, 1000.0, r.CustosPrevistos)
	assert.Equal(t, 2850.4, r.CustosLancados)
	assert.InDelta(t, r.CustoRacao+r.CustosPrevistos+r.CustosLancados, r.CustoTotal, 0.01)
	assert.Len(t, r.Pendencias, 2)

	p.PrecoRacaoKg = 1.8
	p.Remuneracao.ValorPorKg = 0.9
	r, err = Simular(p)
	require.NoError(t, err)
	assert.Empty(t, r.Pendencias)
}
