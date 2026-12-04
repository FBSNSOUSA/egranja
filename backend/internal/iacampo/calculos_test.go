package iacampo

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

var t0 = time.Date(2026, 11, 1, 8, 0, 0, 0, time.UTC)

func dia(n int) time.Time { return t0.Add(time.Duration(n) * 24 * time.Hour) }

func TestCalibrar_SemPares(t *testing.T) {
	c := Calibrar(nil)
	assert.Equal(t, 1.0, c.Fator)
	assert.Zero(t, c.NPares)
	assert.Nil(t, c.MAPEPct)
	assert.Nil(t, c.MAPEBrutoPct)
}

func TestCalibrar_UmParTemSoMAPEBruto(t *testing.T) {
	c := Calibrar([]ParPeso{{Quando: dia(0), BrutoG: 1000, RealG: 1100}})
	assert.InDelta(t, 1.1, c.Fator, 1e-9)
	require.NotNil(t, c.MAPEBrutoPct)
	assert.InDelta(t, 9.09, *c.MAPEBrutoPct, 0.01)
	assert.Nil(t, c.MAPEPct, "com 1 par nao ha estimativa fora da amostra")
}

func TestCalibrar_ViesConstanteZeraOMAPEForaDaAmostra(t *testing.T) {
	pares := []ParPeso{ // fora de ordem de proposito
		{Quando: dia(14), BrutoG: 1200, RealG: 1440},
		{Quando: dia(0), BrutoG: 1000, RealG: 1200},
		{Quando: dia(7), BrutoG: 1100, RealG: 1320},
	}
	c := Calibrar(pares)
	assert.InDelta(t, 1.2, c.Fator, 1e-9)
	assert.Equal(t, 3, c.NPares)
	require.NotNil(t, c.MAPEPct)
	assert.InDelta(t, 0, *c.MAPEPct, 1e-9)
	assert.InDelta(t, 16.67, *c.MAPEBrutoPct, 0.01)
}

func TestCalibrar_MAPEUsaSoParesAnteriores(t *testing.T) {
	// par 2 estimado com o fator do par 1 (1,0): erro 20%; par 3 com a
	// mediana de 1,0 e 1,25 (1,125): erro |1125-1250|/1250 = 10%.
	c := Calibrar([]ParPeso{
		{Quando: dia(0), BrutoG: 1000, RealG: 1000},
		{Quando: dia(1), BrutoG: 1000, RealG: 1250},
		{Quando: dia(2), BrutoG: 1000, RealG: 1250},
	})
	require.NotNil(t, c.MAPEPct)
	assert.InDelta(t, 15.0, *c.MAPEPct, 0.01)
	assert.InDelta(t, 1.25, c.Fator, 1e-9)
}

func TestCalibrar_FatorLimitadoEIgnoraParInvalido(t *testing.T) {
	c := Calibrar([]ParPeso{{Quando: dia(0), BrutoG: 100, RealG: 1000}, {Quando: dia(1), BrutoG: 0, RealG: 900}})
	assert.Equal(t, fatorMax, c.Fator)
	assert.Equal(t, 1, c.NPares)
}

func TestConcordanciaCama(t *testing.T) {
	mae, conc := ConcordanciaCama(nil)
	assert.Nil(t, mae)
	assert.Nil(t, conc)
	mae, conc = ConcordanciaCama([]ParCama{{Estimado: 1, Rotulo: 1}, {Estimado: 3.2, Rotulo: 2}, {Estimado: 0.4, Rotulo: 4}})
	require.NotNil(t, mae)
	assert.InDelta(t, (0+1.2+3.6)/3, *mae, 0.01)
	assert.InDelta(t, 66.7, *conc, 0.1, "2 de 3 dentro de +-1 classe")
}

func pontosBase(valor float64, n int) []Ponto {
	ps := make([]Ponto, n)
	for i := range ps {
		ps[i] = Ponto{Em: dia(i), Valor: valor + float64(i%2)}
	}
	return ps
}

func TestTendencia_SemDadosENormal(t *testing.T) {
	assert.Equal(t, EstadoSemDados, CalcularTendencia(nil).Estado)
	tt := CalcularTendencia(append(pontosBase(20, 6), Ponto{Em: dia(9), Valor: 22}, Ponto{Em: dia(10), Valor: 21}))
	assert.Equal(t, EstadoNormal, tt.Estado)
	require.NotNil(t, tt.LinhaBase)
	assert.InDelta(t, 20.5, *tt.LinhaBase, 0.01)
	assert.Equal(t, DesvioMinimo, *tt.Desvio)
}

func TestTendencia_DuasLeiturasAltasAlertam(t *testing.T) {
	ps := append(pontosBase(20, 6), Ponto{Em: dia(9), Valor: 45}, Ponto{Em: dia(10), Valor: 50})
	tt := CalcularTendencia(ps)
	assert.Equal(t, EstadoAtencao, tt.Estado)
	assert.InDelta(t, (50-20.5)/5, *tt.ZUltimo, 0.01)
	assert.NotEmpty(t, tt.Motivo)
}

func TestTendencia_UmaLeituraAltaNaoAlerta(t *testing.T) {
	ps := append(pontosBase(20, 6), Ponto{Em: dia(9), Valor: 21}, Ponto{Em: dia(10), Valor: 50})
	tt := CalcularTendencia(ps)
	// inclinacao: +29 em 1 dia (>= 15) e 29,5 acima da base -> alerta por subida rapida
	assert.Equal(t, EstadoAtencao, tt.Estado)
	assert.Contains(t, tt.Motivo, "subida")
	ps = append(pontosBase(20, 6), Ponto{Em: dia(9), Valor: 25}, Ponto{Em: dia(10), Valor: 31})
	assert.Equal(t, EstadoNormal, CalcularTendencia(ps).Estado, "z do penultimo < 2 e subida de 6/dia")
}

func TestTendencia_SemLinhaBaseSoInclinacao(t *testing.T) {
	tt := CalcularTendencia([]Ponto{{Em: dia(0), Valor: 10}, {Em: dia(1), Valor: 30}})
	assert.Equal(t, EstadoNormal, tt.Estado, "sem linha de base nao alerta")
	require.NotNil(t, tt.Inclinacao48h)
	assert.InDelta(t, 20, *tt.Inclinacao48h, 0.01)
	assert.Nil(t, tt.LinhaBase)
}

func TestChaveDedupPorJanela(t *testing.T) {
	g := [16]byte{1}
	a := chaveDedup("x", g, t0)
	assert.Equal(t, a, chaveDedup("x", g, t0.Add(time.Minute)))
	assert.NotEqual(t, a, chaveDedup("x", g, t0.Add(JanelaDedup)))
}

func TestFaixaValorEValidacao(t *testing.T) {
	lo, hi, _ := faixaValor(TipoPeso)
	assert.Equal(t, 20.0, lo)
	assert.Equal(t, 6000.0, hi)
	in := NovaCaptura{}
	assert.Error(t, validarNova(&in))
	e5 := 5.0
	in = NovaCaptura{ID: [16]byte{1}, MidiaID: [16]byte{2}, Tipo: TipoCama, EscoreManual: &e5}
	assert.Error(t, validarNova(&in), "escore fora de 0-4")
	e3 := 3.0
	in = NovaCaptura{ID: [16]byte{1}, MidiaID: [16]byte{2}, Tipo: TipoPeso, EscoreManual: &e3}
	assert.Error(t, validarNova(&in), "escore manual so na cama")
	in.Tipo = TipoCama
	assert.NoError(t, validarNova(&in))
}
