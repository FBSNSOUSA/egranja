package server

import (
	"bytes"
	"net/http"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Testes de integracao do dominio zootecnico (P2-A) com Postgres real, pelo
// roteador de producao e com o seed de desenvolvimento.

func (e *env) lote(id interface{}) model.Lote {
	e.t.Helper()
	var l model.Lote
	require.NoError(e.t, e.db.First(&l, "id = ?", id).Error)
	return l
}

func ymd(t time.Time) string { return t.Format("2006-01-02") }

// Caso F + D25 + DOM-016: causas do app aceitas, causa invalida, data fora do
// lote e baixa maior que as aves vivas.
func TestDominio_RegistroDeMortalidade(t *testing.T) {
	e := newEnv(t)
	l := e.lote(e.seed.LoteAtivoA)
	url := "/api/v1/lotes/" + s(l.ID) + "/mortalidades"
	data := ymd(l.DataAlojamento.AddDate(0, 0, 3))

	res := e.do("POST", url, atorA, map[string]interface{}{"data": data, "quantidade": 3, "causa": "Natural"})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	assert.Equal(t, "Natural", res.data(t)["causa"])
	assert.Equal(t, "natural", res.data(t)["tipo_baixa"])

	res = e.do("POST", url, atorA, map[string]interface{}{"data": data, "quantidade": 2, "causa": "Descarte"})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	assert.Equal(t, "Descarte", res.data(t)["causa"])
	assert.Equal(t, model.TipoBaixaElimin, res.data(t)["tipo_baixa"], "descarte e eliminado (D25, D110)")

	// Eliminacao entra na mortalidade total e na viabilidade (D25).
	ind := e.do("GET", "/api/v1/lotes/"+s(l.ID)+"/indicadores", atorA, nil).data(t)
	assert.GreaterOrEqual(t, ind["eliminacoes"].(float64), 2.0)

	res = e.do("POST", url, atorA, map[string]interface{}{"data": data, "quantidade": 1, "causa": "Gripe inventada"})
	assert.Equal(t, http.StatusUnprocessableEntity, res.Code)
	assert.Equal(t, "CAUSA_MORTALIDADE_INVALIDA", res.errCode(t))

	res = e.do("POST", url, atorA, map[string]interface{}{"data": ymd(l.DataAlojamento.AddDate(0, 0, -1)), "quantidade": 1})
	assert.Equal(t, http.StatusUnprocessableEntity, res.Code)
	assert.Equal(t, "DATA_FORA_DO_LOTE", res.errCode(t))

	res = e.do("POST", url, atorA, map[string]interface{}{"data": ymd(time.Now().AddDate(0, 0, 3)), "quantidade": 1})
	assert.Equal(t, "DATA_FORA_DO_LOTE", res.errCode(t), "data futura")

	res = e.do("POST", url, atorA, map[string]interface{}{"data": data, "quantidade": l.Quantidade})
	assert.Equal(t, http.StatusUnprocessableEntity, res.Code)
	assert.Equal(t, "MORTALIDADE_EXCEDE_AVES_VIVAS", res.errCode(t))
}

// D24 + DOM-018: pesagem ave a ave em gramas, com CV e uniformidade, e os
// indicadores na data da pesagem (D21).
func TestDominio_PesagemAveAAveEIndicadores(t *testing.T) {
	e := newEnv(t)
	l := e.lote(e.seed.LoteAtivoA)
	data := ymd(l.DataAlojamento.AddDate(0, 0, 21))
	res := e.do("POST", "/api/v1/lotes/"+s(l.ID)+"/pesagens", atorA, map[string]interface{}{
		"data": data, "pesos_g": []int{1100, 1155, 1045, 1265, 935, 1100},
	})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	d := res.data(t)
	assert.Equal(t, "ave_a_ave", d["metodo"])
	assert.Equal(t, 6600.0, d["peso_total_g"])
	assert.Equal(t, 1100.0, d["peso_medio_g"])
	assert.Equal(t, 10.0, d["cv_pct"])           // DP 110 / 1100
	assert.Equal(t, 66.7, d["uniformidade_pct"]) // 4 de 6 em 990-1210
	assert.Equal(t, 21.0, d["idade_dias"])
	assert.Equal(t, 1116.0, d["peso_padrao_g"])
	assert.Equal(t, -1.4, d["desvio_pct"]) // (1100 - 1116)/1116

	// Peso em kg por engano e recusado (DOM-018).
	res = e.do("POST", "/api/v1/lotes/"+s(l.ID)+"/pesagens", atorA, map[string]interface{}{"data": data, "pesos_g": []int{2, 3}})
	assert.Equal(t, "PESAGEM_INVALIDA", res.errCode(t))

	res = e.do("GET", "/api/v1/lotes/"+s(l.ID)+"/indicadores", atorTec, nil)
	require.Equal(t, http.StatusOK, res.Code)
	ind := res.data(t)
	assert.Equal(t, "America/Sao_Paulo", ind["timezone"])
	assert.NotNil(t, ind["idade_pesagem"])
	assert.NotNil(t, ind["cv_pct"], "a ultima pesagem do seed e ave a ave")
	assert.NotNil(t, ind["ica"])
	assert.NotNil(t, ind["iep"])
	assert.NotNil(t, ind["classificacao_iep"])
	assert.Equal(t, "Cobb 500 - curva mista", ind["curva_referencia"])
	assert.NotNil(t, ind["dias_estoque_racao"])
	assert.NotNil(t, ind["relacao_agua_racao"])
	assert.NotNil(t, ind["densidade_aves_m2"])
}

// D22 + D26 + GO-005: fechamento em transacao, carencia bloqueia sem
// justificativa, sobra gravada e transferida ao proximo lote do galpao.
func TestDominio_FinalizarLote(t *testing.T) {
	e := newEnv(t)
	l := e.lote(e.seed.LoteAtivoA)
	url := "/api/v1/lotes/" + s(l.ID) + "/finalizar"
	dataFim := l.DataAlojamento.AddDate(0, 0, 20)

	// Medicamento terminado no dia 18 com 7 dias de carencia: liberacao no dia 25 > abate no dia 20.
	fimMed, car := l.DataAlojamento.AddDate(0, 0, 18), 7
	require.NoError(t, e.db.Create(&model.Medicamento{LoteID: l.ID, DataInicio: l.DataAlojamento.AddDate(0, 0, 14),
		DataFim: &fimMed, Medicamento: "Enrofloxacina", PeriodoCarenciaDias: &car}).Error)

	var vivas int64
	e.db.Raw(`SELECT ? - COALESCE(SUM(quantidade),0) FROM mortalidades WHERE lote_id = ? AND data <= ?`, l.Quantidade, l.ID, dataFim).Scan(&vivas)
	body := map[string]interface{}{
		"data_finalizacao": ymd(dataFim), "aves_entregues": vivas - 10, "peso_entregue_g": (vivas - 10) * 950,
		"sobra_racao_kg": 800.5, "transferir_sobra": true,
	}

	// Visualizadora nao finaliza.
	assert.Equal(t, http.StatusForbidden, e.do("PATCH", url, atorVis, body).Code)

	res := e.do("PATCH", url, atorA, body)
	require.Equal(t, http.StatusConflict, res.Code, string(res.Body))
	assert.Equal(t, "LOTE_EM_CARENCIA", res.errCode(t))
	assert.Equal(t, "ativo", e.lote(l.ID).Status, "nada gravado sem justificativa")

	body["aves_entregues"] = vivas + 1
	body["justificativa_carencia"] = "Laudo do veterinario autorizando o abate."
	res = e.do("PATCH", url, atorA, body)
	assert.Equal(t, "AVES_ENTREGUES_EXCEDE_VIVAS", res.errCode(t))

	// Gera alertas ativos para conferir que o fechamento os resolve.
	e.do("GET", "/api/v1/lotes/"+s(l.ID)+"/alertas", atorA, nil)

	body["aves_entregues"] = vivas - 10
	res = e.do("PATCH", url, atorA, body)
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	f := res.data(t)["fechamento"].(map[string]interface{})
	assert.Equal(t, 950.0, f["peso_medio_entregue_g"])
	assert.Equal(t, 800.5, f["sobra_racao_kg"])
	assert.Equal(t, 20.0, f["idade_dias"])
	assert.NotNil(t, f["ca"])
	assert.NotNil(t, f["iep"])
	assert.Equal(t, "Laudo do veterinario autorizando o abate.", f["carencia_justificativa"])
	var eventos int64
	e.db.Table("rastreabilidade_chain").Where("lote_id = ? AND evento = ?", l.ID, "finalizacao").Count(&eventos)
	assert.Equal(t, int64(1), eventos, "evento da trilha gravado na transacao do fechamento")
	assert.Nil(t, res.data(t)["sobra_transferida_para"], "sem outro lote ativo no galpao: transferencia pendente")

	fin := e.lote(l.ID)
	assert.Equal(t, "finalizado", fin.Status)
	assert.True(t, fin.SobraTransferir)
	var sobras, ativos int64
	e.db.Model(&model.FeedReceipt{}).Where("lote_id = ? AND movimento = 'sobra_final'", l.ID).Count(&sobras)
	e.db.Model(&model.AlertaRegistro{}).Where("lote_id = ? AND status = 'ativo'", l.ID).Count(&ativos)
	assert.Equal(t, int64(1), sobras)
	assert.Zero(t, ativos, "fechamento resolve os alertas")

	// Lote finalizado e somente leitura (DOM-016) e nao finaliza de novo.
	res = e.do("POST", "/api/v1/lotes/"+s(l.ID)+"/mortalidades", atorA, map[string]interface{}{"data": ymd(dataFim), "quantidade": 1})
	assert.Equal(t, http.StatusConflict, res.Code)
	assert.Equal(t, "LOTE_FINALIZADO", res.errCode(t))
	assert.Equal(t, "LOTE_FINALIZADO", e.do("PATCH", url, atorA, body).errCode(t))

	// Indicadores do finalizado trazem o fechamento oficial.
	res = e.do("GET", "/api/v1/lotes/"+s(l.ID)+"/indicadores", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.NotNil(t, res.data(t)["fechamento"])

	// Novo lote no mesmo galpao recebe a sobra como sobra_lote_anterior.
	res = e.do("POST", "/api/v1/lotes", atorA, map[string]interface{}{
		"galpao_id": s(l.GalpaoID), "data_alojamento": ymd(time.Now()), "data_prevista_abate": ymd(time.Now().AddDate(0, 0, 42)),
		"quantidade": 20000, "tipo": "Misto", "linhagem": "Cobb 500",
	})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	novoID := res.data(t)["id"]
	var rem model.FeedReceipt
	require.NoError(t, e.db.Where("lote_id = ? AND movimento = 'sobra_lote_anterior'", novoID).First(&rem).Error)
	assert.Equal(t, 800.5, rem.QuantidadeKg)
	assert.Equal(t, novoID, s(*e.lote(l.ID).SobraTransferidaLoteID))

	// PDF real do fechamento (REQ-004).
	req := e.do("GET", "/api/v1/lotes/"+s(l.ID)+"/relatorio/fechamento?format=pdf", atorTec, nil)
	require.Equal(t, http.StatusOK, req.Code)
	assert.True(t, bytes.HasPrefix(req.Body, []byte("%PDF-")))
}

// §4.10: alertas gravados com historico; avaliar de novo nao duplica.
func TestDominio_AlertasGravados(t *testing.T) {
	e := newEnv(t)
	l := e.lote(e.seed.LoteAtivoA)
	// 2% das aves hoje: mortalidade diaria critica.
	hoje := model.DataCivil(time.Now(), model.LocationOrDefault(""))
	require.NoError(t, e.db.Create(&model.Mortalidade{LoteID: l.ID, Data: hoje, Quantidade: 500, Causa: "Infecciosa"}).Error)

	res := e.do("GET", "/api/v1/lotes/"+s(l.ID)+"/alertas", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	var achou bool
	for _, a := range res.json(t)["data"].([]interface{}) {
		m := a.(map[string]interface{})
		if m["tipo"] == "mortalidade_diaria" {
			achou = true
			assert.Equal(t, "CRITICA", m["prioridade"])
			assert.NotEmpty(t, m["id"])
		}
	}
	assert.True(t, achou, string(res.Body))

	e.do("GET", "/api/v1/lotes/"+s(l.ID)+"/alertas", atorTec, nil)
	var n int64
	e.db.Model(&model.AlertaRegistro{}).Where("lote_id = ? AND tipo = 'mortalidade_diaria'", l.ID).Count(&n)
	assert.Equal(t, int64(1), n, "a segunda avaliacao atualiza, nao duplica")

	// A condicao some -> alerta resolvido no historico.
	require.NoError(t, e.db.Where("lote_id = ? AND data = ? AND quantidade = 500", l.ID, hoje).Delete(&model.Mortalidade{}).Error)
	e.do("GET", "/api/v1/lotes/"+s(l.ID)+"/alertas", atorA, nil)
	res = e.do("GET", "/api/v1/lotes/"+s(l.ID)+"/alertas/historico", atorVis, nil)
	require.Equal(t, http.StatusOK, res.Code)
	var resolvido bool
	for _, a := range res.json(t)["data"].([]interface{}) {
		m := a.(map[string]interface{})
		if m["tipo"] == "mortalidade_diaria" {
			resolvido = m["status"] == "resolvido" && m["resolvido_em"] != nil
		}
	}
	assert.True(t, resolvido, string(res.Body))
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/lotes/"+s(l.ID)+"/alertas/historico", atorB, nil).Code)
}

// D27: fuso por granja no cadastro.
func TestDominio_FusoDaGranja(t *testing.T) {
	e := newEnv(t)
	res := e.do("POST", "/api/v1/granjas", atorA, map[string]interface{}{"nome": "Granja MT", "timezone": "America/Cuiaba"})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	assert.Equal(t, "America/Cuiaba", res.data(t)["timezone"])

	res = e.do("POST", "/api/v1/granjas", atorA, map[string]interface{}{"nome": "Granja X", "timezone": "Marte/Olympus"})
	assert.Equal(t, http.StatusUnprocessableEntity, res.Code)

	res = e.do("POST", "/api/v1/granjas", atorA, map[string]interface{}{"nome": "Granja padrao"})
	assert.Equal(t, model.FusoPadrao, res.data(t)["timezone"])
}

// DOM-024 / DOM-025: relatorios em ordem crescente, benchmark com curva diaria.
func TestDominio_RelatoriosEBenchmark(t *testing.T) {
	e := newEnv(t)
	l := e.lote(e.seed.LoteAtivoA)
	res := e.do("GET", "/api/v1/lotes/"+s(l.ID)+"/relatorio/mortalidade", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	pts := res.json(t)["data"].([]interface{})
	require.NotEmpty(t, pts)
	ant, acum := "", 0.0
	for _, p := range pts {
		m := p.(map[string]interface{})
		assert.Greater(t, m["data"].(string), ant)
		assert.GreaterOrEqual(t, m["acumulado"].(float64), acum)
		ant, acum = m["data"].(string), m["acumulado"].(float64)
	}

	res = e.do("GET", "/api/v1/lotes/"+s(l.ID)+"/relatorio/pesagens", atorA, nil)
	pes := res.json(t)["data"].([]interface{})
	require.NotEmpty(t, pes)
	assert.NotNil(t, pes[0].(map[string]interface{})["peso_padrao_g"])
	assert.NotNil(t, pes[0].(map[string]interface{})["cv_pct"])

	res = e.do("GET", "/api/v1/lotes/"+s(l.ID)+"/relatorio/conversao", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.NotEmpty(t, res.data(t)["pontos"])

	res = e.do("GET", "/api/v1/benchmarks/Cobb%20500?ate_dia=42", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	b := res.data(t)
	assert.Equal(t, "a validar", b["status"])
	assert.Len(t, b["diario"], 43)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/benchmarks/Hubbard", atorA, nil).Code)

	res = e.do("GET", "/api/v1/lotes/"+s(e.seed.LoteFinalA)+"/relatorio/fechamento", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.NotNil(t, res.data(t)["oficial"], "o seed fecha o lote pelo servico (D22)")
}
