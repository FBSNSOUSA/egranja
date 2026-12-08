package service

import (
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Testes dos indicadores com os casos A-H do diagnostico de dominio
// (docs/refatoracao/diagnostico/diag-dominio-requisitos.md, secao 3).
// Todos chamam o codigo de producao (CalcularIndices, CalcularFechamento,
// EstatisticaPesagem...) e comparam com valores calculados a mao
// (calculadora/python), nunca com a formula reimplementada no teste.
//
// Premissas comuns: Cobb 500 misto, peso inicial 42 g, 20.000 aves.

var aloj = time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)

func dia(n int) time.Time { return aloj.AddDate(0, 0, n) }

func loteBase() DadosLote {
	return DadosLote{
		DataAlojamento: aloj, DataPrevistaAbate: dia(42), Quantidade: 20000,
		PesoInicialG: 42, Linhagem: "Cobb 500", Sexo: "Misto",
	}
}

func pesagem(d int, pm float64) PesagemDado {
	return PesagemDado{Data: dia(d), CriadaEm: dia(d).Add(10 * time.Hour), PesoMedioG: pm, Quantidade: 50, Metodo: model.PesagemGrupo}
}

// Caso A: fechamento "padrao" aos 42 d. 800 mortes (vivas 19.200), PM 2.857 g,
// consumo 85.056 kg (4,430 kg/ave viva).
//
//	Viab = 19.200/20.000 = 96,00%   GPD = 2815/42 = 67,02 -> 67,0
//	CA = 85.056 / (2,857 x 19.200) = 1,5506 -> 1,551 (o codigo antigo dava 1,574)
//	IEA = 0,645   IEP = 67,024 x 96 / 15,506 = 414,96 -> 415,0 (antigo: 408,9)
func TestCasoA_Fechamento42Dias(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(42)
	d.Baixas = []BaixaDia{{Data: dia(10), Mortes: 800}}
	d.ConsumoRacao = []DiaValor{{Data: dia(20), Valor: 40000}, {Data: dia(42), Valor: 45056}}
	d.Pesagens = []PesagemDado{pesagem(42, 2857)}

	r := CalcularIndices(d)
	assert.Equal(t, 42, r.DiasDeVida)
	assert.Equal(t, 19200, r.AvesVivas)
	assert.Equal(t, 96.0, r.Viabilidade)
	assert.Equal(t, 4.0, r.MortalidadePct)
	require.NotNil(t, r.GPD)
	assert.Equal(t, 67.0, *r.GPD)
	require.NotNil(t, r.ICA)
	assert.Equal(t, 1.551, *r.ICA)
	assert.Equal(t, 0.645, *r.IEA)
	require.NotNil(t, r.IEP)
	assert.Equal(t, 415.0, *r.IEP)
	assert.Equal(t, "Excelente", *r.ClassificacaoIEP)
	assert.Equal(t, 2857.0, *r.PesoPadraoG)
	assert.Equal(t, 0.0, *r.DesvioPesoPct)
}

// Caso B: 7 dias, padrao exato. PM 202 g, consumo 0,180 kg/ave (3.600 kg).
// CA = 3.600 / (0,202 x 20.000) = 0,891 (= tabela 5.2; o codigo antigo dava 1,125).
func TestCasoB_SeteDias(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(7)
	d.ConsumoRacao = []DiaValor{{Data: dia(3), Valor: 1000}, {Data: dia(7), Valor: 2600}}
	d.Pesagens = []PesagemDado{pesagem(7, 202)}

	r := CalcularIndices(d)
	require.NotNil(t, r.ICA)
	assert.Equal(t, 0.891, *r.ICA)
	assert.Equal(t, 22.9, *r.GPD) // 160/7 = 22,857
	assert.Equal(t, 0.0, *r.DesvioPesoPct)
	assert.Equal(t, 256.5, *r.IEP) // 22,857 x 100 / 8,911 = 256,51
	assert.Equal(t, "Ruim", *r.ClassificacaoIEP)
}

