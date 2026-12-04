package server

import (
	"net/http"
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func lista(t *testing.T, v interface{}) []interface{} {
	t.Helper()
	l, _ := v.([]interface{})
	return l
}

// REQ-005: o dashboard traz os indicadores oficiais (Calcular) por granja e
// respeita o escopo: o produtor B nao ve a granja A.
func TestP3C_DashboardEEscopo(t *testing.T) {
	e := newEnv(t)
	res := e.do("GET", "/api/v1/granjas/dashboard", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	d := res.data(t)
	assert.GreaterOrEqual(t, d["total_lotes_ativos"], 1.0)
	assert.Greater(t, d["total_aves"], 0.0)
	granjas := lista(t, d["granjas"])
	require.NotEmpty(t, granjas)
	achou := false
	for _, g := range granjas {
		gm := g.(map[string]interface{})
		assert.NotEqual(t, e.seed.GranjaB.String(), gm["id"], "granja de B nao aparece para A")
		if gm["id"] == e.seed.GranjaA.String() {
			achou = true
			assert.NotNil(t, gm["iep_medio"], "indicadores agregados do lote ativo do seed")
			assert.NotNil(t, gm["ica_medio"])
			lotes := lista(t, gm["lotes"])
			require.NotEmpty(t, lotes)
			l := lotes[0].(map[string]interface{})
			assert.Equal(t, e.seed.LoteAtivoA.String(), l["lote_id"])
			assert.NotNil(t, l["peso_padrao_g"])
			assert.NotNil(t, l["desvio_peso_pct"])
		}
	}
	assert.True(t, achou)

	// O valor do lote no painel e o mesmo de /indicadores (fonte unica).
	ind := e.do("GET", "/api/v1/lotes/"+s(e.seed.LoteAtivoA)+"/indicadores", atorA, nil).data(t)
	for _, g := range granjas {
		gm := g.(map[string]interface{})
		if gm["id"] == e.seed.GranjaA.String() {
			l := lista(t, gm["lotes"])[0].(map[string]interface{})
			assert.Equal(t, ind["iep"], l["iep"])
			assert.Equal(t, ind["ica"], l["ica"])
			assert.Equal(t, ind["gpd"], l["gpd"])
			assert.Equal(t, ind["mortalidade_pct"], l["mortalidade_pct"])
		}
	}

	resB := e.do("GET", "/api/v1/granjas/dashboard", atorB, nil)
	for _, g := range lista(t, resB.data(t)["granjas"]) {
		assert.NotEqual(t, e.seed.GranjaA.String(), g.(map[string]interface{})["id"])
	}

	// Tecnico vinculado a A enxerga A.
	resT := e.do("GET", "/api/v1/granjas/dashboard", atorTec, nil)
	require.Equal(t, http.StatusOK, resT.Code)
	ids := []interface{}{}
	for _, g := range lista(t, resT.data(t)["granjas"]) {
		ids = append(ids, g.(map[string]interface{})["id"])
	}
	assert.Contains(t, ids, e.seed.GranjaA.String())

	// Tecnico sem vinculo: nada.
	resX := e.do("GET", "/api/v1/granjas/dashboard", atorTecX, nil)
	assert.Empty(t, lista(t, resX.data(t)["granjas"]))
	assert.Equal(t, 0.0, resX.data(t)["total_aves"])
}

func TestP3C_ComparativoRankeiaPorIEP(t *testing.T) {
	e := newEnv(t)
	res := e.do("GET", "/api/v1/granjas/comparativo?status=todos", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	lotes := lista(t, res.data(t)["lotes"])
	require.GreaterOrEqual(t, len(lotes), 2, "lote ativo e finalizado do seed")
	var ultimo *float64
	for i, l := range lotes {
		lm := l.(map[string]interface{})
		if lm["iep"] == nil {
			continue
		}
		v := lm["iep"].(float64)
		if ultimo != nil {
			assert.LessOrEqual(t, v, *ultimo, "ordem decrescente por IEP")
		}
		ultimo = &v
		assert.Equal(t, float64(i+1), lm["ranking_iep"])
	}
	granjas := lista(t, res.data(t)["granjas"])
	require.NotEmpty(t, granjas)
	assert.Equal(t, 1.0, granjas[0].(map[string]interface{})["ranking_iep"])

	res = e.do("GET", "/api/v1/granjas/comparativo?status=xyz", atorA, nil)
	assert.Equal(t, http.StatusBadRequest, res.Code)
	assert.Equal(t, "STATUS_INVALIDO", res.errCode(t))
}

// REQ-007: a predicao sai das pesagens do seed e funciona sem provedor de IA.
func TestP3C_PredicaoSemIA(t *testing.T) {
	e := newEnv(t)
	url := "/api/v1/lotes/" + s(e.seed.LoteAtivoA) + "/predicao-peso"
	res := e.do("GET", url, atorA, nil)
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	d := res.data(t)
	p, _ := d["predicao"].(map[string]interface{})
	require.NotNil(t, p, string(res.Body))
	assert.Greater(t, p["peso_previsto_g"], 0.0)
	assert.Greater(t, p["banda_max_g"], p["banda_min_g"])
	assert.Contains(t, []interface{}{"alta", "media", "baixa"}, p["confianca"])
	assert.NotEmpty(t, p["curva"])
	assert.Nil(t, d["explicacao"], "sem explicar=1 nao ha texto")

	// Com explicar=1 e sem provedor de texto no ambiente de teste, o motivo vem no corpo.
	res = e.do("GET", url+"?explicar=1&idade_alvo=35", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	d = res.data(t)
	assert.Equal(t, 35.0, d["predicao"].(map[string]interface{})["idade_alvo"])
	ex, _ := d["explicacao"].(map[string]interface{})
	require.NotNil(t, ex)
	assert.False(t, ex["texto"] == nil && ex["indisponivel"] == nil, "ou texto ou motivo")

	res = e.do("GET", url+"?idade_alvo=0", atorA, nil)
	assert.Equal(t, "IDADE_ALVO_INVALIDA", res.errCode(t))
}

func TestP3C_AnomaliasDetectaQuedaDeAgua(t *testing.T) {
	e := newEnv(t)
	url := "/api/v1/lotes/" + s(e.seed.LoteAtivoA) + "/anomalias"
	res := e.do("GET", url, atorA, nil)
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	assert.NotNil(t, res.data(t)["anomalias"], "lista, nunca null")

	// Derruba a agua do ultimo dia registrado: queda critica (regra do service).
	require.NoError(t, e.db.Exec(`UPDATE water_consumptions SET quantidade_litros = 1
		WHERE lote_id = ? AND data = (SELECT max(data) FROM water_consumptions WHERE lote_id = ?)`,
		e.seed.LoteAtivoA, e.seed.LoteAtivoA).Error)
	res = e.do("GET", url, atorTec, nil)
	require.Equal(t, http.StatusOK, res.Code)
	var tipos []interface{}
	for _, a := range lista(t, res.data(t)["anomalias"]) {
		am := a.(map[string]interface{})
		tipos = append(tipos, am["tipo"])
		if am["tipo"] == service.AnomaliaAguaQueda {
			assert.Equal(t, service.SeveridadeCritica, am["severidade"])
		}
	}
	assert.Contains(t, tipos, service.AnomaliaAguaQueda)
}
