package handler

import (
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strconv"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
)

// SyncHandler expoe o protocolo de sync offline-first (D30/D31, docs/sync.md).
//
// A autorizacao e por objeto em CADA operacao (SEC-022): o service chama
// internal/authz com Write no pai (lote, galpao ou granja) de cada item, e o
// pull so devolve linhas das granjas que o usuario le.
type SyncHandler struct {
	svc    *service.SyncService
	logger *slog.Logger
}

// NewSyncHandler cria o handler.
func NewSyncHandler(svc *service.SyncService, logger *slog.Logger) *SyncHandler {
	return &SyncHandler{svc: svc, logger: logger}
}

// Push godoc
// @Summary      Enviar operacoes offline
// @Description  Aplica as operacoes em ordem, cada uma na sua transacao, idempotente por op_id
// @Tags         sync
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        body body service.SyncPushRequest true "Operacoes"
// @Success      200 {object} dto.SuccessResponse{data=service.SyncPushResponse}
// @Router       /sync/push [post]
func (h *SyncHandler) Push(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	var req service.SyncPushRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	if len(req.Ops) == 0 {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeValidation, "Envie ao menos uma operação.")
		return
	}
	if len(req.Ops) > service.SyncMaxOpsPorPush {
		dto.RespondErrorDetails(c, http.StatusRequestEntityTooLarge, dto.CodePayloadTooLarge,
			fmt.Sprintf("No máximo %d operações por envio.", service.SyncMaxOpsPorPush),
			map[string]interface{}{"max_ops": service.SyncMaxOpsPorPush})
		return
	}
	resp, err := h.svc.Push(c.Request.Context(), userID, req)
	if err != nil {
		h.logger.Error("sync push", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao sincronizar.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, resp)
}

// Pull godoc
// @Summary      Receber mudancas do servidor
// @Description  Delta desde o cursor (relogio do servidor), com tombstones; sem cursor, carga completa
// @Tags         sync
// @Produce      json
// @Security     BearerAuth
// @Param        cursor query string false "Cursor devolvido pelo pull anterior"
// @Param        limit  query int    false "Maximo de mudancas (padrao 500, maximo 1000)"
// @Success      200 {object} dto.SuccessResponse{data=service.SyncPullResponse}
// @Router       /sync/pull [get]
func (h *SyncHandler) Pull(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	limit := 0
	if v := c.Query("limit"); v != "" {
		n, err := strconv.Atoi(v)
		if err != nil || n <= 0 {
			dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "limit inválido.")
			return
		}
		limit = n
	}
	resp, err := h.svc.Pull(c.Request.Context(), userID, c.Query("cursor"), limit)
	if errors.Is(err, service.ErrSyncCursorInvalido) {
		dto.RespondError(c, http.StatusBadRequest, "CURSOR_INVALIDO", "Cursor de sincronização inválido. Refaça a carga completa.")
		return
	}
	if err != nil {
		h.logger.Error("sync pull", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao sincronizar.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, resp)
}
