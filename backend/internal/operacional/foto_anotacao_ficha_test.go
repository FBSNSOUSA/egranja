package operacional

import (
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai/mock"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// D137: deteccao da pagina pelo cabecalho.
func TestDetectarPagina(t *testing.T) {
	casos := []struct {
		cab, texto string
		modelo     string
		pagina     int
	}{
		{"PLAN_AGR_9014-12 2/4", "", ModeloFichaIntegradora, 2},
		{"FRANGOS DE CORTE - FICHA DE ACOMPANHAMENTO DO LOTE  PLAN_AGR_9014  1 / 4", "", ModeloFichaIntegradora, 1},
		{"", "... plan_agr_9014-12 ... 4/4", ModeloFichaIntegradora, 4},
		{"GUIA DE TRÂNSITO ANIMAL (e-GTA)", "", ModeloEGTA, 0},
		{"PLAN_AGR_9014", "", ModeloFichaIntegradora, 0},
		{"Caderno do aviário", "pesagem", "", 0},
	}
	for _, c := range casos {
		m, p := DetectarPagina(c.cab, c.texto)
		assert.Equal(t, c.modelo, m, c.cab)
		assert.Equal(t, c.pagina, p, c.cab)
	}
}

func TestInterpretarLeitura_GTA(t *testing.T) {
	l, err := InterpretarLeituraIA(mock.DocGTASimulada, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocGTA, l.Tipo)
	assert.Equal(t, ModeloEGTA, l.Modelo)
	assert.True(t, l.Legivel)
	g := l.GTA
	assert.Equal(t, "entrada", g.Direcao)
	assert.Equal(t, "PR 167292 AF", g.Numero)
	assert.Equal(t, "2026-12-07", g.DataEmissao)
	assert.Equal(t, "2099-12-15", g.Validade)
	assert.Equal(t, "PR", g.ProcedenciaUF)
	assert.Equal(t, "MG", g.DestinoUF)
	assert.Equal(t, "02914460004571", g.ProcedenciaDocumento)
	assert.Equal(t, "64848256615", g.DestinoDocumento)
	assert.Equal(t, 4000, g.Quantidade)
	require.NotNil(t, g.Femeas)
	assert.Equal(t, 4000, *g.Femeas)
	assert.Equal(t, "AY63679", g.Placa)
	assert.Equal(t, "AVES DE 1 DIA", g.Categoria)
	assert.Equal(t, []GTAVacinaLida{{Vacina: "Marek", Data: "2026-12-07"}}, g.Vacinacoes)
	assert.Equal(t, "413216729222101220260600040002000559003348061", g.CodigoAutenticidade)
	assert.Equal(t, []string{"placa"}, g.Confira)

	// Machos + femeas diferente do total pede conferencia; UF desconhecida tambem.
	l, err = InterpretarLeituraIA(`{"tipo":"gta","cabecalho":"GUIA DE TRANSITO ANIMAL","gta":{"numero":"X1","emissao":"05/12/2026",
	  "machos":10,"femeas":20,"total":25,"procedencia_uf":"Atlantida"}}`, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, 30, l.GTA.Quantidade)
	assert.ElementsMatch(t, []string{"quantidade", "procedencia_uf"}, l.GTA.Confira)
}

func TestInterpretarLeitura_RecebimentoPintos(t *testing.T) {
	l, err := InterpretarLeituraIA(mock.DocRecebimentoPintosSimulado, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocRecebimentoPintos, l.Tipo, "pagina 1/4 decide o tipo")
	assert.True(t, l.TipoConfira)
	assert.Equal(t, 1, l.PaginaFicha)
	r := l.RecebimentoPintos
	assert.Equal(t, "2026-11-20", r.Data, "sem data: o dia do alojamento")
	assert.Equal(t, "2026-11-19T15:00", r.CarregamentoEm, "carregou a tarde e chegou de madrugada")
	assert.Equal(t, "2026-11-20T02:30", r.ChegadaEm)
	require.NotNil(t, r.PesoMedioPintoG)
	assert.Equal(t, 47.0, *r.PesoMedioPintoG, "0,047 kg vira 47 g")
	assert.Equal(t, 32.0, *r.TempAviario)
	assert.Equal(t, 15, r.MortosChegada)
	assert.Equal(t, 3, *r.PessoasDescarregamento)
	assert.Equal(t, "", r.Uniformidade)
	assert.Equal(t, "bom", r.Aspecto)
	assert.True(t, *r.AguaBebedouro)
	assert.Equal(t, []string{"uniformidade"}, r.Confira)
}

func TestInterpretarLeitura_CloroHidrometroMedicamento(t *testing.T) {
	l, err := InterpretarLeituraIA(mock.DocCloroSimulado, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocCloroPH, l.Tipo)
	require.Len(t, l.CloroPH, 2)
	assert.Equal(t, CloroLido{Data: "2026-12-08", Ponto: "caixa", PPM: 3, PH: fp(7.2), Confira: []string{}}, l.CloroPH[0])
	assert.Equal(t, "Ajustado o dosador", l.CloroPH[1].AcaoCorretiva)

	l, err = InterpretarLeituraIA(mock.DocHidrometroSimulado, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocHidrometro, l.Tipo)
	require.Len(t, l.Hidrometro, 3)
	assert.Equal(t, "2026-11-21", l.Hidrometro[0].Data, "dia 1 = dia seguinte ao alojamento")
	assert.Equal(t, 1250.5, *l.Hidrometro[0].LeituraHidrometroM3)
	assert.Nil(t, l.Hidrometro[2].LeituraHidrometroM3)
	assert.Equal(t, 1600.0, *l.Hidrometro[2].QuantidadeLitros, "sem leitura, o consumo em m³ vira litros")

	l, err = InterpretarLeituraIA(mock.DocMedicamentoSimulado, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocMedicamento, l.Tipo)
	require.Len(t, l.Medicamentos, 1)
	m := l.Medicamentos[0]
	assert.Equal(t, "Enrofloxacina 10%", m.Medicamento)
	assert.Equal(t, "2026-12-07", m.DataInicio)
	assert.Equal(t, "2026-12-08", m.DataFim)
	assert.Equal(t, "L", m.Unidade)
	assert.Equal(t, 7, *m.PeriodoCarenciaDias)
	assert.Equal(t, "SC-1234", m.VeterinarioCRMV)
	assert.Empty(t, m.Confira)
}

func TestInterpretarLeitura_AvaliacaoTecnica(t *testing.T) {
	ref := refTeste
	ref.Loc = time.FixedZone("BRT", -3*3600)
	l, err := InterpretarLeituraIA(mock.DocAvaliacaoSimulada, ref, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocAvaliacao, l.Tipo)
	assert.Equal(t, 4, l.PaginaFicha)
	require.Len(t, l.Avaliacao.Visitas, 1)
	v := l.Avaliacao.Visitas[0]
	assert.Equal(t, "2026-12-08T10:00:00-03:00", v.RealizadaEm)
	assert.True(t, v.Visto)
	res := map[string]AvaliacaoItemLido{}
	for _, a := range v.Avaliacoes {
		res[a.ItemCodigo] = a
	}
	assert.Len(t, res, 6, "o item fora do catálogo é ignorado")
	assert.Equal(t, "ok", res["pinteira_alojamento"].Resultado)
	assert.Equal(t, "ok", res["sistema_aquecimento"].Resultado)
	assert.Equal(t, "30 C", res["sistema_aquecimento"].Observacao)
	assert.Equal(t, "na", res["nebulizacao"].Resultado)
	assert.Equal(t, "nao_conforme", res["gas_amonia"].Resultado)
	require.Len(t, l.Avaliacao.Orientacoes, 2)
	assert.Equal(t, OrientacaoLida{Data: "2026-12-08", Texto: "Manter papel ate 14 dias", Confira: []string{}}, l.Avaliacao.Orientacoes[0])
}

// D110, D137: a grade da pagina 2 vira mortalidades nos 4 tipos da ficha.
func TestInterpretarLeitura_GradeMortalidade(t *testing.T) {
	l, err := InterpretarLeituraIA(mock.DocGradeMortalidadeSimulada, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocMortalidade, l.Tipo)
	assert.Equal(t, 2, l.PaginaFicha)
	require.Len(t, l.Mortalidades, 4)
	esperado := []struct{ data, grupo, tipo, causa string }{
		{"2026-11-21", "natural", "natural", "Natural"},
		{"2026-11-23", "refugo_caquetico", "eliminado", "Refugo"},
		{"2026-11-24", "locomotor", "eliminado", "Problemas Locomotores"},
		{"2026-11-25", "outros", "eliminado", "Eliminado Outros"},
	}
	for i, e := range esperado {
		m := l.Mortalidades[i]
		assert.Equal(t, e.data, m.Data)
		assert.Equal(t, e.grupo, m.Grupo)
		assert.Equal(t, e.tipo, m.TipoBaixa)
		assert.Equal(t, e.causa, m.Causa)
	}
	assert.Equal(t, []string{"causa"}, l.Mortalidades[2].Confira, "ascite não é problema locomotor")

	// Na pagina 2 o tipo "gta" nao cabe: vale o bloco com dados.
	l, err = InterpretarLeituraIA(`{"tipo":"gta","cabecalho":"PLAN_AGR_9014-12 2/4","cloro_ph":[{"data":"hoje","ppm":2}]}`, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocCloroPH, l.Tipo)
	assert.True(t, l.TipoConfira)
	// Pagina 3 sem dados: o padrao da pagina, ilegivel.
	l, err = InterpretarLeituraIA(`{"tipo":"desconhecido","cabecalho":"PLAN_AGR_9014-12 3/4"}`, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocHidrometro, l.Tipo)
	assert.False(t, l.Legivel)
	assert.NotNil(t, l.Avaliacao.Visitas, "blocos vazios, nunca null")
}
func fp(v float64) *float64 { return &v }
