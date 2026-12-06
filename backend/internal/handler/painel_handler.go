package handler

import (
	"log/slog"
	"net/http"
	"strconv"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
)

// PainelHandler serve o dashboard e o comparativo entre granjas e lotes
// (REQ-005) e a predicao/anomalias do lote (REQ-007). O escopo vem de
// FindAcessiveis (proprio, colaborado, tecnico vinculado) e as rotas de lote
// passam pelo authz.
type PainelHandler struct {
	painel  *service.PainelService
	analise *service.AnaliseService
	logger  *slog.Logger
}

// NewPainelHandler cria o handler.
func NewPainelHandler(painel *service.PainelService, analise *service.AnaliseService, logger *slog.Logger) *PainelHandler {
	return &PainelHandler{painel: painel, analise: analise, logger: logger}
}

// Dashboard godoc
// @Summary  Dashboard consolidado (lotes ativos, indicadores oficiais por granja)
// @Router   /granjas/dashboard [get]
func (h *PainelHandler) Dashboard(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	r, err := h.painel.Dashboard(userID)
	if err != nil {
		h.logger.Error("erro ao gerar dashboard", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao gerar dashboard.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, r)
}

// Comparativo godoc
// @Summary  Comparativo entre granjas e lotes, ranqueado por IEP
// @Param    status query string false "ativo (padrao), finalizado ou todos"
// @Router   /granjas/comparativo [get]
func (h *PainelHandler) Comparativo(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	status := c.DefaultQuery("status", service.PainelAtivos)
	switch status {
	case service.PainelAtivos, service.PainelFinalizado, service.PainelTodos:
	default:
		dto.RespondError(c, http.StatusBadRequest, "STATUS_INVALIDO", "Use status=ativo, finalizado ou todos.")
		return
	}
	r, err := h.painel.Comparativo(userID, status)
	if err != nil {
		h.logger.Error("erro ao gerar comparativo", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao gerar comparativo.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, r)
}

func queryBool(c *gin.Context, k string) bool {
	v, _ := strconv.ParseBool(c.Query(k))
	return v
}

// PredicaoPeso godoc
// @Summary  Predicao de peso do lote (curva ajustada as pesagens e ao benchmark)
// @Param    idade_alvo query int false "idade em dias (padrao: data prevista de abate)"
// @Param    explicar query bool false "pede o texto explicativo da IA (opcional)"
// @Router   /lotes/{id}/predicao-peso [get]
func (h *PainelHandler) PredicaoPeso(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return
	}
	alvo := 0
	if v := c.Query("idade_alvo"); v != "" {
		n, e := strconv.Atoi(v)
		if e != nil || n < 1 || n > 70 {
			dto.RespondError(c, http.StatusBadRequest, "IDADE_ALVO_INVALIDA", "idade_alvo deve ser um número de dias entre 1 e 70.")
			return
		}
		alvo = n
	}
	r, err := h.analise.PredicaoPeso(c.Request.Context(), userID, lote, alvo, queryBool(c, "explicar"))
	if err != nil {
		h.logger.Error("erro na predicao de peso", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao calcular a predicao de peso.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, r)
}

// Anomalias godoc
// @Summary  Anomalias do lote (queda de agua/racao, mortalidade acima do normal)
// @Param    explicar query bool false "pede o texto explicativo da IA (opcional)"
// @Router   /lotes/{id}/anomalias [get]
func (h *PainelHandler) Anomalias(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return
	}
	r, err := h.analise.Anomalias(c.Request.Context(), userID, lote, queryBool(c, "explicar"))
	if err != nil {
		h.logger.Error("erro na deteccao de anomalias", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao detectar anomalias.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, r)
}
