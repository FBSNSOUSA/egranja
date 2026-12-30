package server

import (
	"net/http"
	"strings"
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// pushOps envia operacoes de sync e devolve os resultados.
func (e *env) pushOps(ator string, ops ...map[string]interface{}) []map[string]interface{} {
	e.t.Helper()
	lista := make([]interface{}, 0, len(ops))
	for _, op := range ops {
		lista = append(lista, op)
	}
	r := e.do("POST", "/api/v1/sync/push", ator, map[string]interface{}{"device_id": uuid.New().String(), "ops": lista})
	require.Equal(e.t, http.StatusOK, r.Code, string(r.Body))
	out := []map[string]interface{}{}
	for _, x := range r.data(e.t)["results"].([]interface{}) {
		out = append(out, x.(map[string]interface{}))
	}
	return out
}

func syncOp(entity string, id uuid.UUID, payload map[string]interface{}) map[string]interface{} {
	return map[string]interface{}{"op_id": uuid.New(), "entity": entity, "action": "upsert", "id": id, "payload": payload}
}

// Onda A (D103, D104, D105, D107): formacao do lote pelas origens, recebimento
// com mortos na chegada fora da mortalidade, vacina do incubatorio e GTA de
// entrada pelo sync.
func TestAlojamento_FormacaoRecebimentoVacinaEGTAEntrada(t *testing.T) {
	e := newEnv(t)
	lote := e.seed.LoteAtivoA
	ls := s(lote)
	base := "/api/v1/lotes/" + ls
	require.NoError(t, e.db.Exec(`DELETE FROM lote_origens WHERE lote_id = ?`, lote).Error)
	require.NoError(t, e.db.Exec(`DELETE FROM lote_recebimentos WHERE lote_id = ?`, lote).Error)

	var mortasAntes int
	require.NoError(t, e.db.Raw(`SELECT COALESCE(sum(quantidade), 0) FROM mortalidades WHERE lote_id = ? AND deleted_at IS NULL`, lote).Scan(&mortasAntes).Error)
	var l model.Lote
	require.NoError(t, e.db.First(&l, "id = ?", lote).Error)
	dia := l.DataAlojamento.Format("2006-01-02")
	vespera := l.DataAlojamento.AddDate(0, 0, -1).Format("2006-01-02")

	o1, o2, rec := uuid.New(), uuid.New(), uuid.New()
	res := e.pushOps(atorA,
		syncOp("lote_origem", o1, map[string]interface{}{"lote_id": ls, "incubatorio": "Jacarezinho", "lote_recria": "R-12",
			"recria_global_gap": true, "quantidade_programada": 10000, "quantidade_alojada": 10000, "idade_matriz_semanas": 42,
			"linhagem_codigo": "RO_95TM1", "sexo": "Femea"}),
		syncOp("lote_origem", o2, map[string]interface{}{"lote_id": ls, "incubatorio": "Ipiguá",
			"quantidade_alojada": 8640, "linhagem_codigo": "RO_95TM1", "sexo": "Femea"}),
		syncOp("lote_recebimento", rec, map[string]interface{}{"lote_id": ls, "carregamento_em": vespera + "T15:00",
			"temp_pinteira_carregamento": 28, "chegada_em": dia + "T02:30", "temp_pinteira_chegada": 25,
			"pessoas_descarregamento": 3, "temp_aviario": 32, "peso_medio_pinto_g": 47, "mortos_chegada": 15,
			"uniformidade": "bom", "aspecto": "regular", "racao_comedouro": true, "campanulas_ligadas": true,
			"agua_bebedouro": true, "placa": "ay6-3679", "motorista": "Joao"}),
	)
	for _, r := range res {
		require.Equal(t, "applied", r["status"], "%v", r)
	}

	// Soma das origens menos os mortos na chegada; tipo e linhagem derivados.
	require.NoError(t, e.db.First(&l, "id = ?", lote).Error)
	assert.Equal(t, 18640-15, l.Quantidade)
	assert.Equal(t, "Femea", l.Tipo)
	require.NotNil(t, l.Linhagem)
	assert.Equal(t, "Ross 308", *l.Linhagem, "RO_95TM1 vira a curva Ross 308 (a validar)")
	assert.Equal(t, 47.0, l.PesoInicialG)

	// DOA fora da mortalidade (D104).
	var mortasDepois int
	require.NoError(t, e.db.Raw(`SELECT COALESCE(sum(quantidade), 0) FROM mortalidades WHERE lote_id = ? AND deleted_at IS NULL`, lote).Scan(&mortasDepois).Error)
	assert.Equal(t, mortasAntes, mortasDepois)
	lr := e.do("GET", base, atorA, nil)
	require.Equal(t, http.StatusOK, lr.Code)
	assert.EqualValues(t, mortasAntes, lr.data(t)["mortalidade_total"])
	assert.EqualValues(t, 18625-mortasAntes, lr.data(t)["aves_vivas"])

	// Resumo da formacao e alertas do recebimento (limiares a validar).
	r := e.do("GET", base+"/formacao", atorA, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	d := r.data(t)
	assert.Len(t, d["origens"], 2)
	tot := d["totais"].(map[string]interface{})
	assert.EqualValues(t, 18640, tot["quantidade_alojada"])
	assert.EqualValues(t, 15, tot["mortos_chegada"])
	assert.EqualValues(t, 18625, tot["aves_alojadas"])
	rc := d["recebimento"].(map[string]interface{})
	assert.EqualValues(t, 690, rc["tempo_transporte_min"])
	assert.EqualValues(t, 3, rc["queda_pinteira_c"])
	assert.Equal(t, "AY63679", rc["placa"])
	alertas := rc["alertas"].([]interface{})
	assert.Contains(t, alertas, "transporte_longo")
	assert.Contains(t, alertas, "queda_temperatura_pinteira")
	assert.NotContains(t, alertas, "aviario_frio")

	// Origem de machos pela REST: o lote vira Misto.
	r = e.do("POST", base+"/origens", atorA, map[string]interface{}{"incubatorio": "Sarapuí", "quantidade_alojada": 1000, "sexo": "Macho"})
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	o3 := r.data(t)["id"].(string)
	require.NoError(t, e.db.First(&l, "id = ?", lote).Error)
	assert.Equal(t, 19625, l.Quantidade)
	assert.Equal(t, "Misto", l.Tipo)
	// Visualizadora nao altera a formacao.
	assert.Equal(t, http.StatusForbidden, e.do("POST", base+"/origens", atorVis, map[string]interface{}{"incubatorio": "X", "quantidade_alojada": 1, "sexo": "Macho"}).Code)

	// Excluir a origem pelo sync recalcula o lote.
	res = e.pushOps(atorA, map[string]interface{}{"op_id": uuid.New(), "entity": "lote_origem", "action": "delete", "id": o3})
	require.Equal(t, "applied", res[0]["status"], "%v", res[0])
	require.NoError(t, e.db.First(&l, "id = ?", lote).Error)
	assert.Equal(t, 18625, l.Quantidade)
	assert.Equal(t, "Femea", l.Tipo)

	// Mortos na chegada iguais as alojadas: recusado.
	r = e.do("PUT", base+"/recebimento", atorA, map[string]interface{}{"mortos_chegada": 18640})
	assert.Equal(t, http.StatusUnprocessableEntity, r.Code, string(r.Body))
	// O PUT edita o recebimento existente (um por lote).
	r = e.do("PUT", base+"/recebimento", atorA, map[string]interface{}{"mortos_chegada": 40, "temp_aviario": 28})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Equal(t, s(rec), r.data(t)["id"])
	assert.Contains(t, r.data(t)["alertas"], "aviario_frio")
	require.NoError(t, e.db.First(&l, "id = ?", lote).Error)
	assert.Equal(t, 18600, l.Quantidade)

	// Vacina do incubatorio ligada a uma origem, pelo sync.
	vac := uuid.New()
	res = e.pushOps(atorA, syncOp("vacinacao", vac, map[string]interface{}{"lote_id": ls, "data": vespera, "vacina": "Vaxxitek HVT+IBD",
		"local": "incubatorio", "lote_origem_id": o1, "dose": "0,2 mL", "fabricante": "Boehringer", "tipo_produto": "vacina"}))
	require.Equal(t, "applied", res[0]["status"], "%v", res[0])
	r = e.do("GET", base+"/vacinacoes", atorA, nil)
	require.Equal(t, http.StatusOK, r.Code)
	assert.Contains(t, string(r.Body), `"local":"incubatorio"`)
	assert.Contains(t, string(r.Body), "Vaxxitek")
	// Origem de outro lote e recusada.
	res = e.pushOps(atorA, syncOp("vacinacao", uuid.New(), map[string]interface{}{"lote_id": s(e.seed.LoteAtivoB), "data": vespera,
		"vacina": "Bouba suave", "lote_origem_id": o1}))
	assert.NotEqual(t, "applied", res[0]["status"])

	// GTA de entrada pelo sync: sem data de abate e sem regra de carencia.
	require.NoError(t, e.db.Exec(`INSERT INTO medicamentos (lote_id, data_inicio, medicamento, periodo_carencia_dias) VALUES (?, ?, 'Enrofloxacina', 7)`,
		lote, l.DataAlojamento).Error)
	gta := uuid.New()
	res = e.pushOps(atorA, syncOp("gta", gta, map[string]interface{}{"lote_id": ls, "direcao": "entrada", "numero": "PR 167292 AF",
		"procedencia_nome": "Seara Alimentos", "procedencia_estabelecimento": "Incubatório", "data_emissao": vespera,
		"femeas": 18640, "machos": 0, "data_abate": "2030-01-01", "vacinacoes": []map[string]string{{"vacina": "Marek", "data": vespera}}}))
	require.Equal(t, "applied", res[0]["status"], "%v", res[0])
	var abate *string
	var direcao string
	require.NoError(t, e.db.Raw(`SELECT direcao, data_abate::text FROM gtas WHERE id = ?`, gta).Row().Scan(&direcao, &abate))
	assert.Equal(t, "entrada", direcao)
	assert.Nil(t, abate)
	// A saida pelo sync continua com a regra de carencia (sem justificativa: recusa).
	res = e.pushOps(atorA, syncOp("gta", uuid.New(), map[string]interface{}{"lote_id": ls, "direcao": "saida", "destino_nome": "Frigorífico",
		"quantidade": 100, "data_abate": l.DataPrevistaAbate.Format("2006-01-02")}))
	assert.Equal(t, "rejected", res[0]["status"])
	assert.Equal(t, "LOTE_EM_CARENCIA", res[0]["error"].(map[string]interface{})["code"])

	// O resumo da GTA separa as direcoes.
	r = e.do("GET", base+"/gta", atorA, nil)
	require.Equal(t, http.StatusOK, r.Code)
	assert.Contains(t, string(r.Body), `"direcao":"entrada"`)

	// Pull traz as entidades novas.
	r = e.do("GET", "/api/v1/sync/pull?limit=1000", atorA, nil)
	require.Equal(t, http.StatusOK, r.Code)
	for _, ent := range []string{`"lote_origem"`, `"lote_recebimento"`, `"vacinacao"`, `"gta"`} {
		assert.True(t, strings.Contains(string(r.Body), ent), "pull sem %s", ent)
	}
}

// D102: identificacao na integradora na granja, no galpao e no lote.
func TestAlojamento_IdentificacaoIntegradora(t *testing.T) {
	e := newEnv(t)
	g := "/api/v1/granjas/" + s(e.seed.GranjaA)
	r := e.do("PATCH", g, atorA, map[string]interface{}{"nome": "Sítio Bicudos", "cidade": "Jacuí", "estado": "mg",
		"telefone": "(35) 99999-1234", "integradora_nome": "Seara", "codigo_parceiro": "30876042612", "codigo_estabelecimento_oesa": "MG-123"})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	d := r.data(t)
	assert.Equal(t, "(35) 99999-1234", d["telefone"])
	assert.Equal(t, "30876042612", d["codigo_parceiro"])
	assert.Equal(t, "MG", d["estado"])
	assert.Equal(t, http.StatusForbidden, e.do("PATCH", g, atorVis, map[string]interface{}{"nome": "X"}).Code)

	r = e.do("POST", "/api/v1/galpaos", atorA, map[string]interface{}{"granja_id": e.seed.GranjaA, "nome": "Aviário 3", "numero_aviario": "3"})
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	assert.Equal(t, "3", r.data(t)["numero_aviario"])
	galpao := r.data(t)["id"].(string)

	// Lote novo: cama padrao 1 no galpao vazio; o tecnico tem de ser tecnico.
	lote := map[string]interface{}{"galpao_id": galpao, "data_alojamento": "2026-12-09", "data_prevista_abate": "2027-01-20",
		"quantidade": 18000, "tipo": "Femea", "codigo_integradora": "2609"}
	r = e.do("POST", "/api/v1/lotes", atorA, lote)
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	assert.Equal(t, "2609", r.data(t)["codigo_integradora"])
	assert.EqualValues(t, 1, r.data(t)["cama_ciclo"])
	lote["tecnico_id"] = e.seed.Usuarios[seed.Produtor1.Email] // produtor, nao tecnico
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", "/api/v1/lotes", atorA, lote).Code)
}
