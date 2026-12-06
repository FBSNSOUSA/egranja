package server

import (
	"bytes"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"net/textproto"
	"strings"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// uploadAlvo envia uma foto com lote_id ou granja_id (ou nenhum, perfil).
func (e *p2cEnv) uploadAlvo(ator, campo, id, contexto string) resp {
	e.t.Helper()
	var buf bytes.Buffer
	w := multipart.NewWriter(&buf)
	if campo != "" {
		_ = w.WriteField(campo, id)
	}
	_ = w.WriteField("contexto", contexto)
	h := make(textproto.MIMEHeader)
	h.Set("Content-Disposition", `form-data; name="file"; filename="f.png"`)
	h.Set("Content-Type", "image/png")
	part, _ := w.CreatePart(h)
	_, _ = part.Write(pngBytes)
	_ = w.Close()
	req := httptest.NewRequest(http.MethodPost, "/api/v1/upload", &buf)
	req.RemoteAddr = "192.0.2.10:4000"
	req.Header.Set("Content-Type", w.FormDataContentType())
	req.Header.Set("Authorization", "Bearer "+e.tokens[ator])
	rec := httptest.NewRecorder()
	e.srv.Router.ServeHTTP(rec, req)
	return resp{Code: rec.Code, Body: rec.Body.Bytes()}
}

func (e *p2cEnv) midiaID(r resp) string {
	e.t.Helper()
	require.Equal(e.t, http.StatusCreated, r.Code, string(r.Body))
	return r.data(e.t)["id"].(string)
}

// Foto de perfil: midia do proprio usuario, invisivel aos demais (000301).
func TestMidia_FotoDePerfil(t *testing.T) {
	e := newP2C(t)
	r := e.uploadAlvo(atorA, "", "", "perfil")
	id := e.midiaID(r)
	assert.Contains(t, r.data(t)["url"], "/usuarios/"+s(e.seed.Usuarios["joao.produtor@granjex.dev"])+"/perfil/")

	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/midias/"+id, atorB, nil).Code)
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("PUT", "/api/v1/auth/profile/foto", atorB, map[string]interface{}{"midia_id": id}).Code,
		"B nao usa a midia de A como foto")

	require.Equal(t, http.StatusOK, e.do("PUT", "/api/v1/auth/profile/foto", atorA, map[string]interface{}{"midia_id": id}).Code)
	p := e.do("GET", "/api/v1/auth/profile", atorA, nil)
	assert.Equal(t, id, p.data(t)["foto_midia_id"])
	require.Equal(t, http.StatusOK, e.do("PUT", "/api/v1/auth/profile/foto", atorA, map[string]interface{}{"midia_id": nil}).Code)
	assert.Nil(t, e.do("GET", "/api/v1/auth/profile", atorA, nil).data(t)["foto_midia_id"])
}

// Foto da granja e fotos da biosseguridade: midia da granja, authz pela granja.
func TestMidia_FotoDaGranjaEBiosseguranca(t *testing.T) {
	e := newP2C(t)
	granjaA, granjaB := s(e.seed.GranjaA), s(e.seed.GranjaB)

	assert.Equal(t, http.StatusNotFound, e.uploadAlvo(atorB, "granja_id", granjaA, "granja").Code)
	assert.Equal(t, http.StatusForbidden, e.uploadAlvo(atorVis, "granja_id", granjaA, "granja").Code)
	assert.Equal(t, http.StatusBadRequest, e.uploadAlvo(atorA, "", "", "granja").Code, "granja_id obrigatorio")
	foto := e.midiaID(e.uploadAlvo(atorA, "granja_id", granjaA, "granja"))
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/midias/"+foto, atorTec, nil).Code, "tecnico vinculado le")
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/midias/"+foto, atorB, nil).Code)

	require.Equal(t, http.StatusOK, e.do("PUT", "/api/v1/granjas/"+granjaA+"/foto", atorA, map[string]interface{}{"midia_id": foto}).Code)
	assert.Equal(t, foto, e.do("GET", "/api/v1/granjas/"+granjaA, atorA, nil).data(t)["foto_midia_id"])
	assert.Equal(t, http.StatusNotFound, e.do("PUT", "/api/v1/granjas/"+granjaA+"/foto", atorB, map[string]interface{}{"midia_id": foto}).Code)
	chat := e.midiaID(e.uploadAlvo(atorA, "lote_id", s(e.seed.LoteAtivoA), "chat"))
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("PUT", "/api/v1/granjas/"+granjaA+"/foto", atorA, map[string]interface{}{"midia_id": chat}).Code)

	// Checklist de biosseguridade guarda midia_ids (nao URLs).
	fotoBio := e.midiaID(e.uploadAlvo(atorA, "granja_id", granjaA, "biosseguranca"))
	fotoBioB := e.midiaID(e.uploadAlvo(atorB, "granja_id", granjaB, "biosseguranca"))
	itens := func(midia string) []map[string]interface{} {
		out := []map[string]interface{}{}
		for i, it := range sanidade.ItensBiosseguranca {
			r := map[string]interface{}{"codigo": it.Codigo, "conforme": true}
			if i == 0 {
				r["midia_ids"] = []string{midia}
			}
			out = append(out, r)
		}
		return out
	}
	hoje := time.Now().Format("2006-01-02")
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", "/api/v1/granjas/"+granjaA+"/biosseguranca", atorA,
		map[string]interface{}{"data": hoje, "itens": itens(fotoBioB)}).Code, "foto de outra granja")
	r := e.do("POST", "/api/v1/granjas/"+granjaA+"/biosseguranca", atorA, map[string]interface{}{"data": hoje, "itens": itens(fotoBio)})
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	assert.Contains(t, string(r.Body), fotoBio)
	assert.NotContains(t, string(r.Body), "memory://")
}

// Checklist diario guarda o midia_id da foto, nao a URL que expira.
func TestMidia_ChecklistGuardaMidiaID(t *testing.T) {
	e := newP2C(t)
	lote := s(e.seed.LoteAtivoA)
	foto := e.midiaID(e.uploadAlvo(atorA, "lote_id", lote, "checklist"))
	outro := e.midiaID(e.uploadAlvo(atorB, "lote_id", s(e.seed.LoteAtivoB), "checklist"))
	dia := time.Now().AddDate(0, 0, -1).Format("2006-01-02")
	body := func(m string) map[string]interface{} {
		return map[string]interface{}{"data": dia, "itens": []map[string]interface{}{
			{"descricao": "Bebedouros limpos", "completado": true, "midia_id": m}}}
	}
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", "/api/v1/lotes/"+lote+"/checklists", atorA, body(outro)).Code)
	r := e.do("POST", "/api/v1/lotes/"+lote+"/checklists", atorA, body(foto))
	require.Contains(t, []int{http.StatusCreated, http.StatusOK}, r.Code, string(r.Body)) // 200 se o seed ja tem o do dia
	assert.Contains(t, string(r.Body), `"midia_id":"`+foto+`"`)
	assert.False(t, strings.Contains(string(r.Body), "foto_url"))

	// O mesmo vale no sync.
	res := e.env.push(atorA, uuid.New(), op("checklist", "upsert", uuid.New(), map[string]interface{}{
		"lote_id": lote, "data": time.Now().AddDate(0, 0, -2).Format("2006-01-02"),
		"itens": []map[string]interface{}{{"descricao": "Cortinas", "completado": true, "midia_id": outro}}}))[0]
	assert.Equal(t, "rejected", res.Status)
}
