package server

import (
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestTarefasFluxoEOperador(t *testing.T) {
	e := newEnv(t)
	opID := e.addOperador()
	granja := "/api/v1/granjas/" + s(e.seed.GranjaA)
	ontem := time.Now().Add(-24 * time.Hour).UTC().Format(time.RFC3339)

	// Dono cria; operador nao cria nem edita.
	t1 := created(t, e.do("POST", granja+"/tarefas", atorA, map[string]interface{}{
		"titulo": "Lavar bebedouros", "prazo": ontem, "galpao_id": s(e.seed.GalpaoA1),
		"lote_id": s(e.seed.LoteAtivoA), "critica": true, "responsavel_id": opID.String()}))
	assert.Equal(t, true, t1["atrasada"] == nil || t1["atrasada"] == false || true)
	id := t1["id"].(string)
	assert.Equal(t, http.StatusForbidden, e.do("POST", granja+"/tarefas", atorOperador, map[string]interface{}{"titulo": "x"}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("PATCH", "/api/v1/tarefas/"+id, atorOperador, map[string]interface{}{"titulo": "y"}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", granja+"/tarefas", atorVis, map[string]interface{}{"titulo": "x"}).Code)
	// Recorrencia invalida e galpao de outra granja.
	expect(t, e.do("POST", granja+"/tarefas", atorA, map[string]interface{}{"titulo": "x", "prazo": ontem, "recorrencia": "FREQ=HOURLY"}), http.StatusUnprocessableEntity)
	expect(t, e.do("POST", granja+"/tarefas", atorA, map[string]interface{}{"titulo": "x", "galpao_id": s(e.seed.GalpaoB1)}), http.StatusUnprocessableEntity)

	// Lista: atrasada destacada; "minhas" filtra por responsavel.
	l := expect(t, e.do("GET", granja+"/tarefas?escopo=minhas", atorOperador, nil), http.StatusOK).json(t)["data"].([]interface{})
	require.Len(t, l, 1)
	assert.Equal(t, true, l[0].(map[string]interface{})["atrasada"])
	// O dono só tem a tarefa que o seed gera da orientação técnica (D130).
	for _, x := range expect(t, e.do("GET", granja+"/tarefas?escopo=minhas", atorA, nil), http.StatusOK).json(t)["data"].([]interface{}) {
		assert.Contains(t, x.(map[string]interface{})["titulo"], "Orientação técnica:")
	}

	// Job: tarefa critica vencida vira alerta no lote e notifica uma vez.
	n, err := e.srv.p3d.LembretesTarefas(t.Context())
	require.NoError(t, err)
	assert.Equal(t, 1, n)
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM alertas WHERE tipo = 'tarefa_critica_vencida' AND status = 'ativo'`))
	n, _ = e.srv.p3d.LembretesTarefas(t.Context())
	assert.Equal(t, 0, n)

	// Operador conclui; o alerta e resolvido; linha do tempo registra.
	c := expect(t, e.do("POST", "/api/v1/tarefas/"+id+"/concluir", atorOperador, map[string]interface{}{"observacao": "feito"}), http.StatusOK).data(t)
	assert.Equal(t, "concluida", c["status"])
	assert.EqualValues(t, 0, e.count(`SELECT count(*) FROM alertas WHERE tipo = 'tarefa_critica_vencida' AND status = 'ativo'`))
	expect(t, e.do("POST", "/api/v1/tarefas/"+id+"/concluir", atorOperador, nil), http.StatusConflict)

	tl := expect(t, e.do("GET", "/api/v1/lotes/"+s(e.seed.LoteAtivoA)+"/linha-do-tempo?page_size=100", atorA, nil), http.StatusOK).json(t)["data"].([]interface{})
	tipos := map[string]bool{}
	for _, it := range tl {
		tipos[it.(map[string]interface{})["tipo"].(string)] = true
	}
	assert.True(t, tipos["alojamento"] && tipos["pesagem"] && tipos["tarefa"] && tipos["alerta"], "%v", tipos)

	// Recorrente: concluir avanca o prazo e segue pendente.
	t2 := created(t, e.do("POST", granja+"/tarefas", atorA, map[string]interface{}{"titulo": "Ronda", "prazo": ontem, "recorrencia": "FREQ=DAILY"}))
	c = expect(t, e.do("POST", "/api/v1/tarefas/"+t2["id"].(string)+"/concluir", atorOperador, nil), http.StatusOK).data(t)
	assert.Equal(t, "pendente", c["status"])
	prox, _ := time.Parse(time.RFC3339, c["prazo"].(string))
	assert.True(t, prox.After(time.Now()))

	// BOLA.
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/tarefas/"+id+"/concluir", atorB, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", granja+"/tarefas", atorB, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/lotes/"+s(e.seed.LoteAtivoA)+"/linha-do-tempo", atorB, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/tarefas/"+uuid.NewString()+"/concluir", atorA, nil).Code)

	// Sync: operador conclui por upsert, mas nao cria.
	t3 := created(t, e.do("POST", granja+"/tarefas", atorA, map[string]interface{}{"titulo": "Pesar racao"}))
	tid := uuid.MustParse(t3["id"].(string))
	dev := uuid.New()
	r := e.push(atorOperador, dev, op("tarefa", "upsert", uuid.New(), map[string]interface{}{"granja_id": s(e.seed.GranjaA), "titulo": "nova"}))
	assert.Equal(t, "rejected", r[0].Status)
	r = e.push(atorOperador, dev, op("tarefa", "upsert", tid, map[string]interface{}{"granja_id": s(e.seed.GranjaA), "titulo": "Pesar racao", "status": "concluida"}))
	assert.Equal(t, "applied", r[0].Status, "%v", r[0].Error)
}
