package server

import (
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
)

func TestSimuladorEndpoints(t *testing.T) {
	e := newEnv(t)
	e.addOperador()
	lote := "/api/v1/lotes/" + s(e.seed.LoteAtivoA)
	regra := map[string]interface{}{"tipo": "por_kg", "valor_por_kg": 5.5}

	// Premissas do lote (projecao do P2-A) + preco da racao informado.
	r := expect(t, e.do("POST", lote+"/simulacao", atorA, map[string]interface{}{
		"remuneracao": regra, "preco_racao_kg": 2.1, "custos_fixos": 500,
	}), http.StatusOK).data(t)
	res := r["resultado"].(map[string]interface{})
	prem := r["premissas"].(map[string]interface{})
	assert.Equal(t, "lote", prem["origem"].(map[string]interface{})["base"])
	assert.Greater(t, res["receita"].(float64), 0.0)
	assert.Contains(t, res["aviso"], "não é garantia")
	assert.Equal(t, false, res["sem_regra_de_remuneracao"])

	// "E se eu abater daqui a 3 dias?": mais idade, peso maior.
	r2 := expect(t, e.do("POST", lote+"/simulacao", atorA, map[string]interface{}{
		"remuneracao": regra, "preco_racao_kg": 2.1, "abater_em_dias": 3,
	}), http.StatusOK).data(t)
	p2 := r2["premissas"].(map[string]interface{})
	assert.Greater(t, p2["peso_final_g"].(float64), 0.0)
	assert.NotEqual(t, prem["idade_abate_dias"], p2["idade_abate_dias"])

	// Premissa invalida: 422 no formato padrao.
	bad := expect(t, e.do("POST", lote+"/simulacao", atorA, map[string]interface{}{"mortalidade_pct": 120}), http.StatusUnprocessableEntity)
	assert.Equal(t, "VALIDATION_ERROR", bad.errCode(t))

	// Cenarios nomeados: salvar exige Write, listar e gestao.
	s1 := created(t, e.do("POST", lote+"/simulacoes", atorA, map[string]interface{}{"nome": "Cenario base", "remuneracao": regra, "preco_racao_kg": 2.1}))
	assert.Equal(t, "Cenario base", s1["nome"])
	expect(t, e.do("POST", lote+"/simulacoes", atorA, map[string]interface{}{"remuneracao": regra}), http.StatusUnprocessableEntity) // sem nome
	l := expect(t, e.do("GET", lote+"/simulacoes", atorA, nil), http.StatusOK).json(t)
	assert.Len(t, l["data"], 1)

	// Autorizacao: operador sem financeiro; visualizador simula mas nao salva; B nao ve.
	assert.Equal(t, http.StatusForbidden, e.do("POST", lote+"/simulacao", atorOperador, map[string]interface{}{}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("GET", lote+"/simulacoes", atorOperador, nil).Code)
	assert.Equal(t, http.StatusOK, e.do("POST", lote+"/simulacao", atorVis, map[string]interface{}{"remuneracao": regra}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", lote+"/simulacoes", atorVis, map[string]interface{}{"nome": "x", "remuneracao": regra}).Code)
	assert.Equal(t, http.StatusNotFound, e.do("POST", lote+"/simulacao", atorB, map[string]interface{}{}).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", lote+"/simulacoes", atorB, nil).Code)
}
