package server

import (
	"net/http"
	"strings"
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Onda B1 (D110, D111): tipo de baixa validado pela causa, os 4 contadores da
// ficha pelo sync e a grade semanal em JSON e CSV.
func TestFichaB1_MortalidadeTipoBaixaEGrade(t *testing.T) {
	e := newEnv(t)
	lote := e.seed.LoteAtivoA
	ls := s(lote)
	base := "/api/v1/lotes/" + ls
	var l model.Lote
	require.NoError(t, e.db.First(&l, "id = ?", lote).Error)
	require.NoError(t, e.db.Exec(`DELETE FROM mortalidades WHERE lote_id = ?`, lote).Error)
	d1 := l.DataAlojamento.AddDate(0, 0, 1).Format("2006-01-02")
	d9 := l.DataAlojamento.AddDate(0, 0, 9).Format("2006-01-02")

	// REST: locomotor aceita os dois tipos; refugo so eliminado.
	r := created(t, e.do("POST", base+"/mortalidades", atorA, map[string]interface{}{
		"data": d1, "quantidade": 4, "causa": "Problemas Locomotores", "tipo_baixa": "eliminado"}))
	assert.Equal(t, "eliminado", r["tipo_baixa"])
	assert.Equal(t, "locomotor", r["grupo_ficha"])
	r = created(t, e.do("POST", base+"/mortalidades", atorA, map[string]interface{}{"data": d1, "quantidade": 2, "causa": "Refugo"}))
	assert.Equal(t, "eliminado", r["tipo_baixa"], "sem tipo, refugo vira eliminado")
	ruim := expect(t, e.do("POST", base+"/mortalidades", atorA, map[string]interface{}{
		"data": d1, "quantidade": 1, "causa": "Refugo", "tipo_baixa": "natural"}), http.StatusUnprocessableEntity)
	assert.Equal(t, "TIPO_BAIXA_INVALIDO", ruim.errCode(t))

	// Sync: lancamento rapido (natural, caquetico, eliminado outros).
	res := e.pushOps(atorA,
		syncOp("mortalidade", uuid.New(), map[string]interface{}{"lote_id": ls, "data": d1, "quantidade": 10, "causa": "Natural", "tipo_baixa": "natural"}),
		syncOp("mortalidade", uuid.New(), map[string]interface{}{"lote_id": ls, "data": d9, "quantidade": 3, "causa": "Caquetico", "tipo_baixa": "eliminado"}),
		syncOp("mortalidade", uuid.New(), map[string]interface{}{"lote_id": ls, "data": d9, "quantidade": 1, "tipo_baixa": "eliminado"}),
		syncOp("mortalidade", uuid.New(), map[string]interface{}{"lote_id": ls, "data": d9, "quantidade": 1, "causa": "Ascite", "tipo_baixa": "eliminado"}),
	)
	for _, x := range res[:3] {
		require.Equal(t, "applied", x["status"], "%v", x)
	}
	assert.Equal(t, "rejected", res[3]["status"])
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM mortalidades WHERE lote_id = ? AND causa = 'Eliminado Outros' AND tipo_baixa = 'eliminado'`, lote))

	// Indicadores usam o tipo de baixa.
	ind := e.do("GET", base+"/indicadores", atorA, nil).data(t)
	assert.EqualValues(t, 10, ind["eliminacoes"])
	assert.EqualValues(t, 10, ind["mortes"])

	g := expect(t, e.do("GET", base+"/relatorio/mortalidade-semanal", atorA, nil), http.StatusOK).data(t)
	assert.Equal(t, "aves_alojadas", g["denominador"])
	semanas := g["semanas"].([]interface{})
	require.GreaterOrEqual(t, len(semanas), 9)
	s1 := semanas[0].(map[string]interface{})
	linhas := s1["linhas"].([]interface{})
	assert.EqualValues(t, 10, linhas[0].(map[string]interface{})["dias"].([]interface{})[0])
	assert.EqualValues(t, 4, linhas[1].(map[string]interface{})["dias"].([]interface{})[0])
	assert.EqualValues(t, 2, linhas[2].(map[string]interface{})["dias"].([]interface{})[0])
	assert.EqualValues(t, 16, s1["total_semana"])
	s2 := semanas[1].(map[string]interface{})
	assert.EqualValues(t, 3, s2["linhas"].([]interface{})[2].(map[string]interface{})["dias"].([]interface{})[1])
	assert.EqualValues(t, 1, s2["linhas"].([]interface{})[3].(map[string]interface{})["dias"].([]interface{})[1])
	assert.EqualValues(t, 20, s2["acumulado"])

	csv := expect(t, e.do("GET", base+"/relatorio/mortalidade-semanal?formato=csv", atorA, nil), http.StatusOK)
	assert.True(t, strings.Contains(string(csv.Body), "Eliminado: refugos/caquéticos"))

	// O operador ve a ficha.
	e.addOperador()
	expect(t, e.do("GET", base+"/relatorio/mortalidade-semanal", atorOperador, nil), http.StatusOK)
}

// D112, D113: movimentos de racao com NF digitada e entre criadores, balanco
// no formato da ficha e retirada para consumo proprio (REST e sync).
func TestFichaB1_RacaoBalancoERetiradas(t *testing.T) {
	e := newEnv(t)
	lote := e.seed.LoteAtivoA
	ls := s(lote)
	base := "/api/v1/lotes/" + ls
	var l model.Lote
	require.NoError(t, e.db.First(&l, "id = ?", lote).Error)
	dia := l.DataAlojamento.AddDate(0, 0, 2).Format("2006-01-02")
	var tipo string
	require.NoError(t, e.db.Raw(`SELECT id::text FROM tipos_racao WHERE nome = 'Finalizacao'`).Row().Scan(&tipo))

	// Recebimento da fabrica exige tipo de racao.
	sem := expect(t, e.do("POST", base+"/feed_receipts", atorA, map[string]interface{}{
		"data_recebimento": dia, "quantidade_kg": 1000}), http.StatusUnprocessableEntity)
	assert.Equal(t, "TIPO_RACAO_OBRIGATORIO", sem.errCode(t))
	r := created(t, e.do("POST", base+"/feed_receipts", atorA, map[string]interface{}{
		"data_recebimento": dia, "quantidade_kg": 1000, "tipo_racao_id": tipo, "nf_numero": " 92338 ", "nf_serie": "1"}))
	assert.Equal(t, "recebimento_fabrica", r["movimento"])
	assert.Equal(t, "92338", r["nf_numero"])
	// Entre criadores exige o parceiro.
	expect(t, e.do("POST", base+"/feed_receipts", atorA, map[string]interface{}{
		"movimento": "transferido_criador", "data_recebimento": dia, "quantidade_kg": 300}), http.StatusUnprocessableEntity)
	created(t, e.do("POST", base+"/feed_receipts", atorA, map[string]interface{}{
		"movimento": "transferido_criador", "data_recebimento": dia, "quantidade_kg": 300, "contraparte_nome": "Maria Souza"}))
	res := e.pushOps(atorA, syncOp("recebimento_racao", uuid.New(), map[string]interface{}{"lote_id": ls,
		"movimento": "recebido_criador", "data_recebimento": dia, "quantidade_kg": 200, "tipo_racao_nome": "finalizacao",
		"contraparte_nome": "João Lima", "contraparte_codigo": "3087"}))
	require.Equal(t, "applied", res[0]["status"], "%v", res[0])

	// Consumo com tipo de racao final.
	created(t, e.do("POST", base+"/feed_consumptions", atorA, map[string]interface{}{"data": dia, "quantidade_kg": 50, "tipo_racao_id": tipo}))

	// Retirada para consumo proprio: REST e sync; reduz aves vivas, nao e mortalidade.
	indAntes := e.do("GET", base+"/indicadores", atorA, nil).data(t)
	e.addOperador()
	created(t, e.do("POST", base+"/retiradas", atorOperador, map[string]interface{}{"data": dia, "quantidade": 5}))
	ret := uuid.New()
	res = e.pushOps(atorA, syncOp("retirada_aves", ret, map[string]interface{}{"lote_id": ls, "data": dia, "quantidade": 7, "observacao": "visita"}))
	require.Equal(t, "applied", res[0]["status"], "%v", res[0])
	excesso := e.pushOps(atorA, syncOp("retirada_aves", uuid.New(), map[string]interface{}{"lote_id": ls, "data": dia, "quantidade": 1000000}))
	assert.Equal(t, "rejected", excesso[0]["status"])
	ind := e.do("GET", base+"/indicadores", atorA, nil).data(t)
	assert.EqualValues(t, 12, ind["aves_retiradas"])
	assert.Equal(t, indAntes["mortalidade_total"], ind["mortalidade_total"])
	assert.Equal(t, indAntes["viabilidade"], ind["viabilidade"])
	assert.EqualValues(t, indAntes["aves_vivas"].(float64)-12, ind["aves_vivas"])

	b := expect(t, e.do("GET", base+"/racao/balanco", atorA, nil), http.StatusOK).data(t)
	assert.EqualValues(t, 12, b["frangos_consumo_proprio"])
	assert.EqualValues(t, 300, b["transferido_criadores_kg"])
	assert.EqualValues(t, 200, b["recebido_criadores_kg"])
	assert.Equal(t, "registros_diarios", b["consumo_fonte"])
	assert.Equal(t, dia, b["data_inicio_racao_final"])
	assert.Equal(t, "derivada", b["data_inicio_racao_final_fonte"])
	assert.Len(t, b["transferidos_criadores"], 1)

	// Inicio da racao final informado.
	f := expect(t, e.do("PATCH", base+"/ficha", atorA, map[string]interface{}{"data_inicio_racao_final": dia, "perfil_pesagem": "leve"}), http.StatusOK).data(t)
	assert.Equal(t, "leve", f["perfil_pesagem"])
	b = e.do("GET", base+"/racao/balanco", atorA, nil).data(t)
	assert.Equal(t, "informada", b["data_inicio_racao_final_fonte"])
	assert.Equal(t, http.StatusForbidden, e.do("PATCH", base+"/ficha", atorOperador, map[string]interface{}{"perfil_pesagem": "pesado"}).Code)

	// Exclusao da retirada pela REST.
	lista := expect(t, e.do("GET", base+"/retiradas", atorA, nil), http.StatusOK).data(t)
	assert.EqualValues(t, 12, lista["total"])
	expect(t, e.do("DELETE", "/api/v1/retiradas-aves/"+s(ret), atorA, nil), http.StatusNoContent)
	assert.EqualValues(t, 5, e.do("GET", base+"/retiradas", atorA, nil).data(t)["total"])
}

// D115 a D117: idade programada na pesagem, planejado x realizado e lembretes.
func TestFichaB1_PesagemProgramadaELembretes(t *testing.T) {
	e := newEnv(t)
	lote := e.seed.LoteAtivoA
	ls := s(lote)
	base := "/api/v1/lotes/" + ls
	var l model.Lote
	require.NoError(t, e.db.First(&l, "id = ?", lote).Error)

	// O PATCH da ficha gera os lembretes do perfil (8 idades).
	expect(t, e.do("PATCH", base+"/ficha", atorA, map[string]interface{}{"perfil_pesagem": "pesado"}), http.StatusOK)
	assert.EqualValues(t, 8, e.count(`SELECT count(*) FROM tarefas WHERE lote_id = ? AND titulo LIKE 'Pesagem programada:%' AND deleted_at IS NULL`, lote))
	// Idempotente; trocar o perfil troca os pendentes.
	expect(t, e.do("PATCH", base+"/ficha", atorA, map[string]interface{}{"perfil_pesagem": "leve"}), http.StatusOK)
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM tarefas WHERE lote_id = ? AND titulo = 'Pesagem programada: 23 dias' AND deleted_at IS NULL`, lote))
	assert.EqualValues(t, 0, e.count(`SELECT count(*) FROM tarefas WHERE lote_id = ? AND titulo = 'Pesagem programada: 56 dias' AND deleted_at IS NULL`, lote))

	d7 := l.DataAlojamento.AddDate(0, 0, 7).Format("2006-01-02")
	p := created(t, e.do("POST", base+"/pesagens", atorA, map[string]interface{}{"data": d7, "idade_programada": 7,
		"items": []map[string]interface{}{{"quantidade": 10, "peso_g": 1900}}}))
	assert.EqualValues(t, 7, p["idade_programada"])
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM tarefas WHERE lote_id = ? AND titulo = 'Pesagem programada: 7 dias' AND status = 'concluida'`, lote))

	// Pelo sync tambem conclui.
	d14 := l.DataAlojamento.AddDate(0, 0, 14).Format("2006-01-02")
	res := e.pushOps(atorA, syncOp("pesagem", uuid.New(), map[string]interface{}{"lote_id": ls, "data": d14, "idade_programada": 14,
		"items": []map[string]interface{}{{"quantidade": 10, "peso_g": 5000}}}))
	require.Equal(t, "applied", res[0]["status"], "%v", res[0])
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM tarefas WHERE lote_id = ? AND titulo = 'Pesagem programada: 14 dias' AND status = 'concluida'`, lote))

	rel := expect(t, e.do("GET", base+"/relatorio/pesagem-programada", atorA, nil), http.StatusOK).data(t)
	assert.Equal(t, "leve", rel["perfil"])
	assert.Equal(t, "informado", rel["perfil_fonte"])
	linhas := rel["linhas"].([]interface{})
	require.Len(t, linhas, 8)
	l7 := linhas[0].(map[string]interface{})
	assert.Equal(t, "realizada", l7["situacao"])
	assert.Equal(t, "informada", l7["vinculo"])
	assert.EqualValues(t, 190, l7["peso_medio_g"])
	assert.NotNil(t, l7["ca"])
	assert.NotEmpty(t, l7["ca_fonte"])

	// Idade programada fora da faixa.
	expect(t, e.do("POST", base+"/pesagens", atorA, map[string]interface{}{"data": d7, "idade_programada": 99,
		"items": []map[string]interface{}{{"quantidade": 10, "peso_g": 1900}}}), http.StatusUnprocessableEntity)
}
