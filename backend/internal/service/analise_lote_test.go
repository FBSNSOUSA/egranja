package service

import (
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/benchmark"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func pesoPad(idade int) float64 { return *benchmark.GetPesoPadrao("Cobb 500", idade) }

func TestPreverPeso_SemPesagem(t *testing.T) {
	_, err := PreverPeso("Cobb 500", nil, 42)
	assert.ErrorIs(t, err, ErrDadosInsuficientes)
	_, err = PreverPeso("Cobb 500", []PontoPeso{{Idade: 0, PesoG: 42}}, 42)
	assert.ErrorIs(t, err, ErrDadosInsuficientes, "idade 0 nao conta")
}

// Lote 10% acima do padrao em todas as pesagens: o ajuste devolve 1,10 e a
// previsao no abate e o padrao do dia 42 x 1,10 (tolerancia de arredondamento).
func TestPreverPeso_LoteAcimaDoPadrao(t *testing.T) {
	var ps []PontoPeso
	for _, i := range []int{14, 21, 28} {
		ps = append(ps, PontoPeso{Idade: i, PesoG: pesoPad(i) * 1.10})
	}
	r, err := PreverPeso("Cobb 500", ps, 42)
	require.NoError(t, err)
	assert.InDelta(t, 1.10, r.FatorAjuste, 0.002)
	assert.InDelta(t, pesoPad(42)*1.10, r.PesoPrevistoG, 2)
	assert.InDelta(t, 10.0, *r.DesvioPadraoPct, 0.2)
	assert.Equal(t, 3, r.PesagensUsadas)
	assert.Equal(t, 28, r.UltimaIdade)
	assert.Less(t, r.BandaMinG, r.PesoPrevistoG)
	assert.Greater(t, r.BandaMaxG, r.PesoPrevistoG)
	// 14 dias ate o alvo: sem recencia, so pontos + dispersao nula.
	assert.Equal(t, ConfiancaMedia, r.Confianca)
	assert.Equal(t, 28-14+1+14, len(r.Curva)) // idade 14 ate 42
	assert.True(t, r.Curva[0].Observado)
}

func TestPreverPeso_UmaPesagemRecenteTemConfiancaBaixaOuMedia(t *testing.T) {
	r, err := PreverPeso("Cobb 500", []PontoPeso{{Idade: 40, PesoG: pesoPad(40) * 0.95}}, 42)
	require.NoError(t, err)
	assert.InDelta(t, 0.95, r.FatorAjuste, 0.001)
	assert.NotEqual(t, ConfiancaAlta, r.Confianca)
}

func TestPreverPeso_MuitosPontosRecentesTemConfiancaAlta(t *testing.T) {
	var ps []PontoPeso
	for _, i := range []int{7, 14, 21, 28, 35, 40} {
		ps = append(ps, PontoPeso{Idade: i, PesoG: pesoPad(i) * 1.02})
	}
	r, err := PreverPeso("Cobb 500", ps, 42)
	require.NoError(t, err)
	assert.Equal(t, ConfiancaAlta, r.Confianca)
	assert.GreaterOrEqual(t, r.ConfiancaPct, 70)
}

func TestPreverPeso_TendenciaDeQueda(t *testing.T) {
	// A razao cai de 1,05 para 0,95: o ajuste projeta abaixo de 0,95 no dia 42.
	ps := []PontoPeso{
		{Idade: 14, PesoG: pesoPad(14) * 1.05},
		{Idade: 21, PesoG: pesoPad(21) * 1.00},
		{Idade: 28, PesoG: pesoPad(28) * 0.95},
	}
	r, err := PreverPeso("Cobb 500", ps, 42)
	require.NoError(t, err)
	assert.Less(t, r.FatorAjuste, 0.95)
	assert.GreaterOrEqual(t, r.FatorAjuste, 0.4)
	assert.Less(t, r.PesoPrevistoG, pesoPad(42)*0.95)
}

func TestPreverPeso_DispersaoAlargaABanda(t *testing.T) {
	estavel := []PontoPeso{{Idade: 14, PesoG: pesoPad(14)}, {Idade: 21, PesoG: pesoPad(21)}, {Idade: 28, PesoG: pesoPad(28)}}
	ruidoso := []PontoPeso{{Idade: 14, PesoG: pesoPad(14) * 1.15}, {Idade: 21, PesoG: pesoPad(21) * 0.85}, {Idade: 28, PesoG: pesoPad(28) * 1.15}}
	a, err := PreverPeso("Cobb 500", estavel, 35)
	require.NoError(t, err)
	b, err := PreverPeso("Cobb 500", ruidoso, 35)
	require.NoError(t, err)
	assert.Greater(t, b.BandaMaxG-b.BandaMinG, a.BandaMaxG-a.BandaMinG)
}

func TestPreverPeso_PesagensDoMesmoDiaSaoAgrupadas(t *testing.T) {
	ps := []PontoPeso{{Idade: 21, PesoG: pesoPad(21) * 1.2, Peso: 50}, {Idade: 21, PesoG: pesoPad(21) * 1.0, Peso: 50}}
	r, err := PreverPeso("Cobb 500", ps, 28)
	require.NoError(t, err)
	assert.Equal(t, 1, r.PesagensUsadas)
	assert.InDelta(t, 1.10, r.FatorAjuste, 0.001)
}

// ── Anomalias ───────────────────────────────────────────────────────────

func dv(d int, v float64) DiaValor { return DiaValor{Data: dia(d), Valor: v} }

func lote20() DadosLote {
	d := loteBase()
	d.Hoje = dia(20)
	return d
}

func TestAnomalias_SemDados(t *testing.T) {
	assert.Empty(t, DetectarAnomalias(lote20()))
}

func TestAnomalias_QuedaDeAgua(t *testing.T) {
	d := lote20()
	d.Agua = []DiaValor{dv(16, 3000), dv(17, 3100), dv(18, 3200), dv(19, 3300), dv(20, 2400)}
	got := DetectarAnomalias(d)
	require.Len(t, got, 1)
	assert.Equal(t, AnomaliaAguaQueda, got[0].Tipo)
	// base = media(3100,3200,3300)=3200; queda 25% -> atencao
	assert.Equal(t, SeveridadeAtencao, got[0].Severidade)
	assert.InDelta(t, -25.0, got[0].VariacaoPct, 0.1)
	assert.InDelta(t, 3200, got[0].Referencia, 0.1)
}

func TestAnomalias_QuedaCriticaDeRacao(t *testing.T) {
	d := lote20()
	d.ConsumoRacao = []DiaValor{dv(17, 1000), dv(18, 1000), dv(19, 1000), dv(20, 600)}
	got := DetectarAnomalias(d)
	require.Len(t, got, 1)
	assert.Equal(t, AnomaliaRacaoQueda, got[0].Tipo)
	assert.Equal(t, SeveridadeCritica, got[0].Severidade)
}

func TestAnomalias_QuedaPequenaOuCrescimentoNaoAlerta(t *testing.T) {
	d := lote20()
	d.Agua = []DiaValor{dv(17, 3000), dv(18, 3100), dv(19, 3200), dv(20, 2900)} // -7%
	d.ConsumoRacao = []DiaValor{dv(17, 1000), dv(18, 1100), dv(19, 1200), dv(20, 1300)}
	assert.Empty(t, DetectarAnomalias(d))
}

func TestAnomalias_SemBaseSuficienteOuRegistroAntigo(t *testing.T) {
	d := lote20()
	d.Agua = []DiaValor{dv(19, 3000), dv(20, 1000)} // so 1 dia de base
	assert.Empty(t, DetectarAnomalias(d))
	d.Agua = []DiaValor{dv(10, 3000), dv(11, 3000), dv(12, 3000), dv(13, 500)} // ultimo registro ha 7 dias
	assert.Empty(t, DetectarAnomalias(d))
}

func TestAnomalias_MortalidadeCriticaAcimaDe05PorCento(t *testing.T) {
	d := lote20()
	d.Baixas = []BaixaDia{{Data: dia(19), Mortes: 10}, {Data: dia(20), Mortes: 150}} // 150/19990 = 0,75%
	got := DetectarAnomalias(d)
	require.Len(t, got, 1)
	assert.Equal(t, AnomaliaMortalidadeAlta, got[0].Tipo)
	assert.Equal(t, SeveridadeCritica, got[0].Severidade)
	assert.InDelta(t, 0.75, got[0].Valor, 0.01)
}

func TestAnomalias_MortalidadeAtencaoEMortalidadeNormal(t *testing.T) {
	d := lote20()                                      // semana 3: limite semanal aceitavel pequeno
	d.Baixas = []BaixaDia{{Data: dia(20), Mortes: 60}} // 0,30%/dia, > 2x o normal da semana
	got := DetectarAnomalias(d)
	require.Len(t, got, 1)
	assert.Equal(t, SeveridadeAtencao, got[0].Severidade)

	d.Baixas = []BaixaDia{{Data: dia(20), Mortes: 2}} // abaixo de 3 baixas
	assert.Empty(t, DetectarAnomalias(d))
}

func TestAnomalias_MortalidadeConsideraEliminacoes(t *testing.T) {
	d := lote20()
	d.Baixas = []BaixaDia{{Data: dia(20), Mortes: 20, Eliminacoes: 90}} // 0,55%
	got := DetectarAnomalias(d)
	require.Len(t, got, 1)
	assert.Equal(t, SeveridadeCritica, got[0].Severidade)
}

func TestAnomalias_IgnoraDiasFuturos(t *testing.T) {
	d := lote20()
	d.Baixas = []BaixaDia{{Data: dia(25), Mortes: 500}}
	assert.Empty(t, DetectarAnomalias(d))
}
