package server

import (
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// I1 no sync: o lote criado offline segue a mesma regra do vazio sanitario.
func TestCicloVazioNoSyncDeLote(t *testing.T) {
	e := newEnv(t)
	dia := func(d int) string { return time.Now().AddDate(0, 0, d).Format("2006-01-02") }
	created(t, e.do("POST", "/api/v1/galpoes/"+s(e.seed.GalpaoA2)+"/ciclo/etapas", atorA,
		map[string]interface{}{"etapa": "desinfeccao", "data": dia(-1)}))
	payload := func(extra map[string]interface{}) map[string]interface{} {
		m := map[string]interface{}{"galpao_id": s(e.seed.GalpaoA2), "data_alojamento": dia(0), "data_prevista_abate": dia(42),
			"quantidade": 800, "tipo": "Misto"}
		for k, v := range extra {
			m[k] = v
		}
		return m
	}
	dev := uuid.New()
	r := e.push(atorA, dev, op("lote", "upsert", uuid.New(), payload(nil)))
	assert.Equal(t, "rejected", r[0].Status)
	require.NotNil(t, r[0].Error)
	assert.Equal(t, "VAZIO_SANITARIO_EM_ANDAMENTO", r[0].Error.Code)
	r = e.push(atorA, dev, op("lote", "upsert", uuid.New(), payload(map[string]interface{}{"vazio_justificativa": "Laudo liberando o galpao."})))
	assert.Equal(t, "applied", r[0].Status, "%v", r[0].Error)
}

// I1: ciclo do galpao e vazio sanitario (galpao A2 tem o lote final do seed).
func TestCicloGalpaoVazioSanitario(t *testing.T) {
	e := newEnv(t)
	e.addOperador()
	base := "/api/v1/galpoes/" + s(e.seed.GalpaoA2)
	dia := func(d int) string { return time.Now().AddDate(0, 0, d).Format("2006-01-02") }
	novoLote := func(extra map[string]interface{}) resp {
		b := map[string]interface{}{"galpao_id": e.seed.GalpaoA2, "data_alojamento": dia(0), "data_prevista_abate": dia(42),
			"quantidade": 1000, "tipo": "Misto"}
		for k, v := range extra {
			b[k] = v
		}
		return e.do("POST", "/api/v1/lotes", atorA, b)
	}

	c := expect(t, e.do("GET", base+"/ciclo", atorA, nil), http.StatusOK).data(t)
	assert.Equal(t, "saida", c["estado"])
	assert.Equal(t, false, c["ciclo_iniciado"])
	assert.Equal(t, true, c["limiares_a_validar_pelo_veterinario"])
	// Ciclo ainda nao iniciado: so aviso, nao bloqueia.
	// (nao cria o lote aqui para manter o galpao sem lote ativo)

	// Operador registra a limpeza; falta a desinfeccao.
	r := created(t, e.do("POST", base+"/ciclo/etapas", atorOperador, map[string]interface{}{"etapa": "limpeza", "data": dia(-2)}))
	assert.Equal(t, "limpeza", r["ciclo"].(map[string]interface{})["estado"])
	assert.Equal(t, "VAZIO_SANITARIO_EM_ANDAMENTO", novoLote(nil).errCode(t))

	// Desinfeccao ontem + 14 dias de vazio.
	r = created(t, e.do("POST", base+"/ciclo/etapas", atorA, map[string]interface{}{"etapa": "desinfeccao", "data": dia(-1), "produto": "Cal"}))
	ciclo := r["ciclo"].(map[string]interface{})
	assert.Equal(t, "vazio", ciclo["estado"])
	assert.EqualValues(t, 13, ciclo["dias_restantes"])
	res := novoLote(nil)
	assert.Equal(t, http.StatusConflict, res.Code)
	assert.Equal(t, "VAZIO_SANITARIO_EM_ANDAMENTO", res.errCode(t))
	assert.Equal(t, int64(0), e.count(`SELECT count(*) FROM lotes WHERE galpao_id = ? AND status = 'ativo'`, e.seed.GalpaoA2))

	// Alojar depois do fim do vazio e permitido; antes, so com justificativa.
	assert.Equal(t, "VAZIO_SANITARIO_EM_ANDAMENTO", novoLote(map[string]interface{}{"vazio_justificativa": "curta"}).errCode(t))
	expect(t, novoLote(map[string]interface{}{"data_alojamento": dia(14), "data_prevista_abate": dia(56)}), http.StatusCreated)
	assert.Equal(t, int64(1), e.count(`SELECT count(*) FROM lotes WHERE galpao_id = ? AND status = 'ativo'`, e.seed.GalpaoA2))
}

func TestCicloOverrideEPermissoes(t *testing.T) {
	e := newEnv(t)
	base := "/api/v1/galpoes/" + s(e.seed.GalpaoA2)
	dia := func(d int) string { return time.Now().AddDate(0, 0, d).Format("2006-01-02") }
	created(t, e.do("POST", base+"/ciclo/etapas", atorA, map[string]interface{}{"etapa": "desinfeccao", "data": dia(-1)}))

	b := map[string]interface{}{"galpao_id": e.seed.GalpaoA2, "data_alojamento": dia(0), "data_prevista_abate": dia(42),
		"quantidade": 1000, "tipo": "Misto", "vazio_justificativa": "Laudo do veterinario liberando o galpao."}
	expect(t, e.do("POST", "/api/v1/lotes", atorA, b), http.StatusCreated)
	assert.Equal(t, int64(1), e.count(`SELECT count(*) FROM galpao_ciclo_etapas WHERE galpao_id = ? AND etapa = 'override_vazio'`, e.seed.GalpaoA2))

	// Galpao com lote ativo nao aceita etapa; visualizador, BOLA e validacao.
	expect(t, e.do("POST", base+"/ciclo/etapas", atorA, map[string]interface{}{"etapa": "limpeza"}), http.StatusConflict)
	assert.Equal(t, http.StatusForbidden, e.do("POST", base+"/ciclo/etapas", atorVis, map[string]interface{}{"etapa": "limpeza"}).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", base+"/ciclo", atorB, nil).Code)
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", base+"/ciclo/etapas", atorA, map[string]interface{}{"etapa": "reza"}).Code)

	// Configuracao do vazio (dono) e visualizador sem acesso.
	g := "/api/v1/granjas/" + s(e.seed.GranjaA) + "/vazio-sanitario"
	expect(t, e.do("PATCH", g, atorA, map[string]interface{}{"dias": 21}), http.StatusOK)
	assert.Equal(t, http.StatusForbidden, e.do("PATCH", g, atorVis, map[string]interface{}{"dias": 1}).Code)
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("PATCH", g, atorA, map[string]interface{}{"dias": 99}).Code)
}
