package server

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Testes de integracao do sync offline-first (P2-B) com Postgres real e o
// roteador de producao: idempotencia, reenvio, conflito, dois aparelhos,
// tombstone, delta e BOLA (SEC-022).

func init() {
	// Sem janela de assentamento: o teste le logo depois de escrever.
	service.SyncPullSettle = 0
}

type opResult struct {
	OpID          string                 `json:"op_id"`
	Entity        string                 `json:"entity"`
	ID            string                 `json:"id"`
	Status        string                 `json:"status"`
	Conflict      bool                   `json:"conflict"`
	ServerVersion string                 `json:"server_version"`
	Record        map[string]interface{} `json:"record"`
	Error         *struct {
		Code    string                 `json:"code"`
		Message string                 `json:"message"`
		Details map[string]interface{} `json:"details"`
	} `json:"error"`
}

type change struct {
	Entity    string                 `json:"entity"`
	ID        string                 `json:"id"`
	Deleted   bool                   `json:"deleted"`
	UpdatedAt string                 `json:"updated_at"`
	Record    map[string]interface{} `json:"record"`
}

type pullResp struct {
	Changes []change `json:"changes"`
	Cursor  string   `json:"cursor"`
	HasMore bool     `json:"has_more"`
	Granjas []string `json:"granjas"`
}

func op(entity, action string, id uuid.UUID, payload map[string]interface{}) map[string]interface{} {
	m := map[string]interface{}{
		"op_id":     uuid.NewString(),
		"entity":    entity,
		"action":    action,
		"id":        id.String(),
		"client_ts": time.Now().UTC().Format(time.RFC3339),
	}
	if payload != nil {
		m["payload"] = payload
	}
	return m
}

func withBase(o map[string]interface{}, base string) map[string]interface{} {
	o["base_version"] = base
	return o
}

func (e *env) push(ator string, device uuid.UUID, ops ...map[string]interface{}) []opResult {
	e.t.Helper()
	r := e.do("POST", "/api/v1/sync/push", ator, map[string]interface{}{"device_id": device.String(), "ops": ops})
	require.Equal(e.t, http.StatusOK, r.Code, string(r.Body))
	var body struct {
		Data struct {
			Results []opResult `json:"results"`
		} `json:"data"`
	}
	require.NoError(e.t, json.Unmarshal(r.Body, &body))
	require.Len(e.t, body.Data.Results, len(ops))
	return body.Data.Results
}

func (e *env) pull(ator, cursor string, limit int) pullResp {
	e.t.Helper()
	q := url.Values{}
	if cursor != "" {
		q.Set("cursor", cursor)
	}
	if limit > 0 {
		q.Set("limit", fmt.Sprint(limit))
	}
	r := e.do("GET", "/api/v1/sync/pull?"+q.Encode(), ator, nil)
	require.Equal(e.t, http.StatusOK, r.Code, string(r.Body))
	var body struct {
		Data pullResp `json:"data"`
	}
	require.NoError(e.t, json.Unmarshal(r.Body, &body))
	return body.Data
}

// pullAll consome todas as paginas a partir do cursor.
func (e *env) pullAll(ator, cursor string) ([]change, string) {
	var all []change
	for i := 0; i < 50; i++ {
		p := e.pull(ator, cursor, 0)
		all = append(all, p.Changes...)
		cursor = p.Cursor
		if !p.HasMore {
			return all, cursor
		}
	}
	e.t.Fatal("pull sem fim")
	return nil, ""
}

func (e *env) count(sql string, args ...interface{}) int64 {
	e.t.Helper()
	var n int64
	require.NoError(e.t, e.db.Raw(sql, args...).Scan(&n).Error)
	return n
}

func mortPayload(lote uuid.UUID, data string, qtd int) map[string]interface{} {
	return map[string]interface{}{"lote_id": lote.String(), "data": data, "quantidade": qtd, "causa": "Refugo"}
}

