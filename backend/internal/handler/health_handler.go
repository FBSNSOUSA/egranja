package handler

import (
	"context"
	"database/sql"
	"log/slog"
	"net/http"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/database"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/gin-gonic/gin"
)

// Version e a versao do backend exibida no /health (sobrescrita por -ldflags).
var Version = "dev"

// HealthHandler expoe /health (liveness) e /ready (readiness).
type HealthHandler struct {
	db              *sql.DB
	expectedVersion uint
	startTime       time.Time
	logger          *slog.Logger
}

// NewHealthHandler cria o handler. expectedVersion e a maior migration embutida.
func NewHealthHandler(db *sql.DB, expectedVersion uint, logger *slog.Logger) *HealthHandler {
	return &HealthHandler{db: db, expectedVersion: expectedVersion, startTime: time.Now(), logger: logger}
}

// HealthCheckResponse e a resposta do /health.
type HealthCheckResponse struct {
	Status  string `json:"status"`
	Uptime  string `json:"uptime"`
	Version string `json:"version"`
}

// ReadyResponse e a resposta do /ready. Nunca inclui a mensagem de erro do
// driver (host, usuario...): o detalhe vai so para o log (SEC-024).
type ReadyResponse struct {
	Status          string `json:"status"`
	Database        string `json:"database"`
	SchemaVersion   uint   `json:"schema_version"`
	ExpectedVersion uint   `json:"expected_version"`
}

// Check godoc
// @Summary      Liveness
// @Description  Indica que o processo esta de pe (nao consulta o banco)
// @Tags         health
// @Produce      json
// @Success      200 {object} dto.SuccessResponse{data=HealthCheckResponse}
// @Router       /health [get]
func (h *HealthHandler) Check(c *gin.Context) {
	dto.RespondSuccess(c, http.StatusOK, HealthCheckResponse{
		Status:  "ok",
		Uptime:  time.Since(h.startTime).Round(time.Second).String(),
		Version: Version,
	})
}

// Ready godoc
// @Summary      Readiness
// @Description  Verifica o banco e se o schema esta na versao esperada pelas migrations
// @Tags         health
// @Produce      json
// @Success      200 {object} dto.SuccessResponse{data=ReadyResponse}
// @Failure      503 {object} dto.ErrorResponse
// @Router       /ready [get]
func (h *HealthHandler) Ready(c *gin.Context) {
	ctx, cancel := context.WithTimeout(c.Request.Context(), 2*time.Second)
	defer cancel()

	resp := ReadyResponse{Status: "ready", Database: "ok", ExpectedVersion: h.expectedVersion}

	if err := h.db.PingContext(ctx); err != nil {
		h.logger.Warn("readiness: banco indisponivel", slog.Any("error", err))
		resp.Status, resp.Database = "unavailable", "unavailable"
		h.notReady(c, resp)
		return
	}

	v, dirty, err := database.SchemaVersion(h.db)
	switch {
	case err != nil:
		h.logger.Warn("readiness: schema_migrations ilegivel", slog.Any("error", err))
		resp.Status = "schema_missing"
	case dirty:
		resp.Status, resp.SchemaVersion = "schema_dirty", v
	case v != h.expectedVersion:
		resp.Status, resp.SchemaVersion = "schema_outdated", v
	default:
		resp.SchemaVersion = v
		dto.RespondSuccess(c, http.StatusOK, resp)
		return
	}
	h.notReady(c, resp)
}

func (h *HealthHandler) notReady(c *gin.Context, resp ReadyResponse) {
	dto.RespondErrorDetails(c, http.StatusServiceUnavailable, dto.CodeUnavailable, "Serviço indisponível.",
		map[string]interface{}{
			"status":           resp.Status,
			"database":         resp.Database,
			"schema_version":   resp.SchemaVersion,
			"expected_version": resp.ExpectedVersion,
		})
}