// Caso C: pesagem defasada. Ultima pesagem no dia 35 = 2.348 g (padrao exato),
// hoje e o dia 41. Consumo ate o dia 35 = 3,448 kg x 19.200 = 66.201,6 kg; dos
// dias 36 a 41 mais 16.160,64 kg. Viabilidade 96%.
//
//	GPD = 2306/35 = 65,886 -> 65,9 (antigo: 56,2)   desvio = 0,0% (antigo: -15,7%)
//	CA = 66.201,6 / (2,348 x 19.200) = 1,4685 -> 1,468 (antigo: 1,860)
//	IEP = 65,886 x 96 / 14,685 = 430,72 -> 430,7 Excelente (antigo: 290,3 Regular)
func TestCasoC_PesagemDefasada(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(41)
	d.Baixas = []BaixaDia{{Data: dia(10), Mortes: 800}}
	d.ConsumoRacao = []DiaValor{{Data: dia(20), Valor: 30000}, {Data: dia(35), Valor: 36201.6}}
	for k := 36; k <= 41; k++ {
		d.ConsumoRacao = append(d.ConsumoRacao, DiaValor{Data: dia(k), Valor: 16160.64 / 6})
	}
	d.Pesagens = []PesagemDado{pesagem(35, 2348)}

	r := CalcularIndices(d)
	assert.Equal(t, 41, r.DiasDeVida)
	assert.Equal(t, 35, *r.IdadePesagem)
	assert.Equal(t, 6, *r.DiasDesdePesagem)
	assert.Equal(t, 65.9, *r.GPD)
	assert.Equal(t, 2348.0, *r.PesoPadraoG)
	assert.Equal(t, 0.0, *r.DesvioPesoPct)
	assert.Equal(t, 1.468, *r.ICA)
	assert.Equal(t, 430.7, *r.IEP)
	assert.Equal(t, "Excelente", *r.ClassificacaoIEP)
	assert.Equal(t, 66201.6, *r.ConsumoAtePesagemKg)

	// O alerta de peso nao pode disparar (DOM-002).
	al := AvaliarAlertas(EntradaAlertas{Dados: d, Indicadores: r, AgoraLocal: dia(41).Add(10 * time.Hour)})
	for _, a := range al {
		assert.NotContains(t, []string{AlertaPesoAbaixo, AlertaPesoMuitoAbaixo}, a.Tipo)
	}

	// Projecao com curva: pesou exatamente o padrao do dia 35, entao segue a curva ate o padrao do abate (2857 g).
	require.NotNil(t, r.ProjecaoPeso)
	assert.Equal(t, 2857.0, r.ProjecaoPeso.PesoEstimadoG)
	assert.Equal(t, 1, r.ProjecaoPeso.DiasRestantes)
	assert.Equal(t, "curva_padrao", r.ProjecaoPeso.BaseCalculo)
	assert.Contains(t, r.ProjecaoPeso.Mensagem, "2,86 kg em 1 dia (12/02/2026)")
}

// REQ-003: com a curva da linhagem, a projecao segue a curva mantendo a
// relacao de hoje com o padrao. Pesou 2.230 g no dia 35 (padrao 2.348 g,
// 95%): no abate (padrao 2.857 g) fica 2.857 x 2230/2348 = 2.713 g. Esticar
// o ritmo entre pesagens em linha reta daria outro numero e acusaria "fora".
func TestProjecao_SegueCurvaDaLinhagem(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(38)
	d.Pesagens = []PesagemDado{pesagem(28, 1600), pesagem(35, 2230)}
	r := CalcularIndices(d)
	require.NotNil(t, r.ProjecaoPeso)
	p := r.ProjecaoPeso
	assert.Equal(t, "curva_padrao", p.BaseCalculo)
	assert.Equal(t, 2713.0, p.PesoEstimadoG)
	assert.Equal(t, 2857.0, *p.PesoPadraoAbateG)
	assert.Equal(t, 4, p.DiasRestantes)
	assert.Equal(t, "Mantido o desempenho de hoje, o lote deve chegar a 2,71 kg em 4 dias (12/02/2026).", p.Mensagem)
	// Desvio no abate igual ao de hoje: nao pode haver projecao "fora" com o peso de hoje "ok".
	assert.InDelta(t, *r.DesvioPesoPct, (p.PesoEstimadoG / *p.PesoPadraoAbateG - 1) * 100, 0.1)
}