func TestSyncIdempotenciaEReenvio(t *testing.T) {
	e := newEnv(t)
	dia := e.diaDoLote(e.seed.LoteAtivoA, 3)
	dev := uuid.New()
	id := uuid.New()
	o := op("mortalidade", "upsert", id, mortPayload(e.seed.LoteAtivoA, dia, 3))

	first := e.push(atorA, dev, o)[0]
	require.Equal(t, "applied", first.Status, first.Error)
	assert.Equal(t, id.String(), first.ID)
	assert.Equal(t, float64(3), first.Record["quantidade"])
	assert.NotEmpty(t, first.ServerVersion)

	// Reenvio (ex.: timeout depois do commit): nada e gravado de novo.
	again := e.push(atorA, dev, o)[0]
	assert.Equal(t, "duplicate", again.Status)
	assert.Equal(t, id.String(), again.ID)
	assert.Equal(t, float64(3), again.Record["quantidade"])

	// O mesmo op_id repetido no mesmo envio tambem e aplicado uma vez so.
	o2 := op("consumo_racao", "upsert", uuid.New(), map[string]interface{}{"lote_id": e.seed.LoteAtivoA.String(), "data": dia, "quantidade_kg": 12.5})
	res := e.push(atorA, dev, o2, o2)
	assert.Equal(t, "applied", res[0].Status)
	assert.Equal(t, "duplicate", res[1].Status)

	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM mortalidades WHERE id = ?`, id))
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM feed_consumptions WHERE id = ?`, o2["id"]))
	assert.EqualValues(t, 2, e.count(`SELECT count(*) FROM sync_ops WHERE usuario_id = ?`, e.seed.Usuarios[seed.Produtor1.Email]))

	// O registro aparece na API REST com o UUID do aparelho.
	r := e.do("GET", "/api/v1/lotes/"+s(e.seed.LoteAtivoA)+"/mortalidades?page_size=100", atorA, nil)
	require.Equal(t, http.StatusOK, r.Code)
	assert.Contains(t, string(r.Body), id.String())
}

func TestSyncRejeicoesNaoSaoGravadas(t *testing.T) {
	e := newEnv(t)
	dia := e.diaDoLote(e.seed.LoteAtivoA, 3)
	dev := uuid.New()
	id := uuid.New()
	bad := op("mortalidade", "upsert", id, mortPayload(e.seed.LoteAtivoA, dia, 0))
	r := e.push(atorA, dev, bad)[0]
	assert.Equal(t, "rejected", r.Status)
	assert.Equal(t, "VALIDATION_ERROR", r.Error.Code)

	// Corrigido no aparelho e reenviado com o mesmo op_id: e aplicado.
	bad["payload"] = mortPayload(e.seed.LoteAtivoA, dia, 2)
	assert.Equal(t, "applied", e.push(atorA, dev, bad)[0].Status)

	// Erros de protocolo.
	res := e.push(atorA, dev,
		op("galinha", "upsert", uuid.New(), map[string]interface{}{}),
		op("granja", "upsert", e.seed.GranjaA, map[string]interface{}{"nome": "x"}),
		op("mortalidade", "apagar", uuid.New(), nil),
		op("lote", "delete", e.seed.LoteAtivoA, nil),
		op("mortalidade", "upsert", uuid.New(), map[string]interface{}{"data": dia, "quantidade": 1}),
		op("mortalidade", "upsert", uuid.New(), map[string]interface{}{"lote_id": e.seed.LoteAtivoA.String(), "data": "20/11/2026", "quantidade": 1}),
		op("ambiencia", "upsert", uuid.New(), map[string]interface{}{"lote_id": e.seed.LoteAtivoA.String(), "data": dia, "umidade_max": 140}),
	)
	codes := []string{}
	for _, x := range res {
		require.Equal(t, "rejected", x.Status)
		codes = append(codes, x.Error.Code)
	}
	assert.Equal(t, []string{"ENTIDADE_DESCONHECIDA", "ENTIDADE_SOMENTE_LEITURA", "VALIDATION_ERROR",
		"EXCLUSAO_NAO_PERMITIDA", "VALIDATION_ERROR", "VALIDATION_ERROR", "VALIDATION_ERROR"}, codes)

	// Limites do envio.
	assert.Equal(t, http.StatusBadRequest, e.do("POST", "/api/v1/sync/push", atorA, map[string]interface{}{"ops": []interface{}{}}).Code)
	many := make([]map[string]interface{}, service.SyncMaxOpsPorPush+1)
	for i := range many {
		many[i] = op("mortalidade", "upsert", uuid.New(), mortPayload(e.seed.LoteAtivoA, dia, 1))
	}
	assert.Equal(t, http.StatusRequestEntityTooLarge, e.do("POST", "/api/v1/sync/push", atorA, map[string]interface{}{"ops": many}).Code)
	assert.Equal(t, http.StatusUnauthorized, e.do("POST", "/api/v1/sync/push", "", map[string]interface{}{"ops": many[:1]}).Code)
}

