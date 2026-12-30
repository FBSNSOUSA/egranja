package server

import (
	"net/http"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Onda B2 (D118): leitura do hidrometro com consumo derivado da leitura
// anterior, recalculado quando chega leitura fora de ordem ou sai uma leitura.
func TestFichaB2_HidrometroConsumoDerivado(t *testing.T) {
	e := newEnv(t)
	lote := e.seed.LoteAtivoA
	ls := s(lote)
	require.NoError(t, e.db.Exec(`DELETE FROM water_consumptions WHERE lote_id = ?`, lote).Error)
	dia := func(n int) string { return e.diaDoLote(lote, n) }
	lido := func(n int) string { return dia(n) + "T07:00:00-03:00" }
	leit := func(id uuid.UUID, n int, m3 float64) map[string]interface{} {
		return syncOp("consumo_agua", id, map[string]interface{}{"lote_id": ls, "data": dia(n), "leitura_hidrometro_m3": m3, "lido_em": lido(n)})
	}
	qtd := func(id uuid.UUID) *float64 {
		var q *float64
		require.NoError(t, e.db.Raw(`SELECT quantidade_litros FROM water_consumptions WHERE id = ?`, id).Row().Scan(&q))
		return q
	}
	l1, l2, l3 := uuid.New(), uuid.New(), uuid.New()
	// Dia 1 e dia 3 primeiro; o dia 2 chega depois (outro aparelho, offline).
	for _, r := range e.pushOps(atorA, leit(l1, 1, 1500), leit(l3, 3, 1509.5)) {
		require.Equal(t, "applied", r["status"], "%v", r)
	}
	assert.Nil(t, qtd(l1), "primeira leitura nao tem consumo")
	assert.InDelta(t, 9500, *qtd(l3), 0.001)
	require.Equal(t, "applied", e.pushOps(atorA, leit(l2, 2, 1504.25))[0]["status"])
	assert.InDelta(t, 4250, *qtd(l2), 0.001)
	assert.InDelta(t, 5250, *qtd(l3), 0.001, "a leitura seguinte e recalculada")

	// Leitura menor que a anterior e recusada; com troca de hidrometro, aceita e sem consumo.
	ruim := e.pushOps(atorA, leit(uuid.New(), 4, 10))[0]
	assert.Equal(t, "rejected", ruim["status"])
	assert.Equal(t, "LEITURA_HIDROMETRO_INVALIDA", ruim["error"].(map[string]interface{})["code"])
	troca := syncOp("consumo_agua", uuid.New(), map[string]interface{}{"lote_id": ls, "data": dia(4),
		"leitura_hidrometro_m3": 10, "lido_em": lido(4), "troca_hidrometro": true})
	require.Equal(t, "applied", e.pushOps(atorA, troca)[0]["status"])
	assert.Nil(t, qtd(troca["id"].(uuid.UUID)))

	// Excluir a leitura do meio recalcula a seguinte.
	del := map[string]interface{}{"op_id": uuid.New(), "entity": "consumo_agua", "action": "delete", "id": l2}
	require.Equal(t, "applied", e.pushOps(atorA, del)[0]["status"])
	assert.InDelta(t, 9500, *qtd(l3), 0.001)

	// REST: litros direto continua aceito; leitura tambem.
	base := "/api/v1/lotes/" + ls + "/water_consumptions"
	r := created(t, e.do("POST", base, atorA, map[string]interface{}{"data": dia(5), "quantidade_litros": 1200}))
	assert.EqualValues(t, 1200, r["quantidade_litros"])
	r = created(t, e.do("POST", base, atorA, map[string]interface{}{"data": dia(5), "leitura_hidrometro_m3": 12.5, "lido_em": lido(5)}))
	assert.InDelta(t, 2500, r["quantidade_litros"].(float64), 0.001)
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", base, atorA, map[string]interface{}{"data": dia(5)}).Code)

	// Indicadores e lista ignoram a leitura sem consumo.
	expect(t, e.do("GET", "/api/v1/lotes/"+ls+"/indicadores", atorA, nil), http.StatusOK)
	expect(t, e.do("GET", base, atorA, nil), http.StatusOK)

	// Horario fixo de leitura do galpao (D119): so quem gerencia muda.
	gp := "/api/v1/galpoes/" + s(e.seed.GalpaoA1) + "/agua/hora-leitura"
	assert.Equal(t, "07:30", expect(t, e.do("PATCH", gp, atorA, map[string]interface{}{"hora": "07:30"}), http.StatusOK).data(t)["hora_leitura_agua"])
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("PATCH", gp, atorA, map[string]interface{}{"hora": "25:00"}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("PATCH", gp, atorVis, map[string]interface{}{"hora": "08:00"}).Code)
}

// D120: pH e acao corretiva no cloro; faixa de pH por granja.
func TestFichaB2_CloroComPH(t *testing.T) {
	e := newEnv(t)
	galpao := "/api/v1/galpoes/" + s(e.seed.GalpaoA1) + "/agua"
	r := created(t, e.do("POST", galpao+"/cloro", atorA, map[string]interface{}{"ponto": "caixa", "ppm": 2, "ph": 8.4,
		"acao_corretiva": "Ajustado o dosador de ácido"}))
	assert.Equal(t, "verde", r["semaforo"])
	assert.Equal(t, "vermelho", r["semaforo_ph"])
	assert.Equal(t, true, r["fora_da_faixa"])
	assert.Equal(t, "Ajustado o dosador de ácido", r["acao_corretiva"])
	var cond string
	require.NoError(t, e.db.Raw(`SELECT condicao FROM alertas WHERE lote_id = ? AND tipo = 'cloro_fora_faixa' AND status = 'ativo'`,
		e.seed.LoteAtivoA).Row().Scan(&cond))
	assert.Contains(t, cond, "pH acima")

	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", galpao+"/cloro", atorA, map[string]interface{}{"ponto": "caixa", "ppm": 2, "ph": 15}).Code)

	// Faixa de pH da granja (a validar): com 6-9, a mesma medicao fica verde.
	fx := "/api/v1/granjas/" + s(e.seed.GranjaA) + "/agua/faixas"
	expect(t, e.do("PATCH", fx, atorA, map[string]interface{}{"ph_min": 6, "ph_max": 9}), http.StatusOK)
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("PATCH", fx, atorA, map[string]interface{}{"ph_min": 9.5}).Code)
	res := expect(t, e.do("GET", galpao+"/resumo", atorA, nil), http.StatusOK).data(t)
	assert.EqualValues(t, 9, res["faixa_max_ph"])
	ult := res["ultima_medicao_por_ponto"].(map[string]interface{})["caixa"].(map[string]interface{})
	assert.Equal(t, "verde", ult["semaforo_ph"])

	// Pelo sync, com o operador.
	e.addOperador()
	op := syncOp("medicao_cloro", uuid.New(), map[string]interface{}{"galpao_id": s(e.seed.GalpaoA1), "ponto": "ponta_linha", "ppm": 0.4, "ph": 6.8})
	res2 := e.pushOps(atorOperador, op)[0]
	require.Equal(t, "applied", res2["status"], "%v", res2)
	assert.EqualValues(t, 6.8, res2["record"].(map[string]interface{})["ph"])
}