// Sem curva da linhagem, a projecao usa o ritmo entre as duas pesagens.
// Ritmo = (2348 - 1656)/7 = 98,857 g/d; no dia 42: 2348 + 98,857 x 7 = 3040 g.
// Peso de hoje (dia 38): 2348 + 98,857 x 3 = 2644,6 -> 2645.
func TestProjecao_RitmoEntrePesagensSemCurva(t *testing.T) {
	d := loteBase()
	d.Linhagem = "Linhagem sem curva"
	d.Hoje = dia(38)
	d.Pesagens = []PesagemDado{pesagem(28, 1656), pesagem(35, 2348)}
	r := CalcularIndices(d)
	require.NotNil(t, r.ProjecaoPeso)
	p := r.ProjecaoPeso
	assert.Equal(t, 3040.0, p.PesoEstimadoG)
	assert.Equal(t, 98.9, p.GPDG)
	assert.Equal(t, "ritmo_entre_pesagens", p.BaseCalculo)
	assert.Equal(t, 2645.0, *p.PesoHojeG)
	assert.Nil(t, p.PesoPadraoAbateG)
	assert.Equal(t, "Ao ritmo atual (GPD 98,9 g), o lote atingirá 3,04 kg em 4 dias (12/02/2026).", p.Mensagem)
}

// Caso D: dia 3, lote com 85 g. Padrao geometrico = 82,33 g -> desvio +3,2%,
// sem alerta (com a interpolacao linear, 110,6 g, daria -23% e alerta CRITICO).
func TestCasoD_InterpolacaoNaoGeraFalsoAlerta(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(3)
	d.Pesagens = []PesagemDado{pesagem(3, 85)}
	r := CalcularIndices(d)
	assert.Equal(t, 82.3, *r.PesoPadraoG)
	assert.Equal(t, 3.2, *r.DesvioPesoPct)
	al := AvaliarAlertas(EntradaAlertas{Dados: d, Indicadores: r, AgoraLocal: dia(3).Add(9 * time.Hour)})
	for _, a := range al {
		assert.NotContains(t, []string{AlertaPesoAbaixo, AlertaPesoMuitoAbaixo}, a.Tipo)
	}
}

// Caso E: estoque. Dia 40, 19.500 vivas, consumido 80.912 kg, saldo 5.000 kg.
// Ultimos 3 dias: 3.705 kg/dia -> 5.000 / 3.705 = 1,35 dia -> alerta ALTA
// (a media da vida inteira dava 2,47 dias e nenhum alerta).
func TestCasoE_EstoqueUltimos3Dias(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(40)
	d.Baixas = []BaixaDia{{Data: dia(5), Mortes: 500}}
	d.ConsumoRacao = []DiaValor{{Data: dia(20), Valor: 69797}, {Data: dia(38), Valor: 3705}, {Data: dia(39), Valor: 3705}, {Data: dia(40), Valor: 3705}}
	d.RecebidoRacaoKg = 85912
	d.Pesagens = []PesagemDado{pesagem(35, 2348)}

	r := CalcularIndices(d)
	assert.Equal(t, 5000.0, *r.SaldoRacaoKg)
	assert.Equal(t, 3705.0, *r.ConsumoMedioRecenteKg)
	assert.Equal(t, 1.35, *r.DiasEstoqueRacao)

	al := AvaliarAlertas(EntradaAlertas{Dados: d, Indicadores: r, AgoraLocal: dia(40).Add(9 * time.Hour)})
	a := acharAlerta(al, AlertaRacaoAcabando)
	require.NotNil(t, a, "alerta de racao acabando")
	assert.Equal(t, PrioridadeAlta, a.Prioridade)
}

// Caso F (causa "Natural" do app recebia 422) e coberto em integracao:
// server/dominio_test.go TestDominio_RegistroDeMortalidade, com a tabela
// causas_mortalidade do P2-E (D25).

// Caso G: limites. IEP 400,0 e "Bom" (a faixa 350-400 inclui 400); lote sem
// pesagem ou sem aves nao tem GPD, CA nem IEP.
func TestCasoG_Limites(t *testing.T) {
	assert.Equal(t, "Bom", ClassificarIEP(400.0))
	assert.Equal(t, "Excelente", ClassificarIEP(400.1))
	assert.Equal(t, "Bom", ClassificarIEP(350))
	assert.Equal(t, "Regular", ClassificarIEP(349.9))
	assert.Equal(t, "Regular", ClassificarIEP(260))
	assert.Equal(t, "Ruim", ClassificarIEP(259.9))

	d := loteBase()
	d.Hoje = dia(20)
	d.ConsumoRacao = []DiaValor{{Data: dia(10), Valor: 1000}}
	r := CalcularIndices(d)
	assert.Nil(t, r.GPD)
	assert.Nil(t, r.ICA)
	assert.Nil(t, r.IEP)
	assert.Nil(t, r.ProjecaoPeso)

	d.Pesagens = []PesagemDado{pesagem(20, 900)}
	d.Baixas = []BaixaDia{{Data: dia(2), Mortes: 25000}} // mais baixas que aves (dado inconsistente)
	r = CalcularIndices(d)
	assert.Equal(t, 0, r.AvesVivas, "nunca negativo")
	assert.Nil(t, r.ICA, "sem aves vivas nao ha CA")
	assert.Nil(t, r.IEP)

	d = loteBase()
	d.Hoje = dia(0)
	d.Pesagens = []PesagemDado{pesagem(0, 42)}
	r = CalcularIndices(d)
	assert.Nil(t, r.GPD, "pesagem no dia do alojamento nao tem GPD")
}