func TestSyncConflitoUltimoAEscreverVence(t *testing.T) {
	e := newEnv(t)
	devA, devB := uuid.New(), uuid.New()
	id := uuid.New()
	lote := e.seed.LoteAtivoA
	dia := e.diaDoLote(lote, 3)

	created := e.push(atorA, devA, op("mortalidade", "upsert", id, mortPayload(lote, dia, 2)))[0]
	require.Equal(t, "applied", created.Status)
	v1 := created.ServerVersion

	// Aparelho A edita sobre v1: sem conflito.
	editA := e.push(atorA, devA, withBase(op("mortalidade", "upsert", id, mortPayload(lote, dia, 5)), v1))[0]
	require.Equal(t, "applied", editA.Status)
	assert.False(t, editA.Conflict)

	// Aparelho B (o mesmo produtor em outro celular) ainda viu v1 e edita: o
	// ultimo a chegar ao servidor vence e o conflito fica registrado (D31).
	editB := e.push(atorA, devB, withBase(op("mortalidade", "upsert", id, mortPayload(lote, dia, 7)), v1))[0]
	require.Equal(t, "applied", editB.Status)
	assert.True(t, editB.Conflict)
	assert.Equal(t, float64(7), editB.Record["quantidade"])

	var log struct {
		Resolution  string
		Overwritten string
		Incoming    string
		DeviceID    uuid.UUID
	}
	require.NoError(t, e.db.Raw(`SELECT resolution, overwritten::text, incoming::text, device_id FROM sync_conflicts WHERE entity_id = ?`, id).Scan(&log).Error)
	assert.Equal(t, "lww", log.Resolution)
	assert.Contains(t, log.Overwritten, `"quantidade": 5`)
	assert.Contains(t, log.Incoming, `"quantidade": 7`)
	assert.Equal(t, devB, log.DeviceID)

	// O pai nao muda numa edicao.
	moved := e.push(atorA, devA, withBase(op("mortalidade", "upsert", id, mortPayload(e.seed.LoteFinalA, dia, 1)), editB.ServerVersion))[0]
	assert.Equal(t, "rejected", moved.Status)
	assert.Equal(t, "PAI_IMUTAVEL", moved.Error.Code)
}

