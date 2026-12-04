package service

import (
	"bytes"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// DOM-024: o relatorio de mortalidade agrega por dia em ordem crescente e soma
// o acumulado nessa ordem, mesmo que os registros cheguem fora de ordem.
func TestAgregarMortalidade_OrdemEAcumulado(t *testing.T) {
	regs := []model.Mortalidade{
		{Data: dia(3), Quantidade: 30, Tipo: model.BaixaMorte, Causa: model.CausaIndefinida},
		{Data: dia(1), Quantidade: 20, Tipo: model.BaixaMorte, Causa: model.CausaOnfalite},
		{Data: dia(3), Quantidade: 10, Tipo: model.BaixaEliminacao, Causa: model.CausaRefugo},
		{Data: dia(2), Quantidade: 40, Tipo: model.BaixaMorte, Causa: model.CausaMorteSubita},
	}
	p := AgregarMortalidade(aloj, 10000, regs)
	require.Len(t, p, 3)
	assert.Equal(t, []string{"2026-01-02", "2026-01-03", "2026-01-04"}, []string{p[0].Data, p[1].Data, p[2].Data})
	assert.Equal(t, []int{20, 60, 100}, []int{p[0].Acumulado, p[1].Acumulado, p[2].Acumulado})
	assert.Equal(t, 40, p[2].Quantidade)
	assert.Equal(t, 30, p[2].Mortes)
	assert.Equal(t, 10, p[2].Eliminacoes)
	assert.Equal(t, model.CausaIndefinida, p[2].Causa, "causa com mais aves no dia")
	assert.Equal(t, 1.0, p[2].Pct)      // 100 / 10.000
	assert.Equal(t, 0.401, p[1].PctDia) // 40 / (10.000 - 20) = 0,4008
}

// EvolucaoCA: CA na data de cada pesagem (consumo acumulado ate a data /
// peso vivo daquela data). Dia 7: 3.600 kg / (0,202 x 20.000) = 0,891;
// dia 14: 11.760 kg / (0,570 x 20.000) = 1,032.
func TestEvolucaoCA(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(15)
	d.ConsumoRacao = []DiaValor{{Data: dia(7), Valor: 3600}, {Data: dia(14), Valor: 8160}, {Data: dia(15), Valor: 999}}
	d.Pesagens = []PesagemDado{pesagem(14, 570), pesagem(7, 202)}
	pts := EvolucaoCA(d)
	require.Len(t, pts, 2)
	assert.Equal(t, 7, pts[0].DiasVida)
	assert.Equal(t, 0.891, *pts[0].CA)
	assert.Equal(t, 0.891, *pts[0].CAPadrao)
	assert.Equal(t, 1.032, *pts[1].CA)
	assert.Equal(t, 1.029, *pts[1].CAPadrao)
	assert.Equal(t, 2, pts[1].Semana)
}

// REQ-004: o relatorio e um PDF de verdade (assinatura %PDF e %%EOF), com os
// indicadores oficiais quando o lote esta finalizado.
func TestRenderizarFechamentoPDF(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(42)
	d.Pesagens = []PesagemDado{pesagem(42, 2857)}
	d.ConsumoRacao = []DiaValor{{Data: dia(42), Valor: 85056}}
	d.Baixas = []BaixaDia{{Data: dia(10), Mortes: 800}}
	d.RecebidoRacaoKg = 86056
	fim := dia(42)
	fe := CalcularFechamento(d, DadosFechamento{Data: fim, AvesEntregues: 19000, PesoEntregueG: 55_100_000, SobraKg: 1000})
	just := "Abate antecipado por ordem da integradora; laudo anexo."
	fe.CarenciaJustificativa = &just

	data := &FechamentoData{
		Granja: "Granja Boa Vista", Galpao: "Aviário 1", Linhagem: "Cobb 500", Sexo: "Misto", Status: "finalizado",
		DataAlojamento: aloj, DataFinalizacao: &fim, AvesAlojadas: 20000,
		Indicadores: CalcularIndices(d), Oficial: &fe, ConsumoAguaL: 150000, CustoTotal: 12345.67, Receita: 20000,
		Resultado: 7654.33, GeradoEm: time.Date(2026, 2, 13, 12, 0, 0, 0, time.UTC),
	}
	pdf, err := RenderizarFechamentoPDF(data)
	require.NoError(t, err)
	assert.True(t, bytes.HasPrefix(pdf, []byte("%PDF-")), "assinatura PDF")
	assert.True(t, bytes.Contains(pdf[len(pdf)-32:], []byte("%%EOF")))
	assert.Greater(t, len(pdf), 1500)

	// Lote em andamento: relatorio parcial, sem bloco oficial.
	data.Oficial, data.Provisorio = nil, true
	pdf2, err := RenderizarFechamentoPDF(data)
	require.NoError(t, err)
	assert.True(t, bytes.HasPrefix(pdf2, []byte("%PDF-")))
}

// D24: montagem da pesagem a partir do pedido da API.
func TestMontarPesagem(t *testing.T) {
	p, err := MontarPesagem(model.Lote{}.ID, dia(21), dto.CreatePesagemRequest{PesosG: []int{2000, 2100, 1900, 2300, 1700, 2000}})
	require.NoError(t, err)
	assert.Equal(t, model.PesagemAveAAve, p.Metodo)
	assert.Equal(t, 6, p.QuantidadeTotal)
	assert.Equal(t, 12000.0, p.PesoTotal)
	assert.Equal(t, 2000.0, p.PesoMedio)
	assert.Equal(t, 10.0, *p.CVPct)
	assert.Equal(t, 66.7, *p.UniformidadePct)

	// Itens com quantidade 1 tambem sao ave a ave.
	p, err = MontarPesagem(model.Lote{}.ID, dia(21), dto.CreatePesagemRequest{Items: []dto.PesagemItemRequest{{Quantidade: 1, PesoG: 1000}, {Quantidade: 1, PesoG: 1200}}})
	require.NoError(t, err)
	assert.Equal(t, model.PesagemAveAAve, p.Metodo)
	assert.NotNil(t, p.CVPct)

	// Em grupo: 2 baldes (10 aves 11.000 g e 10 aves 12.000 g) -> PM 1.150 g, sem CV.
	p, err = MontarPesagem(model.Lote{}.ID, dia(21), dto.CreatePesagemRequest{Items: []dto.PesagemItemRequest{{Quantidade: 10, PesoG: 11000}, {Quantidade: 10, PesoG: 12000}}})
	require.NoError(t, err)
	assert.Equal(t, model.PesagemGrupo, p.Metodo)
	assert.Equal(t, 1150.0, p.PesoMedio)
	assert.Nil(t, p.CVPct)
	assert.Nil(t, p.UniformidadePct)

	// Metodo grupo explicito com itens unitarios: sem CV.
	p, err = MontarPesagem(model.Lote{}.ID, dia(21), dto.CreatePesagemRequest{Metodo: "grupo", Items: []dto.PesagemItemRequest{{Quantidade: 1, PesoG: 1000}, {Quantidade: 1, PesoG: 1200}}})
	require.NoError(t, err)
	assert.Equal(t, model.PesagemGrupo, p.Metodo)
	assert.Nil(t, p.CVPct)

	// DOM-018: peso em kg por engano (2,85 -> 2 g/3 g) e recusado.
	_, err = MontarPesagem(model.Lote{}.ID, dia(21), dto.CreatePesagemRequest{PesosG: []int{2, 3}})
	var ed *ErroDominio
	require.ErrorAs(t, err, &ed)
	assert.Equal(t, CodePesagemInvalida, ed.Code)
	_, err = MontarPesagem(model.Lote{}.ID, dia(21), dto.CreatePesagemRequest{})
	require.ErrorAs(t, err, &ed)
	_, err = MontarPesagem(model.Lote{}.ID, dia(21), dto.CreatePesagemRequest{PesosG: []int{2000}, Items: []dto.PesagemItemRequest{{Quantidade: 1, PesoG: 2000}}})
	require.ErrorAs(t, err, &ed)
	_, err = MontarPesagem(model.Lote{}.ID, dia(21), dto.CreatePesagemRequest{Metodo: "ave_a_ave", Items: []dto.PesagemItemRequest{{Quantidade: 5, PesoG: 9000}}})
	require.ErrorAs(t, err, &ed)
}
