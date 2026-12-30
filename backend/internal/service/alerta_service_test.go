package service

import (
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Regras de alerta da §4.10 (e extras DOM-013/DOM-022) chamando AvaliarAlertas,
// o codigo de producao, com limiares e valores calculados a mao.

func avaliar(d DadosLote, agoraLocal time.Time, ck EstadoChecklist, meds ...model.Medicamento) []Alerta {
	return AvaliarAlertas(EntradaAlertas{Dados: d, Indicadores: CalcularIndices(d), AgoraLocal: agoraLocal, Checklist: ck, Medicamentos: meds})
}

var ckOK = EstadoChecklist{Existe: true, Completado: true, Pct: 100}

func lote10mil(hoje int) DadosLote {
	d := loteBase()
	d.Quantidade = 10000
	d.Hoje = dia(hoje)
	return d
}

// 1. Mortalidade do dia: 60 de 10.000 vivas = 0,60% > 0,5% -> CRITICA; 50 = 0,50% nao dispara.
func TestAlerta_MortalidadeDiaria(t *testing.T) {
	d := lote10mil(5)
	d.Baixas = []BaixaDia{{Data: dia(5), Mortes: 40, Eliminacoes: 20}}
	a := acharAlerta(avaliar(d, dia(5).Add(10*time.Hour), ckOK), AlertaMortalidadeDiaria)
	require.NotNil(t, a)
	assert.Equal(t, PrioridadeCritica, a.Prioridade)
	assert.InDelta(t, 0.6, *a.Valor, 1e-9)

	d.Baixas = []BaixaDia{{Data: dia(5), Mortes: 50}}
	assert.Nil(t, acharAlerta(avaliar(d, dia(5).Add(10*time.Hour), ckOK), AlertaMortalidadeDiaria))

	// Base = vivas no inicio do dia: 1.000 mortos ontem -> 46/9.000 = 0,51%.
	d.Baixas = []BaixaDia{{Data: dia(4), Mortes: 1000}, {Data: dia(5), Mortes: 46}}
	assert.NotNil(t, acharAlerta(avaliar(d, dia(5).Add(10*time.Hour), ckOK), AlertaMortalidadeDiaria))

	// Mortes de ontem nao sao "de hoje".
	d.Baixas = []BaixaDia{{Data: dia(4), Mortes: 100}}
	assert.Nil(t, acharAlerta(avaliar(d, dia(5).Add(10*time.Hour), ckOK), AlertaMortalidadeDiaria))
}

// 2. Mortalidade acumulada > 3% -> ALTA; > 10% -> notificacao sanitaria CRITICA.
func TestAlerta_MortalidadeAcumuladaENotificacao(t *testing.T) {
	d := lote10mil(30)
	d.Baixas = []BaixaDia{{Data: dia(3), Mortes: 301}}
	al := avaliar(d, dia(30).Add(10*time.Hour), ckOK)
	require.NotNil(t, acharAlerta(al, AlertaMortalidadeAcumulada))
	assert.Equal(t, PrioridadeAlta, acharAlerta(al, AlertaMortalidadeAcumulada).Prioridade)
	assert.Nil(t, acharAlerta(al, AlertaNotificacaoSanitaria))

	d.Baixas = []BaixaDia{{Data: dia(3), Mortes: 300}}
	assert.Nil(t, acharAlerta(avaliar(d, dia(30).Add(10*time.Hour), ckOK), AlertaMortalidadeAcumulada), "3,00% nao passa de 3%")

	d.Baixas = []BaixaDia{{Data: dia(3), Mortes: 1001}}
	n := acharAlerta(avaliar(d, dia(30).Add(10*time.Hour), ckOK), AlertaNotificacaoSanitaria)
	require.NotNil(t, n)
	assert.Equal(t, PrioridadeCritica, n.Prioridade)
}

// 3 e 4. Peso na idade da pesagem: padrao do dia 21 = 1.116 g.
// 1.000 g = 89,6% -> ALTA; 890 g = 79,7% -> CRITICA; 1.010 g = 90,5% -> nada.
func TestAlerta_Peso(t *testing.T) {
	d := lote10mil(23)
	casos := []struct {
		pm   float64
		tipo string
	}{{1000, AlertaPesoAbaixo}, {890, AlertaPesoMuitoAbaixo}, {1010, ""}}
	for _, c := range casos {
		d.Pesagens = []PesagemDado{pesagem(21, c.pm)}
		al := avaliar(d, dia(23).Add(10*time.Hour), ckOK)
		abaixo, muito := acharAlerta(al, AlertaPesoAbaixo), acharAlerta(al, AlertaPesoMuitoAbaixo)
		switch c.tipo {
		case AlertaPesoAbaixo:
			require.NotNil(t, abaixo, "pm %v", c.pm)
			assert.Nil(t, muito)
			assert.Equal(t, PrioridadeAlta, abaixo.Prioridade)
		case AlertaPesoMuitoAbaixo:
			require.NotNil(t, muito, "pm %v", c.pm)
			assert.Nil(t, abaixo, "so o mais grave")
			assert.Equal(t, PrioridadeCritica, muito.Prioridade)
		default:
			assert.Nil(t, abaixo)
			assert.Nil(t, muito)
		}
	}
}

// 5. Queda de agua (DOM-011): totais por dia, dias consecutivos e recentes.
func TestAlerta_QuedaAgua(t *testing.T) {
	d := lote10mil(20)
	// Dia 19: 4.000 L. Dia 20: 3.000 + 500 = 3.500 L -> queda 12,5%: nada (o codigo
	// antigo comparava os dois ultimos registros, 3.000 -> 500, e dava 83%).
	d.Agua = []DiaValor{{Data: dia(19), Valor: 4000}, {Data: dia(20), Valor: 3000}, {Data: dia(20), Valor: 500}}
	assert.Nil(t, acharAlerta(avaliar(d, dia(20).Add(10*time.Hour), ckOK), AlertaQuedaAgua))

	// Dia 20: 3.000 L -> queda 25% -> CRITICA.
	d.Agua = []DiaValor{{Data: dia(19), Valor: 4000}, {Data: dia(20), Valor: 3000}}
	a := acharAlerta(avaliar(d, dia(20).Add(10*time.Hour), ckOK), AlertaQuedaAgua)
	require.NotNil(t, a)
	assert.Equal(t, PrioridadeCritica, a.Prioridade)
	assert.InDelta(t, 25.0, *a.Valor, 1e-9)

	// Registro antigo (3 dias atras) nao mantem o alerta para sempre.
	d.Hoje = dia(23)
	assert.Nil(t, acharAlerta(avaliar(d, dia(23).Add(10*time.Hour), ckOK), AlertaQuedaAgua))

	// Dias nao consecutivos (17 -> 20) nao comparam.
	d.Hoje = dia(20)
	d.Agua = []DiaValor{{Data: dia(17), Valor: 4000}, {Data: dia(20), Valor: 3000}}
	assert.Nil(t, acharAlerta(avaliar(d, dia(20).Add(10*time.Hour), ckOK), AlertaQuedaAgua))
}

// 6. Relacao agua/racao do dia fora de 1,6-2,0 -> MEDIA.
func TestAlerta_RelacaoAguaRacao(t *testing.T) {
	d := lote10mil(20)
	d.ConsumoRacao = []DiaValor{{Data: dia(20), Valor: 1000}}
	d.Agua = []DiaValor{{Data: dia(20), Valor: 2100}} // 2,1
	a := acharAlerta(avaliar(d, dia(20).Add(10*time.Hour), ckOK), AlertaRelacaoAguaRacao)
	require.NotNil(t, a)
	assert.Equal(t, PrioridadeMedia, a.Prioridade)

	d.Agua = []DiaValor{{Data: dia(20), Valor: 1800}} // 1,8
	assert.Nil(t, acharAlerta(avaliar(d, dia(20).Add(10*time.Hour), ckOK), AlertaRelacaoAguaRacao))
}

// 8. Pesagem nao registrada ha mais de 8 dias -> MEDIA.
func TestAlerta_PesagemAtrasada(t *testing.T) {
	d := lote10mil(20)
	d.Pesagens = []PesagemDado{pesagem(11, 400)} // 9 dias
	assert.NotNil(t, acharAlerta(avaliar(d, dia(20).Add(10*time.Hour), ckOK), AlertaPesagemAtrasada))
	d.Pesagens = []PesagemDado{pesagem(12, 450)} // 8 dias: ainda nao
	assert.Nil(t, acharAlerta(avaliar(d, dia(20).Add(10*time.Hour), ckOK), AlertaPesagemAtrasada))
	d.Pesagens = nil // nunca pesou, 20 dias de vida
	assert.NotNil(t, acharAlerta(avaliar(d, dia(20).Add(10*time.Hour), ckOK), AlertaPesagemAtrasada))
}

// 9. Checklist ate as 20h, na hora local da granja (D27).
func TestAlerta_Checklist(t *testing.T) {
	d := lote10mil(10)
	sem := EstadoChecklist{}
	assert.Nil(t, acharAlerta(avaliar(d, dia(10).Add(19*time.Hour+59*time.Minute), sem), AlertaChecklistPendente))
	assert.NotNil(t, acharAlerta(avaliar(d, dia(10).Add(20*time.Hour), sem), AlertaChecklistPendente))
	inc := acharAlerta(avaliar(d, dia(10).Add(21*time.Hour), EstadoChecklist{Existe: true, Pct: 75}), AlertaChecklistIncompleto)
	require.NotNil(t, inc)
	assert.Equal(t, 75.0, *inc.Valor)
	assert.Nil(t, acharAlerta(avaliar(d, dia(10).Add(21*time.Hour), ckOK), AlertaChecklistIncompleto))
}

// 10. Faltam menos de 5 dias para o abate (previsto no dia 42).
func TestAlerta_ProximoAbate(t *testing.T) {
	assert.NotNil(t, acharAlerta(avaliar(lote10mil(38), dia(38).Add(9*time.Hour), ckOK), AlertaProximoAbate)) // 4 dias
	assert.NotNil(t, acharAlerta(avaliar(lote10mil(42), dia(42).Add(9*time.Hour), ckOK), AlertaProximoAbate)) // 0 dias
	assert.Nil(t, acharAlerta(avaliar(lote10mil(37), dia(37).Add(9*time.Hour), ckOK), AlertaProximoAbate))    // 5 dias
	assert.Nil(t, acharAlerta(avaliar(lote10mil(43), dia(43).Add(9*time.Hour), ckOK), AlertaProximoAbate))    // passou
}

// DOM-013 / D26: carencia que ultrapassa a data prevista de abate -> ALTA.
// Fim do tratamento no dia 38 + 7 dias = liberacao no dia 45 > abate (42).
func TestAlerta_CarenciaAntesDoAbate(t *testing.T) {
	d := lote10mil(39)
	fim, sete := dia(38), 7
	m := model.Medicamento{Medicamento: "Enrofloxacina", DataInicio: dia(34), DataFim: &fim, PeriodoCarenciaDias: &sete}
	a := acharAlerta(avaliar(d, dia(39).Add(9*time.Hour), ckOK, m), AlertaCarenciaAbate)
	require.NotNil(t, a)
	assert.Equal(t, PrioridadeAlta, a.Prioridade)
	assert.Contains(t, a.Mensagem, "Enrofloxacina (liberacao 15/02/2026)")

	fim2 := dia(33) // liberacao no dia 40 < abate (42)
	m.DataFim = &fim2
	assert.Nil(t, acharAlerta(avaliar(d, dia(39).Add(9*time.Hour), ckOK, m), AlertaCarenciaAbate))

	tres := 3
	em := model.Medicamento{Medicamento: "Amoxicilina", DataInicio: dia(37), PeriodoCarenciaDias: &tres} // em tratamento
	assert.NotNil(t, acharAlerta(avaliar(d, dia(39).Add(9*time.Hour), ckOK, em), AlertaCarenciaAbate))
	vit := model.Medicamento{Medicamento: "Vitamina", DataInicio: dia(37)} // sem carencia
	assert.Nil(t, acharAlerta(avaliar(d, dia(39).Add(9*time.Hour), ckOK, vit), AlertaCarenciaAbate))
}

// DOM-022: mortalidade da semana acima da tabela 5.6 (2a semana: 0,5%).
// 60 baixas no dia 9 sobre 10.000 = 0,6% -> MEDIA.
func TestAlerta_MortalidadeSemanal(t *testing.T) {
	d := lote10mil(10)
	d.Baixas = []BaixaDia{{Data: dia(5), Mortes: 70}, {Data: dia(9), Mortes: 60}}
	a := acharAlerta(avaliar(d, dia(10).Add(9*time.Hour), ckOK), AlertaMortalidadeSemanal)
	require.NotNil(t, a)
	assert.InDelta(t, 0.6, *a.Valor, 1e-9, "so as baixas da semana 2 (dias 8-14)")
	assert.Equal(t, 0.5, *a.Limite)

	d.Baixas = []BaixaDia{{Data: dia(5), Mortes: 70}, {Data: dia(9), Mortes: 50}}
	assert.Nil(t, acharAlerta(avaliar(d, dia(10).Add(9*time.Hour), ckOK), AlertaMortalidadeSemanal))
}

// Lote finalizado nao gera alerta.
func TestAlerta_LoteFinalizadoSemAlertas(t *testing.T) {
	d := lote10mil(50)
	fim := dia(42)
	d.DataFinalizacao = &fim
	d.Baixas = []BaixaDia{{Data: dia(3), Mortes: 2000}}
	assert.Empty(t, avaliar(d, dia(50).Add(22*time.Hour), EstadoChecklist{}))
}

// Lote saudavel (padrao exato, agua e racao normais) nao gera alerta nenhum.
func TestAlerta_LoteSaudavelSemAlertas(t *testing.T) {
	d := lote10mil(21)
	d.Baixas = []BaixaDia{{Data: dia(3), Mortes: 50}, {Data: dia(20), Mortes: 5}}
	d.Pesagens = []PesagemDado{pesagem(21, 1116)}
	d.ConsumoRacao = []DiaValor{{Data: dia(19), Valor: 1000}, {Data: dia(20), Valor: 1050}, {Data: dia(21), Valor: 1100}}
	d.RecebidoRacaoKg = 20000
	d.Agua = []DiaValor{{Data: dia(20), Valor: 1890}, {Data: dia(21), Valor: 1980}}
	assert.Empty(t, avaliar(d, dia(21).Add(21*time.Hour), ckOK))
}

// D138: ficha com pendencias a ate 7 dias do abate previsto (dia 42) -> MEDIA.
func TestAlerta_FichaIncompleta(t *testing.T) {
	ficha := func(pendentes ...string) *CompletudeFicha {
		c := &CompletudeFicha{Paginas: []PaginaCompletude{{Pagina: 1, Itens: []ItemCompletude{{Chave: "ok", Rotulo: "Identificação", Situacao: ItemFichaOK}}}}}
		for _, p := range pendentes {
			c.Paginas[0].Itens = append(c.Paginas[0].Itens, ItemCompletude{Chave: p, Rotulo: p, Situacao: ItemFichaFalta})
		}
		c.Paginas[0].Itens = append(c.Paginas[0].Itens, ItemCompletude{Chave: "fech", Rotulo: "Fechamento", Situacao: ItemFichaDepois})
		c.Totalizar()
		return c
	}
	av := func(hoje int, f *CompletudeFicha) []Alerta {
		d := lote10mil(hoje)
		return AvaliarAlertas(EntradaAlertas{Dados: d, Indicadores: CalcularIndices(d), AgoraLocal: dia(hoje).Add(9 * time.Hour), Checklist: ckOK, Ficha: f})
	}
	a := acharAlerta(av(35, ficha("Recebimento dos pintos", "Cloro e pH", "Hidrômetro", "Vacinas", "Pesagens")), AlertaFichaIncompleta)
	require.NotNil(t, a)
	assert.Equal(t, PrioridadeMedia, a.Prioridade)
	assert.Contains(t, a.Condicao, "5 pendência(s) a 7 dias do abate previsto")
	assert.Contains(t, a.Mensagem, "Recebimento dos pintos, Cloro e pH, Hidrômetro, Vacinas, mais 1")
	assert.Nil(t, acharAlerta(av(34, ficha("Cloro e pH")), AlertaFichaIncompleta)) // 8 dias: cedo
	assert.Nil(t, acharAlerta(av(40, ficha()), AlertaFichaIncompleta))             // completa ("depois" nao conta)
	assert.Nil(t, acharAlerta(av(40, nil), AlertaFichaIncompleta))                 // sem a regra
	assert.Contains(t, acharAlerta(av(44, ficha("Cloro e pH")), AlertaFichaIncompleta).Condicao, "depois do abate previsto")
}