func TestSyncDoisAparelhosSomamRegistrosDoDia(t *testing.T) {
	e := newEnv(t)
	devA, devB := uuid.New(), uuid.New()
	lote := e.seed.LoteAtivoA
	dia := e.diaDoLote(lote, 3)
	before := e.count(`SELECT COALESCE(sum(quantidade),0) FROM mortalidades WHERE lote_id = ? AND data = ?`, lote, dia)

	a := e.push(atorA, devA, op("mortalidade", "upsert", uuid.New(), mortPayload(lote, dia, 4)))[0]
	b := e.push(atorA, devB, op("mortalidade", "upsert", uuid.New(), mortPayload(lote, dia, 6)))[0]
	require.Equal(t, "applied", a.Status)
	require.Equal(t, "applied", b.Status)
	assert.False(t, a.Conflict || b.Conflict)
	assert.EqualValues(t, before+10, e.count(`SELECT sum(quantidade) FROM mortalidades WHERE lote_id = ? AND data = ?`, lote, dia))

	// Checklist e um por dia: o segundo aparelho e mesclado no do servidor,
	// recebe o id do servidor e o conflito vai para o log.
	itens := func(feito bool) []map[string]interface{} {
		return []map[string]interface{}{{"descricao": "Agua", "completado": feito}, {"descricao": "Racao", "completado": true}}
	}
	c1 := uuid.New()
	r1 := e.push(atorA, devA, op("checklist", "upsert", c1, map[string]interface{}{"lote_id": lote.String(), "data": "2026-10-01", "itens": itens(false)}))[0]
	require.Equal(t, "applied", r1.Status)
	assert.Equal(t, float64(50), r1.Record["porcentagem_conclusao"])
	r2 := e.push(atorA, devB, op("checklist", "upsert", uuid.New(), map[string]interface{}{"lote_id": lote.String(), "data": "2026-10-01", "itens": itens(true)}))[0]
	require.Equal(t, "applied", r2.Status)
	assert.True(t, r2.Conflict)
	assert.Equal(t, c1.String(), r2.ID, "devolve o id do servidor")
	assert.Equal(t, true, r2.Record["completado"])
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM checklists WHERE lote_id = ? AND data = '2026-10-01'`, lote))
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM sync_conflicts WHERE resolution = 'merge_mesmo_dia' AND entity_id = ?`, c1))
}

func TestSyncTombstone(t *testing.T) {
	e := newEnv(t)
	dev := uuid.New()
	id := uuid.New()
	lote := e.seed.LoteAtivoA
	dia := e.diaDoLote(lote, 3)
	_, cursor := e.pullAll(atorA, "")

	created := e.push(atorA, dev, op("consumo_agua", "upsert", id, map[string]interface{}{"lote_id": lote.String(), "data": dia, "quantidade_litros": 1500.75}))[0]
	require.Equal(t, "applied", created.Status)
	del := e.push(atorA, dev, withBase(op("consumo_agua", "delete", id, nil), created.ServerVersion))[0]
	require.Equal(t, "applied", del.Status)
	assert.NotNil(t, del.Record["deleted_at"])

	// Excluir de novo e idempotente; editar depois de excluido e recusado.
	assert.Equal(t, "applied", e.push(atorA, dev, op("consumo_agua", "delete", id, nil))[0].Status)
	edit := e.push(atorA, dev, op("consumo_agua", "upsert", id, map[string]interface{}{"lote_id": lote.String(), "data": dia, "quantidade_litros": 1}))[0]
	assert.Equal(t, "rejected", edit.Status)
	assert.Equal(t, "REGISTRO_EXCLUIDO", edit.Error.Code)
	assert.NotNil(t, edit.Record["deleted_at"], "o aparelho recebe o tombstone para apagar a copia local")

	// O pull propaga a exclusao (tombstone) para os outros aparelhos.
	changes, _ := e.pullAll(atorA, cursor)
	var tomb *change
	for i := range changes {
		if changes[i].ID == id.String() {
			tomb = &changes[i]
		}
	}
	require.NotNil(t, tomb)
	assert.True(t, tomb.Deleted)
	assert.Nil(t, tomb.Record)

	// A carga completa nao manda tombstones, e a API REST nao lista o excluido.
	full, _ := e.pullAll(atorA, "")
	for _, c := range full {
		assert.NotEqual(t, id.String(), c.ID)
	}
	r := e.do("GET", "/api/v1/lotes/"+s(lote)+"/water_consumptions?page_size=100", atorA, nil)
	require.Equal(t, http.StatusOK, r.Code)
	assert.NotContains(t, string(r.Body), id.String())

	// Excluir algo que nao existe: NOT_FOUND (igual a registro alheio).
	nf := e.push(atorA, dev, op("consumo_agua", "delete", uuid.New(), nil))[0]
	assert.Equal(t, "NOT_FOUND", nf.Error.Code)
}

