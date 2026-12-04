package server

import (
	"bytes"
	"context"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"net/textproto"
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/consentimento"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// doVoz envia o multipart do registro por voz.
func (e *env) doVoz(ator, loteID, mime, conteudo, texto string) resp {
	e.t.Helper()
	var buf bytes.Buffer
	w := multipart.NewWriter(&buf)
	if conteudo != "" {
		h := textproto.MIMEHeader{}
		h.Set("Content-Disposition", `form-data; name="audio"; filename="fala.webm"`)
		h.Set("Content-Type", mime)
		part, err := w.CreatePart(h)
		require.NoError(e.t, err)
		_, _ = part.Write([]byte(conteudo))
	}
	if texto != "" {
		_ = w.WriteField("texto", texto)
	}
	require.NoError(e.t, w.Close())
	req := httptest.NewRequest("POST", "/api/v1/lotes/"+loteID+"/voz/propostas", &buf)
	req.RemoteAddr = "192.0.2.10:4000"
	req.Header.Set("Content-Type", w.FormDataContentType())
	if ator != "" {
		req.Header.Set("Authorization", "Bearer "+e.tokens[ator])
	}
	rec := httptest.NewRecorder()
	e.srv.Router.ServeHTTP(rec, req)
	return resp{Code: rec.Code, Body: rec.Body.Bytes()}
}

// I3: registro por voz com o provedor mock; exige consentimentos e nao grava.
func TestRegistroPorVoz(t *testing.T) {
	e := newEnv(t, devIA)
	lote := s(e.seed.LoteAtivoA)
	uid := e.seed.Usuarios[seed.Produtor1.Email]
	fala := "Hoje morreram tres aves por ascite, consumo de racao 120 kg e agua 800 litros"
	antes := e.count(`SELECT count(*) FROM mortalidades WHERE lote_id = ?`, e.seed.LoteAtivoA)

	// Sem consentimentos: 428 e quais faltam.
	r := e.doVoz(atorA, lote, "text/plain", fala, "")
	assert.Equal(t, http.StatusPreconditionRequired, r.Code, string(r.Body))
	assert.Equal(t, "CONSENTIMENTO_NECESSARIO", r.errCode(t))
	falta := r.json(t)["error"].(map[string]interface{})["details"].(map[string]interface{})["consentimentos_faltando"].([]interface{})
	assert.Len(t, falta, 2)

	// So audio/imagem ainda nao basta: IAExterna tambem e exigido.
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), uid, consentimento.AudioImagem, true, "v1"))
	r = e.doVoz(atorA, lote, "text/plain", fala, "")
	assert.Equal(t, http.StatusPreconditionRequired, r.Code)
	assert.Equal(t, []interface{}{consentimento.IAExterna},
		r.json(t)["error"].(map[string]interface{})["details"].(map[string]interface{})["consentimentos_faltando"])

	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), uid, consentimento.IAExterna, true, "v1"))
	d := expect(t, e.doVoz(atorA, lote, "text/plain", fala, ""), http.StatusOK).data(t)
	assert.Equal(t, "audio", d["origem"])
	assert.Equal(t, fala, d["transcricao"], "o mock devolve o text/plain como transcricao")
	assert.Equal(t, "regras", d["extracao"], "o mock nao devolve JSON: cai nas regras")
	props := d["propostas"].([]interface{})
	require.Len(t, props, 3)
	m := props[0].(map[string]interface{})
	assert.Equal(t, "mortalidade", m["entidade"])
	assert.EqualValues(t, 3, m["payload"].(map[string]interface{})["quantidade"])
	assert.Equal(t, "Ascite", m["payload"].(map[string]interface{})["causa"])
	assert.Contains(t, d["aviso"], "Nada foi gravado")
	assert.Equal(t, antes, e.count(`SELECT count(*) FROM mortalidades WHERE lote_id = ?`, e.seed.LoteAtivoA), "a proposta nao grava")

	// Audio de verdade (sem valores na transcricao simulada): proposta vazia, sem erro.
	d = expect(t, e.doVoz(atorA, lote, "audio/webm", "bytes-de-audio", ""), http.StatusOK).data(t)
	assert.Empty(t, d["propostas"])
	// Texto direto (correcao manual da transcricao).
	d = expect(t, e.doVoz(atorA, lote, "", "", "agua 500 litros"), http.StatusOK).data(t)
	assert.Equal(t, "texto", d["origem"])
	assert.Len(t, d["propostas"], 1)

	// Validacoes e autorizacao.
	assert.Equal(t, http.StatusUnprocessableEntity, e.doVoz(atorA, lote, "image/png", "x", "").Code)
	assert.Equal(t, http.StatusUnprocessableEntity, e.doVoz(atorA, lote, "", "", "").Code)
	assert.Equal(t, http.StatusForbidden, e.doVoz(atorVis, lote, "text/plain", fala, "").Code)
	assert.Equal(t, http.StatusNotFound, e.doVoz(atorB, lote, "text/plain", fala, "").Code)
	assert.Equal(t, http.StatusUnauthorized, e.doVoz("", lote, "text/plain", fala, "").Code)
}
