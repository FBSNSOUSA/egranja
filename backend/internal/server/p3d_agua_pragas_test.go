package server

import (
	"fmt"
	"net/http"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// P3-D L5 (cloro e higienizacao) e L4 (pragas): integracao com Postgres real.

func TestCloroAlertaEResumo(t *testing.T) {
	e := newEnv(t)
	base := "/api/v1/galpoes/" + s(e.seed.GalpaoA1)

	// 0,4 ppm: abaixo da faixa padrao (1,0 a 3,0) -> vermelho + alerta no lote ativo.
	m := created(t, e.do("POST", base+"/agua/cloro", atorA, map[string]interface{}{"ponto": "caixa", "ppm": 0.4}))
	assert.Equal(t, "vermelho", m["semaforo"])
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM alertas WHERE lote_id = ? AND tipo = 'cloro_fora_faixa' AND status = 'ativo'`, e.seed.LoteAtivoA))

	// Medicao dentro da faixa resolve o alerta.
	m = created(t, e.do("POST", base+"/agua/cloro", atorA, map[string]interface{}{"ponto": "caixa", "ppm": 2.0}))
	assert.Equal(t, "verde", m["semaforo"])
	assert.EqualValues(t, 0, e.count(`SELECT count(*) FROM alertas WHERE lote_id = ? AND tipo = 'cloro_fora_faixa' AND status = 'ativo'`, e.seed.LoteAtivoA))

	// Validacoes.
	expect(t, e.do("POST", base+"/agua/cloro", atorA, map[string]interface{}{"ponto": "rio", "ppm": 1}), http.StatusUnprocessableEntity)
	r := expect(t, e.do("POST", base+"/agua/cloro", atorA, map[string]interface{}{"ponto": "caixa", "ppm": 30}), http.StatusUnprocessableEntity)
	assert.Equal(t, "VALIDATION_ERROR", r.errCode(t))

	// Lista paginada e resumo.
	r = expect(t, e.do("GET", base+"/agua/cloro?page=1&page_size=1", atorA, nil), http.StatusOK)
	meta := r.json(t)["meta"].(map[string]interface{})
	assert.EqualValues(t, 2, meta["total"])
	assert.EqualValues(t, 1, meta["page_size"])

	h := created(t, e.do("POST", base+"/agua/higienizacoes", atorA, map[string]interface{}{"data": "2026-08-01", "produto": "Hipoclorito"}))
	assert.Equal(t, "2026-10-30T00:00:00Z", fmt.Sprint(h["proxima_prevista"]), "padrao: data + 90 dias (a validar pelo veterinario)")

	res := expect(t, e.do("GET", base+"/agua/resumo", atorA, nil), http.StatusOK).data(t)
	assert.Equal(t, true, res["limiares_a_validar_pelo_veterinario"])
	assert.Equal(t, "atrasada", res["higienizacao_status"], "proxima prevista em 2026-10-30, hoje e depois")
	cx := res["ultima_medicao_por_ponto"].(map[string]interface{})["caixa"].(map[string]interface{})
	assert.EqualValues(t, 2.0, cx["ppm"])
}

func TestAguaPragasBOLA(t *testing.T) {
	e := newEnv(t)
	gA := s(e.seed.GalpaoA1)
	rotas := []struct{ method, path, acao string }{
		{"GET", "/api/v1/galpoes/%s/agua/cloro", "read"},
		{"POST", "/api/v1/galpoes/%s/agua/cloro", "write"},
		{"GET", "/api/v1/galpoes/%s/agua/higienizacoes", "read"},
		{"POST", "/api/v1/galpoes/%s/agua/higienizacoes", "write"},
		{"GET", "/api/v1/galpoes/%s/agua/resumo", "read"},
		{"GET", "/api/v1/galpoes/%s/pragas/pontos", "read"},
		{"POST", "/api/v1/galpoes/%s/pragas/pontos", "write"},
		{"GET", "/api/v1/galpoes/%s/pragas/resumo", "read"},
	}
	corpo := map[string]interface{}{"ponto": "caixa", "ppm": 2, "data": "2026-12-01", "produto": "x", "tipo": "isca", "codigo": "B1"}
	for _, r := range rotas {
		path := fmt.Sprintf(r.path, gA)
		var body interface{}
		if r.method == "POST" {
			body = corpo
		}
		// produtor B e tecnico sem vinculo: 404 (nao confirma existencia).
		assert.Equal(t, http.StatusNotFound, e.do(r.method, path, atorB, body).Code, "B %s %s", r.method, path)
		assert.Equal(t, http.StatusNotFound, e.do(r.method, path, atorTecX, body).Code, "tecnicoX %s %s", r.method, path)
		assert.Equal(t, http.StatusUnauthorized, e.do(r.method, path, "", body).Code, "anonimo")
		if r.acao == "write" {
			// visualizador e tecnico vinculado leem, mas nao escrevem.
			assert.Equal(t, http.StatusForbidden, e.do(r.method, path, atorVis, body).Code, "visualizador %s", path)
			assert.Equal(t, http.StatusForbidden, e.do(r.method, path, atorTec, body).Code, "tecnico %s", path)
		} else {
			assert.Equal(t, http.StatusOK, e.do(r.method, path, atorVis, body).Code, "visualizador le %s", path)
			assert.Equal(t, http.StatusOK, e.do(r.method, path, atorTec, body).Code, "tecnico le %s", path)
		}
	}
	// Ponto de A: B nao inspeciona nem le o historico.
	p := created(t, e.do("POST", "/api/v1/galpoes/"+gA+"/pragas/pontos", atorA, map[string]interface{}{"tipo": "isca", "codigo": "I-01"}))
	pid := p["id"].(string)
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/pragas/pontos/"+pid+"/inspecoes", atorB, map[string]interface{}{"atividade": false}).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/pragas/pontos/"+pid+"/inspecoes", atorB, nil).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", "/api/v1/pragas/pontos/"+pid+"/inspecoes", atorVis, map[string]interface{}{"atividade": false}).Code)
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/pragas/pontos/"+uuid.NewString()+"/inspecoes", atorA, map[string]interface{}{"atividade": false}).Code)
}

func TestPragasFluxo(t *testing.T) {
	e := newEnv(t)
	gA := "/api/v1/galpoes/" + s(e.seed.GalpaoA1)
	p := created(t, e.do("POST", gA+"/pragas/pontos", atorA, map[string]interface{}{"tipo": "armadilha", "codigo": "A-01", "posicao": "porta norte"}))
	assert.EqualValues(t, 7, p["periodicidade_dias"], "padrao 7 dias, a validar pelo veterinario")
	// Codigo repetido no galpao.
	expect(t, e.do("POST", gA+"/pragas/pontos", atorA, map[string]interface{}{"tipo": "isca", "codigo": "A-01"}), http.StatusConflict)

	pid := p["id"].(string)
	// Ponto recem criado esta em dia; inspecao em 2 toques (so atividade).
	i := created(t, e.do("POST", "/api/v1/pragas/pontos/"+pid+"/inspecoes", atorA, map[string]interface{}{"atividade": true, "isca_trocada": true}))
	assert.Equal(t, true, i["atividade"])

	res := expect(t, e.do("GET", gA+"/pragas/resumo", atorA, nil), http.StatusOK).data(t)
	assert.EqualValues(t, 1, res["total_pontos"])
	assert.EqualValues(t, 1, res["com_atividade_na_ultima_inspecao"])
	assert.EqualValues(t, 0, res["atrasados"])

	// Inspecao antiga deixa o ponto atrasado.
	require.NoError(t, e.db.Exec(`UPDATE inspecoes_pragas SET data = current_date - 30`).Error)
	res = expect(t, e.do("GET", gA+"/pragas/resumo", atorA, nil), http.StatusOK).data(t)
	assert.EqualValues(t, 1, res["atrasados"])
	lista := expect(t, e.do("GET", gA+"/pragas/pontos", atorA, nil), http.StatusOK).json(t)["data"].([]interface{})
	assert.Equal(t, "atrasado", lista[0].(map[string]interface{})["situacao"])

	// Lembrete: o job avisa a granja do ponto atrasado.
	n, err := e.srv.p3d.LembretesPragas(t.Context())
	require.NoError(t, err)
	// sem Notif de teste nao ha envio, mas o job nao pode falhar
	assert.GreaterOrEqual(t, n, 0)

	h := expect(t, e.do("GET", "/api/v1/pragas/pontos/"+pid+"/inspecoes", atorA, nil), http.StatusOK).json(t)
	assert.Len(t, h["data"], 1)
}

func TestOperadorPapel(t *testing.T) {
	e := newEnv(t)
	e.addOperador()
	g := "/api/v1/galpoes/" + s(e.seed.GalpaoA1)
	lote := "/api/v1/lotes/" + s(e.seed.LoteAtivoA)

	// Operador registra: cloro, pragas, mortalidade (registro diario do lote).
	created(t, e.do("POST", g+"/agua/cloro", atorOperador, map[string]interface{}{"ponto": "caixa", "ppm": 2}))
	created(t, e.do("POST", g+"/pragas/pontos", atorOperador, map[string]interface{}{"tipo": "isca", "codigo": "OP-1"}))
	expect(t, e.do("POST", lote+"/mortalidades", atorOperador, map[string]interface{}{"data": e.hoje(), "quantidade": 1, "causa": "Refugo"}), http.StatusCreated)

	// Operador nao acessa financeiro, IA, relatorios nem escreve fora do registro.
	assert.Equal(t, http.StatusForbidden, e.do("GET", lote+"/custos", atorOperador, nil).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", lote+"/custos", atorOperador, map[string]interface{}{"categoria": "outros", "valor": 1}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("GET", lote+"/financeiro/resumo", atorOperador, nil).Code)
	assert.Equal(t, http.StatusForbidden, e.do("GET", lote+"/ia/historico", atorOperador, nil).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", lote+"/ia/consultar", atorOperador, map[string]interface{}{"pergunta": "oi"}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("PATCH", lote+"/finalizar", atorOperador, map[string]interface{}{}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("GET", "/api/v1/granjas/"+s(e.seed.GranjaA)+"/colaboradores", atorOperador, nil).Code)
	// Le o lote normalmente.
	assert.Equal(t, http.StatusOK, e.do("GET", lote, atorOperador, nil).Code)
	// Operador da granja A nao enxerga a granja B.
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/galpoes/"+s(e.seed.GalpaoB1)+"/agua/cloro", atorOperador, nil).Code)
}

func TestSyncEntidadesDeCampoP3D(t *testing.T) {
	e := newEnv(t)
	e.addOperador()
	dev := uuid.New()
	galpao := s(e.seed.GalpaoA1)

	cid, pid, iid := uuid.New(), uuid.New(), uuid.New()
	ops := []map[string]interface{}{
		op("medicao_cloro", "upsert", cid, map[string]interface{}{"galpao_id": galpao, "ponto": "ponta_linha", "ppm": 0.2}),
		op("ponto_praga", "upsert", pid, map[string]interface{}{"galpao_id": galpao, "tipo": "isca", "codigo": "S-1"}),
	}
	res := e.push(atorOperador, dev, ops...)
	require.Equal(t, "applied", res[0].Status, fmt.Sprint(res[0].Error))
	require.Equal(t, "applied", res[1].Status, fmt.Sprint(res[1].Error))
	res = e.push(atorOperador, dev, op("inspecao_praga", "upsert", iid, map[string]interface{}{"galpao_id": galpao, "ponto_id": pid.String(), "atividade": false}))
	require.Equal(t, "applied", res[0].Status, fmt.Sprint(res[0].Error))

	// Reenvio com o mesmo op_id: duplicate, sem gravar de novo.
	again := e.push(atorOperador, dev, ops[0])
	assert.Equal(t, "duplicate", again[0].Status)
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM medicoes_cloro`))
	// O alerta de cloro do sync cai no lote ativo.
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM alertas WHERE tipo = 'cloro_fora_faixa' AND status = 'ativo'`))

	// BOLA: produtor B e visualizador nao gravam no galpao de A.
	for _, ator := range []string{atorB, atorVis, atorTec} {
		r := e.push(ator, dev, op("medicao_cloro", "upsert", uuid.New(), map[string]interface{}{"galpao_id": galpao, "ponto": "caixa", "ppm": 2}))
		assert.Equal(t, "rejected", r[0].Status, ator)
		assert.Contains(t, []string{"NOT_FOUND", "FORBIDDEN"}, r[0].Error.Code, ator)
	}
	// Pull entrega as entidades ao dono; B nao ve.
	ch, _ := e.pullAll(atorA, "")
	achou := map[string]bool{}
	for _, c := range ch {
		achou[c.Entity] = true
	}
	assert.True(t, achou["medicao_cloro"] && achou["ponto_praga"] && achou["inspecao_praga"], fmt.Sprint(achou))
	chB, _ := e.pullAll(atorB, "")
	for _, c := range chB {
		assert.NotEqual(t, "medicao_cloro", c.Entity)
	}
	// Exclusao vira tombstone.
	r := e.push(atorA, dev, op("medicao_cloro", "delete", cid, nil))
	assert.Equal(t, "applied", r[0].Status)
}