func TestSyncPullDelta(t *testing.T) {
	e := newEnv(t)
	dia := e.diaDoLote(e.seed.LoteAtivoA, 3)
	dev := uuid.New()

	full, cursor := e.pullAll(atorA, "")
	byEntity := map[string]int{}
	for _, c := range full {
		byEntity[c.Entity]++
		assert.False(t, c.Deleted)
		require.NotNil(t, c.Record, c.Entity)
	}
	for _, ent := range []string{"granja", "galpao", "lote", "pesagem", "mortalidade", "consumo_racao", "consumo_agua", "recebimento_racao"} {
		assert.Positive(t, byEntity[ent], "carga completa sem %s", ent)
	}
	for _, c := range full {
		if c.Entity == "pesagem" {
			assert.NotEmpty(t, c.Record["items"], "pesagem vem com os itens")
		}
		if c.Entity == "lote" {
			assert.NotEmpty(t, c.Record["galpao_nome"])
		}
	}

	// Paginacao: limit pequeno percorre tudo na mesma ordem, sem repetir.
	seen := map[string]bool{}
	cur := ""
	for {
		p := e.pull(atorA, cur, 7)
		assert.LessOrEqual(t, len(p.Changes), 7)
		for _, c := range p.Changes {
			k := c.Entity + c.ID
			assert.False(t, seen[k], "repetido %s", k)
			seen[k] = true
		}
		cur = p.Cursor
		if !p.HasMore {
			break
		}
	}
	assert.Len(t, seen, len(full))

	// Sem mudancas: delta vazio e o cursor nao anda.
	empty := e.pull(atorA, cursor, 0)
	assert.Empty(t, empty.Changes)
	assert.Equal(t, cursor, empty.Cursor)

	// Mudanca nova (pelo sync ou pela API REST) aparece so no delta.
	m := e.push(atorA, dev, op("mortalidade", "upsert", uuid.New(), mortPayload(e.seed.LoteAtivoA, dia, 1)))[0]
	rest := e.do("POST", "/api/v1/lotes/"+s(e.seed.LoteAtivoA)+"/feed_consumptions", atorA, map[string]interface{}{"data": dia, "quantidade_kg": 30})
	require.Equal(t, http.StatusCreated, rest.Code, string(rest.Body))
	delta, _ := e.pullAll(atorA, cursor)
	ids := map[string]string{}
	for _, c := range delta {
		ids[c.ID] = c.Entity
	}
	assert.Equal(t, "mortalidade", ids[m.ID])
	assert.Len(t, delta, 2)

	// Cursor ilegivel.
	assert.Equal(t, http.StatusBadRequest, e.do("GET", "/api/v1/sync/pull?cursor=xx", atorA, nil).Code)
}