// Caso H: fechamento real. 19.000 aves entregues, 55.100 kg entregues
// (PM 2.900 g), 86.056 kg recebidos e 1.000 kg de sobra, 900 mortes registradas.
//
//	CA = (86.056 - 1.000)/55.100 = 1,5437 -> 1,544   IEA = 0,648
//	GPD = (2900 - 42)/42 = 68,048 -> 68,05   Viab = 19.000/20.000 = 95,00%
//	IEP = 68,048 x 95 / 15,437 = 418,78 -> 418,8 Excelente
func TestCasoH_FechamentoReal(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(43)
	d.Baixas = []BaixaDia{{Data: dia(5), Mortes: 700, Eliminacoes: 200}}
	d.RecebidoRacaoKg = 86056
	d.ConsumoRacao = []DiaValor{{Data: dia(20), Valor: 84000}} // o fechamento usa recebida - sobra
	area := 150.0 * 16

	d.AreaM2 = &area
	f := CalcularFechamento(d, DadosFechamento{Data: dia(42), AvesEntregues: 19000, PesoEntregueG: 55_100_000, SobraKg: 1000})
	assert.Equal(t, 42, f.IdadeDias)
	assert.Equal(t, 2900.0, f.PesoMedioEntregueG)
	assert.Equal(t, 85056.0, f.ConsumoLiquidoKg)
	assert.Equal(t, 95.0, f.ViabilidadePct)
	assert.Equal(t, 900, f.MortalidadeRegistrada)
	assert.Equal(t, 4.5, f.MortalidadePct)
	assert.Equal(t, 68.05, *f.GPDG)
	assert.Equal(t, 1.544, *f.CA)
	assert.Equal(t, 0.648, *f.IEA)
	assert.Equal(t, 418.8, *f.IEP)
	assert.Equal(t, "Excelente", *f.ClassificacaoIEP)
	assert.Equal(t, 22.96, *f.DensidadeKgM2) // 55.100 kg / 2.400 m2

	// Sem recebimentos registrados, cai para a soma dos consumos diarios.
	d.RecebidoRacaoKg = 0
	f = CalcularFechamento(d, DadosFechamento{Data: dia(42), AvesEntregues: 19000, PesoEntregueG: 55_100_000})
	assert.Equal(t, 84000.0, f.ConsumoLiquidoKg)
}

// D25: eliminacoes entram na mortalidade total e na viabilidade.
func TestEliminacoesEntramNaViabilidade(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(10)
	d.Baixas = []BaixaDia{{Data: dia(3), Mortes: 100, Eliminacoes: 50}, {Data: dia(10), Mortes: 10}}
	r := CalcularIndices(d)
	assert.Equal(t, 110, r.Mortes)
	assert.Equal(t, 50, r.Eliminacoes)
	assert.Equal(t, 160, r.MortalidadeTotal)
	assert.Equal(t, 19840, r.AvesVivas)
	assert.Equal(t, 99.2, r.Viabilidade)
	assert.Equal(t, 0.8, r.MortalidadePct)
	assert.Equal(t, 10, r.MortesHoje)
	assert.Equal(t, 2, r.SemanaDeVida)
	assert.Equal(t, 1.3, r.MortalidadeAceitavelPct) // tabela 5.6, 2a semana
}

// D21: aves vivas e consumo da data da pesagem (mortes depois da pesagem nao
// entram na CA dela).
func TestCAUsaAvesVivasDaDataDaPesagem(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(36)
	d.Baixas = []BaixaDia{{Data: dia(10), Mortes: 800}, {Data: dia(36), Mortes: 5000}}
	d.ConsumoRacao = []DiaValor{{Data: dia(35), Valor: 66201.6}, {Data: dia(36), Valor: 3000}}
	d.Pesagens = []PesagemDado{pesagem(35, 2348)}
	r := CalcularIndices(d)
	assert.Equal(t, 19200, *r.AvesVivasNaPesagem)
	assert.Equal(t, 96.0, *r.ViabilidadeNaPesagem)
	assert.Equal(t, 1.468, *r.ICA)
	assert.Equal(t, 14200, r.AvesVivas)
}