// D121: medicamento completo pelo sync (o operador registra), liberacao da
// carencia e validade vencida; D122: produtos quimicos.
func TestFichaB2_MedicamentosEProdutosQuimicos(t *testing.T) {
	e := newEnv(t)
	lote := e.seed.LoteAtivoA
	ls := s(lote)
	base := "/api/v1/lotes/" + ls
	e.addOperador()
	dia := func(n int) string { return e.diaDoLote(lote, n) }

	med := uuid.New()
	res := e.pushOps(atorOperador, syncOp("medicamento", med, map[string]interface{}{
		"lote_id": ls, "data_inicio": dia(3), "data_fim": dia(5), "medicamento": "Amoxicilina", "quantidade": 2.5,
		"unidade": "kg", "partida": "AMX-2611", "dosagem": "20 mg/kg", "validade": dia(4), "periodo_carencia_dias": 3,
		"veterinario_nome": "Dra. Ana", "veterinario_crmv": "CRMV-PR 12345", "prescricao": "Receita 88",
	}))[0]
	require.Equal(t, "applied", res["status"], "%v", res)
	rec := res["record"].(map[string]interface{})
	assert.Equal(t, "AMX-2611", rec["partida"])
	assert.Equal(t, "CRMV-PR 12345", rec["veterinario_crmv"])

	lista := list(t, expect(t, e.do("GET", base+"/medicamentos", atorA, nil), http.StatusOK))
	require.Len(t, lista, 1)
	m := lista[0].(map[string]interface{})
	assert.Equal(t, true, m["validade_vencida"], "venceu antes do fim da administracao")
	assert.Equal(t, dia(8), m["liberacao_em"].(string)[:10])
	assert.Equal(t, false, m["em_carencia"])

	// Quantidade sem unidade e data de fim antes do inicio sao recusadas.
	ruim := e.pushOps(atorOperador, syncOp("medicamento", uuid.New(), map[string]interface{}{
		"lote_id": ls, "data_inicio": dia(3), "data_fim": dia(1), "medicamento": "X"}))[0]
	assert.Equal(t, "rejected", ruim["status"])

	// Veterinario cadastrado: nome e registro vem do usuario.
	var vet uuid.UUID
	require.NoError(t, e.db.Raw(`SELECT id FROM usuarios WHERE tipo = 'tecnico' ORDER BY created_at LIMIT 1`).Row().Scan(&vet))
	require.NoError(t, e.db.Exec(`UPDATE usuarios SET registro_profissional = 'CRMV-SC 999' WHERE id = ?`, vet).Error)
	r := created(t, e.do("POST", base+"/medicamentos", atorOperador, map[string]interface{}{
		"data_inicio": dia(6), "medicamento": "Vitamina", "veterinario_id": vet}))
	assert.Equal(t, "CRMV-SC 999", r["veterinario_crmv"])

	// Excluir pelo sync tira o medicamento da lista e da carencia.
	del := map[string]interface{}{"op_id": uuid.New(), "entity": "medicamento", "action": "delete", "id": med}
	require.Equal(t, "applied", e.pushOps(atorOperador, del)[0]["status"])
	assert.Len(t, list(t, e.do("GET", base+"/medicamentos", atorA, nil)), 1)

	// Visualizador nao registra.
	assert.Equal(t, http.StatusForbidden, e.do("POST", base+"/medicamentos", atorVis, map[string]interface{}{"data_inicio": dia(6), "medicamento": "Y"}).Code)

	// Produtos quimicos: sync e REST.
	pq := uuid.New()
	res = e.pushOps(atorOperador, syncOp("produto_quimico", pq, map[string]interface{}{
		"lote_id": ls, "data": dia(-1), "produto": "Glutaraldeído", "quantidade": 3, "unidade": "L", "partida": "G1", "diluicao": "1:200"}))[0]
	require.Equal(t, "applied", res["status"], "%v", res)
	assert.Equal(t, "desinfeccao", res["record"].(map[string]interface{})["finalidade"])
	semUnidade := e.pushOps(atorOperador, syncOp("produto_quimico", uuid.New(), map[string]interface{}{
		"lote_id": ls, "data": dia(1), "produto": "X", "quantidade": 3}))[0]
	assert.Equal(t, "rejected", semUnidade["status"])
	created(t, e.do("POST", base+"/produtos-quimicos", atorA, map[string]interface{}{"data": dia(2), "produto": "Detergente", "finalidade": "limpeza"}))
	itens := list(t, expect(t, e.do("GET", base+"/produtos-quimicos", atorTec, nil), http.StatusOK))
	assert.Len(t, itens, 4, "2 do seed + 2 novos")
	expect(t, e.do("DELETE", "/api/v1/produtos-quimicos/"+pq.String(), atorOperador, nil), http.StatusNoContent)
	assert.Len(t, list(t, e.do("GET", base+"/produtos-quimicos", atorA, nil)), 3)
	assert.Equal(t, http.StatusNotFound, e.do("DELETE", "/api/v1/produtos-quimicos/"+pq.String(), atorB, nil).Code)
}

