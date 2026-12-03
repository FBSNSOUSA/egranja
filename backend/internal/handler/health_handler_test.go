package handler

import (
	"database/sql"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/gin-gonic/gin"
	_ "github.com/jackc/pgx/v5/stdlib"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func healthRouter(t *testing.T, db *sql.DB) *gin.Engine {
	t.Helper()
	h := NewHealthHandler(db, 2, logging.Discard())
	r := gin.New()
	r.GET("/health", h.Check)
	r.GET("/ready", h.Ready)
	return r
}

func TestHealth_LivenessNaoDependeDoBanco(t *testing.T) {
	db, err := sql.Open("pgx", "postgres://u:p@127.0.0.1:1/x?connect_timeout=1")
	require.NoError(t, err)
	defer db.Close()

	w := httptest.NewRecorder()
	healthRouter(t, db).ServeHTTP(w, httptest.NewRequest(http.MethodGet, "/health", nil))
	assert.Equal(t, http.StatusOK, w.Code)

	var body struct {
		Data HealthCheckResponse `json:"data"`
	}
	require.NoError(t, json.Unmarshal(w.Body.Bytes(), &body))
	assert.Equal(t, "ok", body.Data.Status)
	assert.NotEmpty(t, body.Data.Version)
}

// SEC-024: banco fora do ar responde 503 sem vazar a mensagem do driver.
func TestReady_BancoIndisponivel(t *testing.T) {
	db, err := sql.Open("pgx", "postgres://usuario-secreto:p@127.0.0.1:1/x?connect_timeout=1")
	require.NoError(t, err)
	defer db.Close()

	w := httptest.NewRecorder()
	healthRouter(t, db).ServeHTTP(w, httptest.NewRequest(http.MethodGet, "/ready", nil))
	assert.Equal(t, http.StatusServiceUnavailable, w.Code)
	assert.Contains(t, w.Body.String(), `"code":"SERVICE_UNAVAILABLE"`)
	assert.NotContains(t, w.Body.String(), "usuario-secreto")
	assert.NotContains(t, w.Body.String(), "127.0.0.1")
}