// DOM-026: duas pesagens no mesmo dia -> vale a criada por ultimo.
func TestUltimaPesagemDesempataPorCriacao(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(14)
	a := pesagem(14, 500)
	b := pesagem(14, 560)
	b.CriadaEm = a.CriadaEm.Add(time.Hour)
	d.Pesagens = []PesagemDado{b, a}
	assert.Equal(t, 560.0, *CalcularIndices(d).UltimoPesoMedio)
	d.Pesagens = []PesagemDado{a, b}
	assert.Equal(t, 560.0, *CalcularIndices(d).UltimoPesoMedio)
}

// DOM-010 / DOM-021: relacao agua/racao e mL/ave do ULTIMO DIA, nao acumuladas.
func TestAguaDoDia(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(30)
	d.Baixas = []BaixaDia{{Data: dia(10), Mortes: 800}}
	d.ConsumoRacao = []DiaValor{{Data: dia(29), Valor: 2000}, {Data: dia(30), Valor: 1000}, {Data: dia(30), Valor: 750}}
	d.Agua = []DiaValor{{Data: dia(29), Valor: 2400}, {Data: dia(30), Valor: 2000}, {Data: dia(30), Valor: 1500}}
	area := 150.0 * 16
	d.AreaM2 = &area
	r := CalcularIndices(d)
	assert.Equal(t, 3500.0, *r.ConsumoAguaDiaL)
	assert.Equal(t, 2.0, *r.RelacaoAguaRacao)           // 3500 / 1750
	assert.Equal(t, 1.57, *r.RelacaoAguaRacaoAcumulada) // 5900 / 3750 = 1,573
	assert.Equal(t, 182.3, *r.ConsumoAguaMlAve)         // 3.500.000 / 19.200
	assert.Equal(t, 8.0, *r.DensidadeAvesM2)            // 19.200 / 2.400
}

// D24: CV (desvio padrao amostral / media) e uniformidade (+-10%).
// Pesos 2000, 2100, 1900, 2300, 1700, 2000: media 2000, DP 200 -> CV 10,00%;
// dentro de 1800-2200: 4 de 6 -> 66,7%.
func TestEstatisticaPesagem(t *testing.T) {
	media, cv, unif := EstatisticaPesagem([]float64{2000, 2100, 1900, 2300, 1700, 2000})
	assert.Equal(t, 2000.0, media)
	assert.Equal(t, 10.0, *cv)
	assert.Equal(t, 66.7, *unif)

	_, cv, unif = EstatisticaPesagem([]float64{2000})
	assert.Nil(t, cv, "uma ave nao tem CV")
	assert.Nil(t, unif)
}

// D27 / DOM-015: "hoje" e a idade sao do fuso da granja.
func TestFusoDaGranja(t *testing.T) {
	agora := time.Date(2026, 3, 10, 2, 30, 0, 0, time.UTC) // 23:30 de 09/03 em Sao Paulo, 22:30 em Cuiaba
	sp := model.LocationOrDefault("America/Sao_Paulo")
	cba := model.LocationOrDefault("America/Cuiaba")
	assert.Equal(t, time.Date(2026, 3, 9, 0, 0, 0, 0, time.UTC), model.DataCivil(agora, sp))
	assert.Equal(t, time.Date(2026, 3, 9, 0, 0, 0, 0, time.UTC), model.DataCivil(agora, cba))
	assert.Equal(t, time.Date(2026, 3, 10, 0, 0, 0, 0, time.UTC), model.DataCivil(agora, time.UTC))

	agora2 := time.Date(2026, 3, 10, 3, 30, 0, 0, time.UTC) // 00:30 de 10/03 em SP, 23:30 de 09/03 em Cuiaba
	l := &model.Lote{DataAlojamento: time.Date(2026, 3, 1, 0, 0, 0, 0, time.UTC)}
	assert.Equal(t, 9, l.DiasDeVidaEm(agora2, sp))
	assert.Equal(t, 8, l.DiasDeVidaEm(agora2, cba))
	assert.Equal(t, model.FusoPadrao, model.LocationOrDefault("Fuso/Inexistente").String())
}

func acharAlerta(al []Alerta, tipo string) *Alerta {
	for i := range al {
		if al[i].Tipo == tipo {
			return &al[i]
		}
	}
	return nil
}
