package handler

import (
	"net/http"

	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// AlertaHandler gerencia os endpoints de alertas automaticos.
type AlertaHandler struct {
	alertaService   *service.AlertaService
	loteRepo        *repository.LoteRepository
	colaboradorRepo *repository.GranjaColaboradorRepository
	logger          *slog.Logger
}

// NewAlertaHandler cria uma nova instancia de AlertaHandler.
func NewAlertaHandler(
	alertaService *service.AlertaService,
	loteRepo *repository.LoteRepository,
	colaboradorRepo *repository.GranjaColaboradorRepository,
	logger *slog.Logger,
) *AlertaHandler {
	return &AlertaHandler{
		alertaService:   alertaService,
		loteRepo:        loteRepo,
		colaboradorRepo: colaboradorRepo,
		logger:          logger,
	}
}

// ListByLote godoc
// @Summary      Listar alertas de um lote
// @Description  Lista todos os alertas ativos de um lote (calculados em tempo real)
// @Tags         alertas
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Success      200 {object} dto.SuccessResponse{data=[]service.Alerta}
// @Router       /lotes/{id}/alertas [get]
func (h *AlertaHandler) ListByLote(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	// SEC-002: o acesso do tecnico exige vinculo em tecnico_produtores (authz).
	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return
	}

	alertas := h.alertaService.VerificarAlertas(lote)

	if alertas == nil {
		alertas = []service.Alerta{}
	}

	dto.RespondSuccess(c, http.StatusOK, alertas)
}

// Historico godoc
// @Summary      Historico de alertas do lote
// @Description  Alertas gravados (ativos e resolvidos), do mais recente ao mais antigo (§4.10)
// @Tags         alertas
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        page query int false "Pagina" default(1)
// @Param        page_size query int false "Itens por pagina" default(20)
// @Success      200 {object} dto.SuccessResponse{data=[]model.AlertaRegistro}
// @Router       /lotes/{id}/alertas/historico [get]
func (h *AlertaHandler) Historico(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	page, pageSize := dto.ParsePagination(c)
	regs, total, err := h.alertaService.Historico(lote.ID, page, pageSize)
	if err != nil {
		h.logger.Error("Erro ao listar historico de alertas", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao listar o histórico de alertas.")
		return
	}
	dto.RespondSuccessWithPagination(c, regs, dto.NewPaginationMeta(page, pageSize, total))
}

// ListAll godoc
// @Summary      Listar todos os alertas do usuario
// @Description  Lista alertas de todos os lotes do usuario (produtor: seus lotes, tecnico: lotes vinculados)
// @Tags         alertas
// @Produce      json
// @Security     BearerAuth
// @Success      200 {object} dto.SuccessResponse{data=[]service.Alerta}
// @Router       /alertas [get]
func (h *AlertaHandler) ListAll(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	userTipo, _ := middleware.GetUserTipoFromContext(c)

	alertas, err := h.alertaService.VerificarAlertasTodosLotes(userID, userTipo)
	if err != nil {
		h.logger.Error("Erro ao verificar alertas", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao verificar alertas.")
		return
	}

	if alertas == nil {
		alertas = []service.Alerta{}
	}

	dto.RespondSuccess(c, http.StatusOK, alertas)
}
