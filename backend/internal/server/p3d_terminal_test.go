package server

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// doKey chama uma rota publica do terminal com a chave do dispositivo.
func (e *env) doKey(method, path, chave string, body interface{}) resp {
	e.t.Helper()
	var rdr *bytes.Reader
	if body != nil {
		raw, err := json.Marshal(body)
		require.NoError(e.t, err)
		rdr = bytes.NewReader(raw)
	} else {
		rdr = bytes.NewReader(nil)
	}
	req := httptest.NewRequest(method, path, rdr)
	req.RemoteAddr = "192.0.2.77:4000"
	req.Header.Set("Content-Type", "application/json")
	if chave != "" {
		req.Header.Set("X-Terminal-Key", chave)
	}
	w := httptest.NewRecorder()
	e.srv.Router.ServeHTTP(w, req)
	return resp{Code: w.Code, Body: w.Body.Bytes()}
}

// L7: dispositivo, PIN, token curto preso ao galpao e whitelist.
func TestTerminalFluxoCompleto(t *testing.T) {
	e := newEnv(t)
	opID := e.addOperador()
	gA1 := "/api/v1/galpoes/" + s(e.seed.GalpaoA1)
	granja := "/api/v1/granjas/" + s(e.seed.GranjaA)

	// Administracao: so dono e editor.
	assert.Equal(t, http.StatusForbidden, e.do("POST", gA1+"/terminais", atorOperador, map[string]interface{}{"nome": "Tablet"}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", gA1+"/terminais", atorVis, map[string]interface{}{"nome": "Tablet"}).Code)
	assert.Equal(t, http.StatusNotFound, e.do("POST", gA1+"/terminais", atorB, map[string]interface{}{"nome": "Tablet"}).Code)
	disp := created(t, e.do("POST", gA1+"/terminais", atorA, map[string]interface{}{"nome": "Tablet do galpao 1"}))
	chave := disp["chave"].(string)
	require.NotEmpty(t, chave)
	lista := expect(t, e.do("GET", gA1+"/terminais", atorA, nil), http.StatusOK).json(t)["data"].([]interface{})
	require.Len(t, lista, 2, "tablet do seed + o recem-criado")
	assert.NotContains(t, lista[1].(map[string]interface{}), "chave")
	assert.EqualValues(t, 0, e.count(`SELECT count(*) FROM terminal_dispositivos WHERE chave_hash = ?`, chave), "so o hash e guardado")

	// PIN: formato, papel do alvo e permissao.
	pin := granja + "/operadores/" + s(opID) + "/pin"
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("PUT", pin, atorA, map[string]interface{}{"pin": "12"}).Code)
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("PUT", pin, atorA, map[string]interface{}{"pin": "12ab"}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("PUT", pin, atorOperador, map[string]interface{}{"pin": "1234"}).Code)
	assert.Equal(t, http.StatusUnprocessableEntity,
		e.do("PUT", granja+"/operadores/"+s(uuid.New())+"/pin", atorA, map[string]interface{}{"pin": "1234"}).Code, "alvo sem papel na granja")
	assert.Equal(t, http.StatusNoContent, e.do("PUT", pin, atorA, map[string]interface{}{"pin": "4321"}).Code)
	ops := expect(t, e.do("GET", granja+"/operadores", atorA, nil), http.StatusOK).json(t)["data"].([]interface{})
	tem := false
	for _, o := range ops {
		if m := o.(map[string]interface{}); m["usuario_id"] == s(opID) {
			tem = m["tem_pin"].(bool)
		}
	}
	assert.True(t, tem)

	// Tablet: sem chave nao ha nada; com a chave lista os operadores com PIN.
	assert.Equal(t, http.StatusUnauthorized, e.doKey("GET", "/api/v1/terminal/operadores", "", nil).Code)
	assert.Equal(t, http.StatusUnauthorized, e.doKey("GET", "/api/v1/terminal/operadores", "chave-errada", nil).Code)
	r := expect(t, e.doKey("GET", "/api/v1/terminal/operadores", chave, nil), http.StatusOK).data(t)
	assert.Len(t, r["operadores"], 2, "Pedro (seed) e o operador do teste")
	assert.Equal(t, s(e.seed.GalpaoA1), r["terminal"].(map[string]interface{})["galpao_id"])

	// Login: PIN errado nao entra; 5 erros bloqueiam; o certo entra.
	login := func(p string) resp {
		return e.doKey("POST", "/api/v1/terminal/login", chave, map[string]interface{}{"usuario_id": opID, "pin": p})
	}
	assert.Equal(t, http.StatusUnauthorized, login("0000").Code)
	for i := 0; i < 4; i++ {
		login("0000")
	}
	r2 := login("4321")
	assert.Equal(t, http.StatusTooManyRequests, r2.Code, "bloqueado apos 5 falhas")
	assert.Equal(t, "PIN_BLOQUEADO", r2.errCode(t))
	e.db.Exec(`UPDATE terminal_pins SET bloqueado_ate = NULL`)
	ok := expect(t, login("4321"), http.StatusOK).data(t)
	tok := ok["access_token"].(string)
	assert.EqualValues(t, 7200, ok["expires_in"])
	e.tokens["terminal"] = tok

	// Contexto do terminal.
	ctx := expect(t, e.do("GET", "/api/v1/terminal/contexto", "terminal", nil), http.StatusOK).data(t)
	assert.Equal(t, s(e.seed.LoteAtivoA), ctx["lote_ativo"].(map[string]interface{})["id"])

	// Registro diario do galpao: permitido. Outro galpao e rotas fora da whitelist: nao.
	lote := "/api/v1/lotes/" + s(e.seed.LoteAtivoA)
	created(t, e.do("POST", lote+"/mortalidades", "terminal", map[string]interface{}{"data": e.hoje(), "quantidade": 2}))
	res := e.do("GET", "/api/v1/lotes", "terminal", nil)
	assert.Equal(t, http.StatusForbidden, res.Code)
	assert.Equal(t, "TERMINAL_ROTA_NAO_PERMITIDA", res.errCode(t))
	assert.Equal(t, http.StatusForbidden, e.do("GET", granja+"/caixa", "terminal", nil).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", "/api/v1/lotes", "terminal", map[string]interface{}{}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("PATCH", lote+"/finalizar", "terminal", map[string]interface{}{}).Code)

	outro := created(t, e.do("POST", "/api/v1/lotes", atorA, map[string]interface{}{"galpao_id": e.seed.GalpaoA2,
		"data_alojamento": e.hoje(), "data_prevista_abate": time.Now().AddDate(0, 0, 40).Format("2006-01-02"), "quantidade": 500, "tipo": "Misto"}))
	loteOutro := "/api/v1/lotes/" + outro["id"].(string)
	assert.Equal(t, http.StatusNotFound, e.do("POST", loteOutro+"/mortalidades", "terminal",
		map[string]interface{}{"data": e.hoje(), "quantidade": 1}).Code, "galpao fora do escopo do token")
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/galpoes/"+s(e.seed.GalpaoA2)+"/pragas/pontos", "terminal", nil).Code)

	// Sync com o token do terminal: o galpao do escopo aplica; o outro e recusado.
	dev := uuid.New()
	rs := e.push("terminal", dev,
		op("mortalidade", "upsert", uuid.New(), map[string]interface{}{"lote_id": s(e.seed.LoteAtivoA), "data": e.hoje(), "quantidade": 1}),
		op("mortalidade", "upsert", uuid.New(), map[string]interface{}{"lote_id": outro["id"], "data": e.hoje(), "quantidade": 1}))
	assert.Equal(t, "applied", rs[0].Status, "%v", rs[0].Error)
	assert.Equal(t, "rejected", rs[1].Status)

	// O token de terminal nao serve para rotas de conta e o refresh nao existe para ele.
	assert.Equal(t, http.StatusForbidden, e.do("GET", "/api/v1/auth/profile", "terminal", nil).Code)

	// Revogar o dispositivo derruba o token em uso e a chave.
	assert.Equal(t, http.StatusNoContent, e.do("DELETE", "/api/v1/terminais/"+disp["id"].(string), atorA, nil).Code)
	assert.Equal(t, http.StatusUnauthorized, e.do("GET", "/api/v1/terminal/contexto", "terminal", nil).Code)
	assert.Equal(t, http.StatusUnauthorized, e.doKey("GET", "/api/v1/terminal/operadores", chave, nil).Code)

	// Operador removido da granja nao entra mais, mesmo com PIN.
	disp2 := created(t, e.do("POST", gA1+"/terminais", atorA, map[string]interface{}{"nome": "Novo"}))
	e.db.Exec(`DELETE FROM granja_colaboradores WHERE usuario_id = ?`, opID)
	assert.Equal(t, http.StatusUnauthorized, e.doKey("POST", "/api/v1/terminal/login", disp2["chave"].(string),
		map[string]interface{}{"usuario_id": opID, "pin": "4321"}).Code)
}
