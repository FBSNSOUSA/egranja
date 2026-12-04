package server

import (
	"bytes"
	"net/http"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/operacional"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// L12: PDF de auditoria sanitaria por lote e por granja.
func TestAuditoriaSanitariaPDF(t *testing.T) {
	e := newEnv(t)
	e.addOperador()
	doc := "12345678901"
	require.NoError(t, e.db.Create(&model.Visitante{GranjaID: e.seed.GranjaA, Nome: "Maria Visita", Documento: &doc,
		DataEntrada: time.Now().AddDate(0, 0, -2)}).Error)

	lote := "/api/v1/lotes/" + s(e.seed.LoteAtivoA) + "/auditoria-sanitaria.pdf"
	granja := "/api/v1/granjas/" + s(e.seed.GranjaA) + "/auditoria-sanitaria.pdf"
	for _, url := range []string{lote, granja} {
		r := expect(t, e.do("GET", url, atorA, nil), http.StatusOK)
		assert.True(t, bytes.HasPrefix(r.Body, []byte("%PDF-")), url)
		assert.Greater(t, len(r.Body), 1500)
		// Operador nao ve gestao; BOLA e papel.
		assert.Equal(t, http.StatusForbidden, e.do("GET", url, atorOperador, nil).Code, url)
		assert.Equal(t, http.StatusNotFound, e.do("GET", url, atorB, nil).Code, url)
		assert.Equal(t, http.StatusUnauthorized, e.do("GET", url, "", nil).Code, url)
	}
	expect(t, e.do("GET", granja, atorVis, nil), http.StatusOK)

	// Dados do PDF: visitante com documento mascarado (D62) e dados do lote.
	var l model.Lote
	require.NoError(t, e.db.First(&l, "id = ?", e.seed.LoteAtivoA).Error)
	aud, err := operacional.ColetarAuditoria(e.db, e.seed.GranjaA, &l, time.Now())
	require.NoError(t, err)
	require.NotEmpty(t, aud.Visitantes)
	achou := false
	for _, v := range aud.Visitantes {
		assert.NotContains(t, v.Documento, "12345678901")
		if v.Nome == "Maria Visita" {
			achou = true
			assert.Equal(t, "*******8901", v.Documento)
		}
	}
	assert.True(t, achou)
	require.Len(t, aud.Lotes, 1)
	assert.Greater(t, aud.Lotes[0].MortalidadeTot, 0)
	assert.NotEmpty(t, aud.Pragas)
}