func TestSyncLoteCriadoOffline(t *testing.T) {
	e := newEnv(t)
	dev := uuid.New()
	lote := uuid.New()
	loteOp := op("lote", "upsert", lote, map[string]interface{}{
		"galpao_id": e.seed.GalpaoA2.String(), "data_alojamento": "2026-11-25", "data_prevista_abate": "2027-01-06",
		"quantidade": 18000, "tipo": "Misto", "linhagem": "Cobb 500",
	})
	// Lote e filhos no mesmo envio, na ordem causal (pai antes do filho).
	res := e.push(atorA, dev, loteOp,
		op("mortalidade", "upsert", uuid.New(), mortPayload(lote, "2026-11-26", 12)),
		op("pesagem", "upsert", uuid.New(), map[string]interface{}{"lote_id": lote.String(), "data": "2026-11-26",
			"items": []map[string]interface{}{{"quantidade": 10, "peso_g": 4500}, {"quantidade": 10, "peso_g": 4700}}}),
	)
	for _, r := range res {
		require.Equal(t, "applied", r.Status, r.Error)
	}
	assert.Equal(t, s(e.seed.Usuarios[seed.Produtor1.Email]), res[0].Record["usuario_id"], "dono da granja")
	assert.Equal(t, float64(460), res[2].Record["peso_medio_g"])
	assert.Equal(t, float64(9200), res[2].Record["peso_total_g"])
	assert.Equal(t, "grupo", res[2].Record["metodo"])
	assert.Len(t, res[2].Record["items"], 2)
	// D117: o lote criado offline ja nasce com os lembretes das pesagens (perfil pesado: abate aos 42 d).
	assert.EqualValues(t, 8, e.count(`SELECT count(*) FROM tarefas WHERE lote_id = ? AND titulo LIKE 'Pesagem programada:%'`, lote))

	r := e.do("GET", "/api/v1/lotes/"+s(lote), atorA, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.EqualValues(t, 12, r.data(t)["mortalidade_total"])

	// Edicao do lote e da pesagem (substitui os itens).
	edit := e.push(atorA, dev, withBase(op("lote", "upsert", lote, map[string]interface{}{
		"galpao_id": e.seed.GalpaoA2.String(), "data_alojamento": "2026-11-25", "data_prevista_abate": "2027-01-06",
		"quantidade": 18500, "tipo": "Misto",
	}), res[0].ServerVersion))[0]
	require.Equal(t, "applied", edit.Status)
	assert.Equal(t, float64(18500), edit.Record["quantidade"])

	// Lote finalizado nao e editado pelo sync.
	fin := e.push(atorA, dev, op("lote", "upsert", e.seed.LoteFinalA, map[string]interface{}{
		"data_alojamento": "2026-01-01", "data_prevista_abate": "2026-02-12", "quantidade": 1000, "tipo": "Misto",
	}))[0]
	assert.Equal(t, "LOTE_FINALIZADO", fin.Error.Code)
}

// BOLA no sync (SEC-022): cada operacao e autorizada no pai.
func TestSyncBOLA(t *testing.T) {
	e := newEnv(t)
	dev := uuid.New()
	loteA, loteB := e.seed.LoteAtivoA, e.seed.LoteAtivoB
	dia := e.diaDoLote(loteB, 2) // vale nos dois lotes: B foi alojado depois de A

	// Registro de A, criado por A.
	idA := uuid.New()
	require.Equal(t, "applied", e.push(atorA, dev, op("mortalidade", "upsert", idA, mortPayload(loteA, dia, 1)))[0].Status)

	cases := []struct {
		ator string
		op   map[string]interface{}
		code string
	}{
		{atorB, op("mortalidade", "upsert", uuid.New(), mortPayload(loteA, dia, 1)), "NOT_FOUND"},
		{atorB, op("mortalidade", "upsert", idA, mortPayload(loteB, dia, 9)), "NOT_FOUND"}, // sequestrar id alheio
		{atorB, op("mortalidade", "delete", idA, nil), "NOT_FOUND"},
		{atorB, op("lote", "upsert", uuid.New(), map[string]interface{}{"galpao_id": e.seed.GalpaoA1.String(), "data_alojamento": "2026-11-01", "data_prevista_abate": "2026-12-12", "quantidade": 10, "tipo": "Misto"}), "NOT_FOUND"},
		{atorTecX, op("consumo_agua", "upsert", uuid.New(), map[string]interface{}{"lote_id": loteA.String(), "data": dia, "quantidade_litros": 1}), "NOT_FOUND"},
		{atorTec, op("consumo_agua", "upsert", uuid.New(), map[string]interface{}{"lote_id": loteA.String(), "data": dia, "quantidade_litros": 1}), "FORBIDDEN"},
		{atorVis, op("mortalidade", "upsert", idA, mortPayload(loteA, dia, 9)), "FORBIDDEN"},
		{atorVis, op("lote", "upsert", uuid.New(), map[string]interface{}{"galpao_id": e.seed.GalpaoA1.String(), "data_alojamento": "2026-11-01", "data_prevista_abate": "2026-12-12", "quantidade": 10, "tipo": "Misto"}), "FORBIDDEN"},
		{atorAdmin, op("mortalidade", "upsert", uuid.New(), mortPayload(loteA, dia, 1)), "NOT_FOUND"},
	}
	for i, c := range cases {
		r := e.push(c.ator, dev, c.op)[0]
		if assert.Equal(t, "rejected", r.Status, "caso %d (%s)", i, c.ator) {
			assert.Equal(t, c.code, r.Error.Code, "caso %d (%s)", i, c.ator)
			assert.Nil(t, r.Record, "caso %d nao pode devolver o registro", i)
		}
	}
	var qtd int
	require.NoError(t, e.db.Raw(`SELECT quantidade FROM mortalidades WHERE id = ?`, idA).Scan(&qtd).Error)
	assert.Equal(t, 1, qtd, "registro de A intacto")

	// op_id de A reutilizado por B nao revela nada.
	o := op("mortalidade", "upsert", uuid.New(), mortPayload(loteA, dia, 2))
	require.Equal(t, "applied", e.push(atorA, dev, o)[0].Status)
	o["payload"] = mortPayload(loteB, dia, 2)
	reuse := e.push(atorB, dev, o)[0]
	assert.Equal(t, "rejected", reuse.Status)
	assert.Equal(t, "OP_ID_REUTILIZADO", reuse.Error.Code)
	assert.Nil(t, reuse.Record)

	// Pull: cada um so recebe as granjas que le.
	lotesDe := func(ator string) (map[string]bool, []string) {
		changes, _ := e.pullAll(ator, "")
		ids := map[string]bool{}
		for _, c := range changes {
			ids[c.ID] = true
		}
		return ids, e.pull(ator, "", 1).Granjas
	}
	idsB, granjasB := lotesDe(atorB)
	assert.False(t, idsB[s(loteA)])
	assert.False(t, idsB[idA.String()])
	assert.True(t, idsB[s(loteB)])
	assert.Equal(t, []string{s(e.seed.GranjaB)}, granjasB)

	idsTec, _ := lotesDe(atorTec)
	assert.True(t, idsTec[s(loteA)], "tecnico vinculado le a granja A")
	assert.False(t, idsTec[s(loteB)])
	idsVis, _ := lotesDe(atorVis)
	assert.True(t, idsVis[idA.String()])
	idsX, granjasX := lotesDe(atorTecX)
	assert.Empty(t, idsX)
	assert.Empty(t, granjasX)
	idsAdmin, _ := lotesDe(atorAdmin)
	assert.Empty(t, idsAdmin, "admin nao recebe dados das granjas (D10)")

	assert.Equal(t, http.StatusUnauthorized, e.do("GET", "/api/v1/sync/pull", "", nil).Code)
}

// Regras de dominio do P2-A valem tambem no /sync/push: gramas e metodo da
// pesagem (D24), lote ativo e data (DOM-016), baixas <= aves vivas, causa da
// lista unica (D25).
func TestSyncRegrasDeDominio(t *testing.T) {
	e := newEnv(t)
	dev := uuid.New()
	lote := e.seed.LoteAtivoA
	var alojamento time.Time
	require.NoError(t, e.db.Raw(`SELECT data_alojamento FROM lotes WHERE id = ?`, lote).Scan(&alojamento).Error)
	dia := alojamento.AddDate(0, 0, 1).Format("2006-01-02")
	vivas := e.count(`SELECT l.quantidade - COALESCE((SELECT SUM(quantidade) FROM mortalidades m WHERE m.lote_id = l.id AND m.deleted_at IS NULL), 0)
	                  FROM lotes l WHERE l.id = ?`, lote)

	// Ave a ave em gramas: metodo, CV e uniformidade calculados no servidor.
	pes := e.push(atorA, dev, op("pesagem", "upsert", uuid.New(), map[string]interface{}{
		"lote_id": lote.String(), "data": dia, "pesos_g": []int{180, 200, 220, 200},
	}))[0]
	require.Equal(t, "applied", pes.Status, pes.Error)
	assert.Equal(t, "ave_a_ave", pes.Record["metodo"])
	assert.Equal(t, float64(800), pes.Record["peso_total_g"])
	assert.Equal(t, float64(200), pes.Record["peso_medio_g"])
	assert.NotNil(t, pes.Record["cv_pct"])
	assert.NotNil(t, pes.Record["uniformidade_pct"])
	assert.Len(t, pes.Record["items"], 4)

	cases := []struct {
		nome string
		op   map[string]interface{}
		code string
	}{
		{"peso em kg por engano", op("pesagem", "upsert", uuid.New(), map[string]interface{}{
			"lote_id": lote.String(), "data": dia, "pesos_g": []int{2, 3}}), "PESAGEM_INVALIDA"},
		{"data futura", op("mortalidade", "upsert", uuid.New(), mortPayload(lote, time.Now().AddDate(0, 0, 3).Format("2006-01-02"), 1)), "DATA_FORA_DO_LOTE"},
		{"antes do alojamento", op("consumo_agua", "upsert", uuid.New(), map[string]interface{}{
			"lote_id": lote.String(), "data": alojamento.AddDate(0, 0, -1).Format("2006-01-02"), "quantidade_litros": 10}), "DATA_FORA_DO_LOTE"},
		{"baixas acima das vivas", op("mortalidade", "upsert", uuid.New(), mortPayload(lote, dia, int(vivas)+1)), "MORTALIDADE_EXCEDE_AVES_VIVAS"},
		{"causa fora da lista", op("mortalidade", "upsert", uuid.New(), map[string]interface{}{
			"lote_id": lote.String(), "data": dia, "quantidade": 1, "causa": "Inventada"}), "CAUSA_MORTALIDADE_INVALIDA"},
		{"sobra avulsa", op("recebimento_racao", "upsert", uuid.New(), map[string]interface{}{
			"lote_id": lote.String(), "data_recebimento": dia, "quantidade_kg": 100, "movimento": "sobra_final"}), "VALIDATION_ERROR"},
		{"lote finalizado", op("consumo_racao", "upsert", uuid.New(), map[string]interface{}{
			"lote_id": e.seed.LoteFinalA.String(), "data": "2026-01-10", "quantidade_kg": 1}), "LOTE_FINALIZADO"},
	}
	for _, c := range cases {
		r := e.push(atorA, dev, c.op)[0]
		require.Equal(t, "rejected", r.Status, c.nome)
		assert.Equal(t, c.code, r.Error.Code, c.nome)
	}

	// Editar a mortalidade nao conta a quantidade antiga duas vezes.
	id := uuid.New()
	require.Equal(t, "applied", e.push(atorA, dev, op("mortalidade", "upsert", id, mortPayload(lote, dia, int(vivas))))[0].Status)
	ed := e.push(atorA, dev, op("mortalidade", "upsert", id, mortPayload(lote, dia, int(vivas))))[0]
	assert.Equal(t, "applied", ed.Status, ed.Error)
}

// Tombstone do sync (D30) sai dos indicadores calculados por SQL cru (P2-A).
func TestSyncExclusaoSaiDosIndicadores(t *testing.T) {
	e := newEnv(t)
	dev := uuid.New()
	lote := e.seed.LoteAtivoA
	total := func() float64 {
		r := e.do("GET", "/api/v1/lotes/"+s(lote)+"/indicadores", atorA, nil)
		require.Equal(t, http.StatusOK, r.Code, string(r.Body))
		return r.data(t)["mortalidade_total"].(float64)
	}
	antes := total()
	var alojamento time.Time
	require.NoError(t, e.db.Raw(`SELECT data_alojamento FROM lotes WHERE id = ?`, lote).Scan(&alojamento).Error)
	id := uuid.New()
	require.Equal(t, "applied", e.push(atorA, dev, op("mortalidade", "upsert", id, mortPayload(lote, alojamento.AddDate(0, 0, 2).Format("2006-01-02"), 7)))[0].Status)
	assert.Equal(t, antes+7, total())
	require.Equal(t, "applied", e.push(atorA, dev, op("mortalidade", "delete", id, nil))[0].Status)
	assert.Equal(t, antes, total())
}

// diaDoLote devolve a data (AAAA-MM-DD) do n-esimo dia do lote. O seed aloja
// os lotes relativos a hoje, entao datas fixas nos testes envelhecem e caem
// antes do alojamento (DATA_FORA_DO_LOTE).
func (e *env) diaDoLote(lote uuid.UUID, n int) string {
	e.t.Helper()
	var alojamento time.Time
	require.NoError(e.t, e.db.Raw(`SELECT data_alojamento FROM lotes WHERE id = ?`, lote).Scan(&alojamento).Error)
	return alojamento.AddDate(0, 0, n).Format("2006-01-02")
}