// D123, D124: grafico de ambiente sobre a faixa de conforto, com IoT quando
// nao ha registro manual, e as acoes por equipamento.
func TestFichaB2_AmbienteFaixaIoTEAcoes(t *testing.T) {
	e := newEnv(t)
	lote := e.seed.LoteAtivoA
	ls := s(lote)
	base := "/api/v1/lotes/" + ls
	var l model.Lote
	require.NoError(t, e.db.First(&l, "id = ?", lote).Error)
	// Dia 3 sem registro manual, com IoT do galpao.
	d3 := l.DataAlojamento.AddDate(0, 0, 3)
	require.NoError(t, e.db.Exec(`DELETE FROM registros_ambientais WHERE lote_id = ? AND data IN (?, ?)`, lote, d3, d3.AddDate(0, 0, 1)).Error)
	hora := time.Date(d3.Year(), d3.Month(), d3.Day(), 15, 0, 0, 0, time.UTC)
	require.NoError(t, e.db.Exec(`INSERT INTO iot_agregados_hora (galpao_id, sensor_tipo, hora, media, minimo, maximo, contagem)
	    VALUES (?, 'temperatura', ?, 30, 25.2, 34.1, 60), (?, 'umidade', ?, 60, 48, 75, 60)`, l.GalpaoID, hora, l.GalpaoID, hora).Error)

	e.addOperador()
	acao := syncOp("acao_ambiente", uuid.New(), map[string]interface{}{"lote_id": ls, "data": e.diaDoLote(lote, 3), "equipamento": "exaustor", "motivo": "temperatura_alta"})
	require.Equal(t, "applied", e.pushOps(atorOperador, acao)[0]["status"])
	ruim := e.pushOps(atorOperador, syncOp("acao_ambiente", uuid.New(), map[string]interface{}{"lote_id": ls, "data": e.diaDoLote(lote, 3), "equipamento": "geladeira"}))[0]
	assert.Equal(t, "rejected", ruim["status"])
	// Manual tambem pelo operador (D123).
	amb := syncOp("ambiencia", uuid.New(), map[string]interface{}{"lote_id": ls, "data": e.diaDoLote(lote, 4), "temperatura_min": 18, "temperatura_max": 24, "umidade_min": 52, "umidade_max": 60})
	require.Equal(t, "applied", e.pushOps(atorOperador, amb)[0]["status"])

	a := expect(t, e.do("GET", base+"/ambiente", atorA, nil), http.StatusOK).data(t)
	assert.Equal(t, true, a["limiares_a_validar_pelo_veterinario"])
	assert.EqualValues(t, 55, a["ur_referencia"])
	dias := a["dias"].([]interface{})
	require.GreaterOrEqual(t, len(dias), 57)
	d0 := dias[0].(map[string]interface{})
	assert.EqualValues(t, 30, d0["faixa_min"])
	assert.EqualValues(t, 32, d0["faixa_max"])
	assert.ElementsMatch(t, []interface{}{"cortina", "ventilador"}, d0["acoes"], "acoes do seed")
	dia3 := dias[3].(map[string]interface{})
	assert.Equal(t, "iot", dia3["fonte"])
	assert.EqualValues(t, 34.1, dia3["temp_max"])
	assert.Equal(t, "acima", dia3["desvio_temperatura"])
	assert.Equal(t, "alta", dia3["desvio_umidade"])
	assert.Contains(t, dia3["acoes"], "exaustor")
	assert.Contains(t, dia3["sugestoes"], "ventilador")
	dia4 := dias[4].(map[string]interface{})
	assert.Equal(t, "manual", dia4["fonte"])
	assert.Equal(t, "abaixo", dia4["desvio_temperatura"])
	assert.Contains(t, dia4["sugestoes"], "aquecedor")
	d30 := dias[30].(map[string]interface{})
	assert.EqualValues(t, 20, d30["faixa_min"])
	assert.EqualValues(t, 24, d30["faixa_max"])
	assert.Equal(t, http.StatusNotFound, e.do("GET", base+"/ambiente", atorB, nil).Code)
}

