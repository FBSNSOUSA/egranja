package server

import (
	"net/http"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
)

func TestRomaneioAlimentaFechamento(t *testing.T) {
	e := newEnv(t)
	e.addOperador()
	lote := "/api/v1/lotes/" + s(e.seed.LoteAtivoA)
	corpo := func(aves int, liq int64, mortas, cond int) map[string]interface{} {
		return map[string]interface{}{"data": e.hoje(), "veiculo": "ABC-1D23", "aves_carregadas": aves,
			"peso_bruto_g": liq + 500000, "peso_liquido_g": liq, "mortas_chegada": mortas, "condenadas": cond}
	}
	r1 := created(t, e.do("POST", lote+"/romaneios", atorA, corpo(3000, 8400000, 10, 5)))
	assert.EqualValues(t, 2985, r1["aves_entregues"])
	created(t, e.do("POST", lote+"/romaneios", atorOperador, corpo(2000, 5600000, 0, 0)))

	// Totais: 3.000 + 2.000 - 15 = 4.985 aves; 8.400.000 + 5.600.000 g.
	r := expect(t, e.do("GET", lote+"/romaneios/resumo", atorA, nil), http.StatusOK).data(t)
	tot := r["totais"].(map[string]interface{})
	assert.EqualValues(t, 4985, tot["aves_entregues"])
	assert.EqualValues(t, 14000000, tot["peso_entregue_g"])
	sug := r["sugestao_fechamento"].(map[string]interface{})
	assert.EqualValues(t, 4985, sug["aves_entregues"])

	// Regras: perdas acima do carregado e bruto menor que o liquido.
	expect(t, e.do("POST", lote+"/romaneios", atorA, corpo(10, 1000, 8, 5)), http.StatusUnprocessableEntity)
	bad := corpo(10, 5000, 0, 0)
	bad["peso_bruto_g"] = 100
	expect(t, e.do("POST", lote+"/romaneios", atorA, bad), http.StatusUnprocessableEntity)

	// Edicao.
	expect(t, e.do("PATCH", "/api/v1/romaneios/"+r1["id"].(string), atorA, corpo(3000, 8400000, 0, 0)), http.StatusOK)
	r = expect(t, e.do("GET", lote+"/romaneios/resumo", atorA, nil), http.StatusOK).data(t)
	assert.EqualValues(t, 5000, r["totais"].(map[string]interface{})["aves_entregues"])

	// Autorizacao e sync.
	assert.Equal(t, http.StatusForbidden, e.do("POST", lote+"/romaneios", atorVis, corpo(10, 1000, 0, 0)).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", lote+"/romaneios", atorB, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("PATCH", "/api/v1/romaneios/"+r1["id"].(string), atorB, corpo(1, 1, 0, 0)).Code)
	res := e.push(atorOperador, uuid.New(), op("romaneio", "upsert", uuid.New(), map[string]interface{}{
		"lote_id": s(e.seed.LoteAtivoA), "data": e.hoje(), "aves_carregadas": 100, "peso_liquido_g": 250000}))
	assert.Equal(t, "applied", res[0].Status, "%v", res[0].Error)
}

// I2/D22: o fechamento sem aves e peso informados usa a soma dos romaneios;
// sem romaneio, a recusa e VALIDATION_ERROR.
func TestFinalizarLoteConsomeRomaneios(t *testing.T) {
	e := newEnv(t)
	lote := "/api/v1/lotes/" + s(e.seed.LoteAtivoA)
	corpo := map[string]interface{}{"data_finalizacao": e.hoje()}

	res := e.do("PATCH", lote+"/finalizar", atorA, corpo)
	assert.Equal(t, http.StatusUnprocessableEntity, res.Code, string(res.Body))
	assert.Equal(t, "VALIDATION_ERROR", res.errCode(t))

	created(t, e.do("POST", lote+"/romaneios", atorA, map[string]interface{}{"data": e.hoje(), "aves_carregadas": 120,
		"peso_liquido_g": 300000, "mortas_chegada": 2, "condenadas": 3}))
	res = expect(t, e.do("PATCH", lote+"/finalizar", atorA, corpo), http.StatusOK)
	d := res.data(t)
	assert.Equal(t, true, d["entrega_do_romaneio"])
	f := d["fechamento"].(map[string]interface{})
	assert.EqualValues(t, 115, f["aves_entregues"])
	assert.EqualValues(t, 300000, f["peso_entregue_g"])
}
