package operacional

import (
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Valores calculados a mao (nao reimplementam a formula: conferem o resultado).
//
// 10.000 aves, mortalidade 5% -> 9.500 aves; 2.800 g -> 26.600 kg vivos.
// CA 1,7 -> consumo 45.220 kg; a R$ 2,00/kg -> R$ 90.440,00. Outros custos R$ 10.000,00
// -> custo total R$ 100.440,00.
// GPD = 2.800 / 42 = 66,67 g/dia; viab 95%; IEP = 66,667 x 95 / (1,7 x 10) = 372,55 ("Bom").
func premissasBase() Premissas {
	return Premissas{
		AvesAlojadas: 10000, IdadeAbateDias: 42, PesoFinalG: 2800, CA: 1.7, MortalidadePct: 5,
		PrecoRacaoKg: 2, CustosFixos: 10000, Linhagem: "Cobb 500",
	}
}

func TestSimular_PorKg(t *testing.T) {
	p := premissasBase()
	p.Remuneracao = Regra{Tipo: RegraPorKg, ValorPorKg: 5}
	r, err := Simular(p)
	require.NoError(t, err)
	assert.Equal(t, 9500, r.AvesFinais)
	assert.InDelta(t, 26600, r.PesoTotalKg, 0.001)
	assert.InDelta(t, 45220, r.ConsumoRacaoKg, 0.001)
	assert.InDelta(t, 90440, r.CustoRacao, 0.001)
	assert.InDelta(t, 100440, r.CustoTotal, 0.001)
	assert.InDelta(t, 133000, r.Receita, 0.001)    // 26.600 x 5
	assert.InDelta(t, 32560, r.Resultado, 0.001)   // 133.000 - 100.440
	assert.InDelta(t, 1.22, r.MargemPorKg, 0.001)  // 32.560 / 26.600
	assert.InDelta(t, 3.43, r.MargemPorAve, 0.001) // 32.560 / 9.500
	assert.InDelta(t, 24.48, r.MargemPct, 0.001)   // 32.560 / 133.000
	assert.InDelta(t, 66.67, r.GPDG, 0.001)
	require.NotNil(t, r.IEP)
	assert.InDelta(t, 372.55, *r.IEP, 0.001)
	assert.Equal(t, "Bom", *r.ClassificacaoIEP)
	assert.Contains(t, r.Aviso, "nao e garantia")
	assert.NotNil(t, r.PesoPadraoG, "compara com a curva padrao da linhagem")
}

func TestRemunerar_Tipos(t *testing.T) {
	iep := 372.55
	in := EntradaRemuneracao{PesoKg: 26600, Aves: 9500, IEP: &iep}

	v, err := Remunerar(Regra{Tipo: RegraPorAve, ValorPorAve: 0.5}, in)
	require.NoError(t, err)
	assert.InDelta(t, 4750, v, 0.001) // 9.500 x 0,50

	v, err = Remunerar(Regra{Tipo: RegraFixa, ValorFixo: 12345.678}, in)
	require.NoError(t, err)
	assert.InDelta(t, 12345.68, v, 0.001, "arredonda em centavos")

	// por IEP: base R$ 0,40/kg em IEP 300, mais R$ 0,002/kg por ponto acima:
	// (0,40 + (372,55 - 300) x 0,002) = 0,5451 /kg x 26.600 = 14.499,66
	v, err = Remunerar(Regra{Tipo: RegraPorIEP, ValorPorKg: 0.4, IEPBase: 300, ValorPorPontoIEP: 0.002}, in)
	require.NoError(t, err)
	assert.InDelta(t, 14499.66, v, 0.01)

	// abaixo da base o valor por kg cai, mas nunca fica negativo.
	baixo := 100.0
	v, err = Remunerar(Regra{Tipo: RegraPorIEP, ValorPorKg: 0.1, IEPBase: 300, ValorPorPontoIEP: 0.01}, EntradaRemuneracao{PesoKg: 1000, Aves: 1, IEP: &baixo})
	require.NoError(t, err)
	assert.Equal(t, 0.0, v)

	_, err = Remunerar(Regra{Tipo: RegraPorIEP}, EntradaRemuneracao{PesoKg: 1})
	assert.Error(t, err, "por_iep sem IEP")
	_, err = Remunerar(Regra{Tipo: "invalida"}, in)
	assert.Error(t, err)
}

func TestSimular_SemRegraEValidacoes(t *testing.T) {
	r, err := Simular(premissasBase())
	require.NoError(t, err)
	assert.True(t, r.SemRegra)
	assert.Equal(t, 0.0, r.Receita)
	assert.InDelta(t, -100440, r.Resultado, 0.001)

	for nome, mut := range map[string]func(*Premissas){
		"sem aves":           func(p *Premissas) { p.AvesAlojadas = 0 },
		"peso zero":          func(p *Premissas) { p.PesoFinalG = 0 },
		"ca zero":            func(p *Premissas) { p.CA = 0 },
		"mortalidade 100":    func(p *Premissas) { p.MortalidadePct = 100 },
		"idade acima de 70":  func(p *Premissas) { p.IdadeAbateDias = 71 },
		"regra desconhecida": func(p *Premissas) { p.Remuneracao.Tipo = "xyz" },
	} {
		p := premissasBase()
		mut(&p)
		_, err := Simular(p)
		assert.Error(t, err, nome)
	}
}

func TestAbaterEmDias(t *testing.T) {
	gpd := 70.0
	peso := 2000.0
	idadePes := 35
	ind := &dto.LoteIndicadoresResponse{DiasDeVida: 35, UltimoPesoMedio: &peso, IdadePesagem: &idadePes, GPD: &gpd}
	base := premissasBase()
	out, err := AbaterEmDias(base, ind, 7)
	require.NoError(t, err)
	assert.Equal(t, 42, out.IdadeAbateDias)
	assert.InDelta(t, 2490, out.PesoFinalG, 0.001) // 2.000 + 70 x 7
	// A CA acompanha a curva padrao da linhagem entre 35 e 42 dias.
	assert.Greater(t, out.CA, base.CA)

	_, err = AbaterEmDias(base, ind, 40)
	assert.Error(t, err, "75 dias: fora do limite")
	_, err = AbaterEmDias(base, &dto.LoteIndicadoresResponse{DiasDeVida: 10}, 3)
	assert.Error(t, err, "sem pesagem")
}

func TestPremissasDoLote(t *testing.T) {
	ica := 1.65
	proj := &dto.ProjecaoPesoDTO{PesoEstimadoG: 2750, GPDG: 66}
	ind := &dto.LoteIndicadoresResponse{MortalidadePct: 3.456, ICA: &ica, ProjecaoPeso: proj}
	lin := "Cobb 500"
	l := &model.Lote{Quantidade: 12000, Linhagem: &lin}
	l.DataAlojamento = dia("2026-10-01")
	l.DataPrevistaAbate = dia("2026-11-12")
	p := PremissasDoLote(l, ind, 800)
	assert.Equal(t, 12000, p.AvesAlojadas)
	assert.Equal(t, 42, p.IdadeAbateDias)
	assert.Equal(t, 2750.0, p.PesoFinalG)
	assert.Equal(t, 1.65, p.CA)
	assert.Equal(t, 3.46, p.MortalidadePct)
	assert.Equal(t, 800.0, p.CustosLancados)
	assert.Equal(t, "lote", p.Origem.Base)
}