// D125: intervalo entre lotes com galpao, silo e caixa d'agua juntos (a caixa
// vem da etapa do ciclo ou da higienizacao), e observacoes do parceiro.
func TestFichaB2_IntervaloEObservacoes(t *testing.T) {
	e := newEnv(t)
	lote := e.seed.LoteAtivoA
	ls := s(lote)
	base := "/api/v1/lotes/" + ls
	var l model.Lote
	require.NoError(t, e.db.First(&l, "id = ?", lote).Error)

	iv := expect(t, e.do("GET", base+"/intervalo", atorA, nil), http.StatusOK).data(t)
	assert.ElementsMatch(t, []interface{}{"galpao", "silo", "caixa_agua"}, iv["pendentes"])

	aloj := l.DataAlojamento
	for _, x := range []struct {
		etapa, alvo string
		dia         int
	}{{"limpeza", "galpao", -10}, {"desinfeccao", "galpao", -8}, {"desinfeccao", "silo", -7}} {
		require.NoError(t, e.db.Exec(`INSERT INTO galpao_ciclo_etapas (id, galpao_id, etapa, alvo, data, produto) VALUES (?, ?, ?, ?, ?, 'Glutaraldeído')`,
			uuid.New(), l.GalpaoID, x.etapa, x.alvo, aloj.AddDate(0, 0, x.dia)).Error)
	}
	require.NoError(t, e.db.Exec(`INSERT INTO higienizacoes_caixa (id, galpao_id, data, produto) VALUES (?, ?, ?, 'Cloro 10%')`,
		uuid.New(), l.GalpaoID, aloj.AddDate(0, 0, -5)).Error)
	iv = expect(t, e.do("GET", base+"/intervalo", atorTec, nil), http.StatusOK).data(t)
	assert.Empty(t, iv["pendentes"])
	assert.Equal(t, aloj.AddDate(0, 0, -8).Format("2006-01-02"), iv["desinfeccao_galpao"])
	assert.Equal(t, aloj.AddDate(0, 0, -7).Format("2006-01-02"), iv["desinfeccao_silo"])
	assert.Equal(t, aloj.AddDate(0, 0, -5).Format("2006-01-02"), iv["desinfeccao_caixa_agua"])
	assert.Equal(t, "higienizacao", iv["caixa_agua_fonte"])
	assert.ElementsMatch(t, []interface{}{"Cloro 10%", "Glutaraldeído"}, iv["produtos"])

	// Observacoes do parceiro (PATCH da ficha; vazio limpa).
	r := expect(t, e.do("PATCH", base+"/ficha", atorA, map[string]interface{}{"observacoes_parceiro": "Faltou energia no dia 12."}), http.StatusOK).data(t)
	assert.Equal(t, "Faltou energia no dia 12.", r["observacoes_parceiro"])
	var obs *string
	require.NoError(t, e.db.Raw(`SELECT observacoes_parceiro FROM lotes WHERE id = ?`, lote).Row().Scan(&obs))
	require.NotNil(t, obs)
	expect(t, e.do("PATCH", base+"/ficha", atorA, map[string]interface{}{"observacoes_parceiro": ""}), http.StatusOK)
	require.NoError(t, e.db.Raw(`SELECT observacoes_parceiro FROM lotes WHERE id = ?`, lote).Row().Scan(&obs))
	assert.Nil(t, obs)
	assert.Equal(t, http.StatusForbidden, e.do("PATCH", base+"/ficha", atorVis, map[string]interface{}{"observacoes_parceiro": "x"}).Code)
}
