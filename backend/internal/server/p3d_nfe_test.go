package server

import (
	"net/http"
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/operacional"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestNFeImportacaoEConfirmacao(t *testing.T) {
	e := newEnv(t)
	e.addOperador()
	granja := "/api/v1/granjas/" + s(e.seed.GranjaA)
	chave := operacional.ChaveComDV("4311121234567800019555001000001234112345678")
	xml := operacional.XMLNFeTeste(chave, true)

	r := created(t, e.do("POST", granja+"/notas/importar-xml", atorA, map[string]interface{}{"xml": xml}))
	doc := r["documento"].(map[string]interface{})
	assert.Equal(t, "rascunho", doc["status"])
	assert.Len(t, doc["itens"], 3)

	// Chave duplicada (por XML ou por chave) e rejeitada com NF_DUPLICADA.
	d := expect(t, e.do("POST", granja+"/notas/importar-xml", atorA, map[string]interface{}{"xml": xml}), http.StatusConflict)
	assert.Equal(t, "NF_DUPLICADA", d.errCode(t))
	d = expect(t, e.do("POST", granja+"/notas/por-chave", atorA, map[string]interface{}{"chave": chave}), http.StatusConflict)
	assert.Equal(t, "NF_DUPLICADA", d.errCode(t))

	// XML ruim e chave com DV errado.
	expect(t, e.do("POST", granja+"/notas/importar-xml", atorA, map[string]interface{}{"xml": "<x/>"}), http.StatusUnprocessableEntity)
	expect(t, e.do("POST", granja+"/notas/por-chave", atorA, map[string]interface{}{"chave": "1234"}), http.StatusUnprocessableEntity)

	// Por chave: rascunho so com os dados da propria chave.
	chave2 := operacional.ChaveComDV("4311121234567800019555001000009999112345678")
	k := created(t, e.do("POST", granja+"/notas/por-chave", atorA, map[string]interface{}{"chave": chave2}))
	assert.Equal(t, "chave", k["origem"])
	assert.Equal(t, "12345678000195", k["emitente_cnpj"])

	// Confirmar com vinculo ao recebimento de racao (item 0 = 5.000 kg) do lote.
	id := doc["id"].(string)
	lote := s(e.seed.LoteAtivoA)
	antes := e.count(`SELECT count(*) FROM feed_receipts WHERE lote_id = ?`, e.seed.LoteAtivoA)
	// D112: sem tipo de racao o recebimento e recusado.
	sem := expect(t, e.do("POST", "/api/v1/notas/"+id+"/confirmar", atorA, map[string]interface{}{
		"vinculo": map[string]interface{}{"tipo": "recebimento_racao", "lote_id": lote, "item_indice": 0}}), http.StatusUnprocessableEntity)
	assert.Equal(t, "TIPO_RACAO_OBRIGATORIO", sem.errCode(t))
	var tipo string
	require.NoError(t, e.db.Raw(`SELECT id::text FROM tipos_racao WHERE nome = 'Crescimento'`).Row().Scan(&tipo))
	c := expect(t, e.do("POST", "/api/v1/notas/"+id+"/confirmar", atorA, map[string]interface{}{
		"vinculo": map[string]interface{}{"tipo": "recebimento_racao", "lote_id": lote, "item_indice": 0, "tipo_racao_id": tipo}}), http.StatusOK).data(t)
	assert.Equal(t, "confirmado", c["status"])
	assert.NotNil(t, c["feed_receipt_id"])
	assert.EqualValues(t, antes+1, e.count(`SELECT count(*) FROM feed_receipts WHERE lote_id = ? AND quantidade_kg = 5000`, e.seed.LoteAtivoA)+antes)
	// A NF-e confirmada grava numero, tipo de racao, movimento e a nota de origem.
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM feed_receipts WHERE id = ? AND nf_numero IS NOT NULL
		AND tipo_racao_id::text = ? AND movimento = 'recebimento_fabrica' AND documento_fiscal_id::text = ?`, c["feed_receipt_id"], tipo, id))
	expect(t, e.do("POST", "/api/v1/notas/"+id+"/confirmar", atorA, nil), http.StatusConflict)

	// Vinculo ao caixa gera a despesa.
	c = expect(t, e.do("POST", "/api/v1/notas/"+k["id"].(string)+"/confirmar", atorA, map[string]interface{}{
		"valor_total": 999.9, "vinculo": map[string]interface{}{"tipo": "caixa"}}), http.StatusOK).data(t)
	assert.NotNil(t, c["caixa_lancamento_id"])
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM caixa_lancamentos WHERE valor = 999.90 AND categoria = 'insumos'`))

	assert.Len(t, expect(t, e.do("GET", granja+"/notas", atorA, nil), http.StatusOK).json(t)["data"], 2)

	// Autorizacao.
	assert.Equal(t, http.StatusForbidden, e.do("POST", granja+"/notas/importar-xml", atorOperador, map[string]interface{}{"xml": xml}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("GET", granja+"/notas", atorOperador, nil).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", granja+"/notas/importar-xml", atorVis, map[string]interface{}{"xml": xml}).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", granja+"/notas", atorB, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/notas/"+id+"/confirmar", atorB, nil).Code)
}
