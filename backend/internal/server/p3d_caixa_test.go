package server

import (
	"net/http"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestCaixaRateioGeraCustoSemDuplicar(t *testing.T) {
	e := newEnv(t)
	e.addOperador()
	granja := "/api/v1/granjas/" + s(e.seed.GranjaA)
	lote := s(e.seed.LoteAtivoA)
	antes := e.count(`SELECT count(*) FROM custos_lote WHERE lote_id = ?`, e.seed.LoteAtivoA)

	l := created(t, e.do("POST", granja+"/caixa", atorA, map[string]interface{}{
		"tipo": "despesa", "categoria": "insumos", "valor": 1000.5, "data": "2026-12-01", "descricao": "Cal e desinfetante",
		"rateio": []map[string]interface{}{{"lote_id": lote, "percentual": 100}}}))
	id := l["id"].(string)
	// Categoria "insumos" nao existe no custo por lote: vira "outros".
	assert.EqualValues(t, antes+1, e.count(`SELECT count(*) FROM custos_lote WHERE lote_id = ?`, e.seed.LoteAtivoA))
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM custos_lote WHERE caixa_rateio_id IS NOT NULL AND categoria = 'outros' AND valor = 1000.50`))

	// Editar o valor atualiza o mesmo custo (nunca duplica).
	expect(t, e.do("PATCH", "/api/v1/caixa/"+id, atorA, map[string]interface{}{"valor": 800}), http.StatusOK)
	assert.EqualValues(t, antes+1, e.count(`SELECT count(*) FROM custos_lote WHERE lote_id = ?`, e.seed.LoteAtivoA))
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM custos_lote WHERE caixa_rateio_id IS NOT NULL AND valor = 800.00`))

	// Percentuais que nao somam 100 e lote de outra granja sao recusados.
	expect(t, e.do("POST", granja+"/caixa", atorA, map[string]interface{}{"tipo": "despesa", "categoria": "agua", "valor": 10, "data": "2026-12-01",
		"rateio": []map[string]interface{}{{"lote_id": lote, "percentual": 50}}}), http.StatusUnprocessableEntity)
	expect(t, e.do("POST", granja+"/caixa", atorA, map[string]interface{}{"tipo": "despesa", "categoria": "agua", "valor": 10, "data": "2026-12-01",
		"rateio": []map[string]interface{}{{"lote_id": s(e.seed.LoteAtivoB), "percentual": 100}}}), http.StatusUnprocessableEntity)
	// Receita nao rateia.
	expect(t, e.do("POST", granja+"/caixa", atorA, map[string]interface{}{"tipo": "receita", "categoria": "venda_cama_esterco", "valor": 10, "data": "2026-12-01",
		"rateio": []map[string]interface{}{{"lote_id": lote, "percentual": 100}}}), http.StatusUnprocessableEntity)
	created(t, e.do("POST", granja+"/caixa", atorA, map[string]interface{}{"tipo": "receita", "categoria": "venda_cama_esterco", "valor": 300, "data": "2026-12-02"}))

	// Resumo do mes.
	r := expect(t, e.do("GET", granja+"/caixa/resumo?mes=2026-12", atorA, nil), http.StatusOK).data(t)
	assert.EqualValues(t, 300, r["receitas"])
	assert.EqualValues(t, 800, r["despesas"])
	assert.EqualValues(t, -500, r["saldo"])
	assert.EqualValues(t, 800, r["despesas_rateadas_em_lotes"])
	lista := expect(t, e.do("GET", granja+"/caixa?mes=2026-12&page_size=1", atorA, nil), http.StatusOK).json(t)
	assert.EqualValues(t, 2, lista["meta"].(map[string]interface{})["total"])

	// Excluir remove tambem o custo gerado.
	expect(t, e.do("DELETE", "/api/v1/caixa/"+id, atorA, nil), http.StatusNoContent)
	assert.EqualValues(t, antes, e.count(`SELECT count(*) FROM custos_lote WHERE lote_id = ?`, e.seed.LoteAtivoA))

	// Autorizacao: operador sem acesso; visualizador le mas nao escreve; B nao ve.
	assert.Equal(t, http.StatusForbidden, e.do("GET", granja+"/caixa", atorOperador, nil).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", granja+"/caixa", atorOperador, map[string]interface{}{"tipo": "receita", "categoria": "outros", "valor": 1, "data": "2026-12-01"}).Code)
	assert.Equal(t, http.StatusOK, e.do("GET", granja+"/caixa", atorVis, nil).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", granja+"/caixa", atorVis, map[string]interface{}{"tipo": "receita", "categoria": "outros", "valor": 1, "data": "2026-12-01"}).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", granja+"/caixa", atorB, nil).Code)
	other := created(t, e.do("POST", granja+"/caixa", atorA, map[string]interface{}{"tipo": "receita", "categoria": "outros", "valor": 5, "data": "2026-12-03"}))
	assert.Equal(t, http.StatusNotFound, e.do("PATCH", "/api/v1/caixa/"+other["id"].(string), atorB, map[string]interface{}{"valor": 1}).Code)
	assert.Equal(t, http.StatusNotFound, e.do("DELETE", "/api/v1/caixa/"+other["id"].(string), atorB, nil).Code)
	assert.Equal(t, http.StatusForbidden, e.do("DELETE", "/api/v1/caixa/"+other["id"].(string), atorVis, nil).Code)
	require.NotEmpty(t, other["id"])
}
