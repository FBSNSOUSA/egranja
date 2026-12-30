package service

import (
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/stretchr/testify/assert"
)

func pf(v float64) *float64 { return &v }

// D118: consumo derivado da leitura anterior do hidrometro.
func TestConsumoDerivado(t *testing.T) {
	assert.Nil(t, ConsumoDerivado(nil, 100, false), "primeira leitura")
	assert.Nil(t, ConsumoDerivado(pf(100), 5, true), "troca de hidrometro")
	assert.Nil(t, ConsumoDerivado(pf(100), 99, false), "leitura menor nao vira consumo negativo")
	assert.InDelta(t, 4250, *ConsumoDerivado(pf(1500), 1504.25, false), 0.001)
	assert.InDelta(t, 0, *ConsumoDerivado(pf(10), 10, false), 0.001)
}

// D123: faixa de conforto da ficha (30-32 °C no alojamento, 20-24 °C aos 30 dias).
func TestFaixaConforto(t *testing.T) {
	cases := []struct {
		idade    int
		min, max float64
	}{{-1, 30, 32}, {0, 30, 32}, {15, 25, 28}, {30, 20, 24}, {56, 20, 24}}
	for _, c := range cases {
		mn, mx := FaixaConforto(c.idade)
		assert.InDelta(t, c.min, mn, 0.01, "idade %d", c.idade)
		assert.InDelta(t, c.max, mx, 0.01, "idade %d", c.idade)
	}
	assert.Equal(t, "acima", DesvioAmbiente(30, pf(19), pf(25)), "acima ganha")
	assert.Equal(t, "abaixo", DesvioAmbiente(30, pf(19), pf(23)))
	assert.Equal(t, "", DesvioAmbiente(30, pf(20), pf(24)))
	assert.Equal(t, "", DesvioAmbiente(30, nil, nil))
	assert.Equal(t, "alta", DesvioUmidade(nil, pf(71)))
	assert.Equal(t, "baixa", DesvioUmidade(pf(45), pf(60)))
}

// D124: sugestoes por desvio, na ordem dos equipamentos da ficha.
func TestSugerirAcoes(t *testing.T) {
	assert.Equal(t, []string{"exaustor", "nebulizador", "ventilador", "cortina"}, SugerirAcoes("acima", ""))
	assert.Equal(t, []string{"cortina", "aquecedor"}, SugerirAcoes("abaixo", ""))
	assert.Equal(t, []string{"exaustor", "cortina", "aquecedor"}, SugerirAcoes("abaixo", "alta"))
	assert.Equal(t, []string{"nebulizador"}, SugerirAcoes("", "baixa"))
	assert.Equal(t, []string{"cortina", "aquecedor"}, SugerirAcoes("abaixo", "baixa"), "no frio nao nebuliza")
	assert.Empty(t, SugerirAcoes("", ""))
}

// D121: liberacao da carencia e validade vencida.
func TestMedicamentoLiberacaoEValidade(t *testing.T) {
	d := func(s string) time.Time { t, _ := time.Parse("2006-01-02", s); return t }
	car := 5
	fim := d("2026-12-10")
	m := model.Medicamento{DataInicio: d("2026-12-05"), DataFim: &fim, PeriodoCarenciaDias: &car}
	assert.Equal(t, "2026-12-15", m.LiberacaoEm().Format("2006-01-02"))
	assert.False(t, m.ValidadeVencida())
	val := d("2026-12-09")
	m.Validade = &val
	assert.True(t, m.ValidadeVencida(), "venceu antes do ultimo dia")
	val2 := d("2026-12-10")
	m.Validade = &val2
	assert.False(t, m.ValidadeVencida(), "vence no ultimo dia: ainda valido")
	m.DataFim = nil
	assert.Nil(t, m.LiberacaoEm(), "em tratamento")
	zero := 0
	m.DataFim, m.PeriodoCarenciaDias = &fim, &zero
	assert.Nil(t, m.LiberacaoEm(), "sem carencia")
}
