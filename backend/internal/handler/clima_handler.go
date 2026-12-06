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

// ClimaHandler gerencia os endpoints de previsao do tempo.
type ClimaHandler struct {
	climaService    *service.ClimaService
	galpaoRepo      *repository.GalpaoRepository
	colaboradorRepo *repository.GranjaColaboradorRepository
	logger          *slog.Logger
}

// NewClimaHandler cria uma nova instancia de ClimaHandler.
func NewClimaHandler(climaService *service.ClimaService, galpaoRepo *repository.GalpaoRepository, colaboradorRepo *repository.GranjaColaboradorRepository, logger *slog.Logger) *ClimaHandler {
	return &ClimaHandler{
		climaService:    climaService,
		galpaoRepo:      galpaoRepo,
		colaboradorRepo: colaboradorRepo,
		logger:          logger,
	}
}

// Previsao godoc
// @Summary      Previsao do tempo
// @Description  Busca previsao do tempo baseada na latitude/longitude do galpao
// @Tags         clima
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do galpao"
// @Success      200 {object} dto.SuccessResponse{data=dto.PrevisaoTempoResponse}
// @Failure      400 {object} dto.ErrorResponse
// @Failure      404 {object} dto.ErrorResponse
// @Router       /galpoes/{id}/clima/previsao [get]
func (h *ClimaHandler) Previsao(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	galpao, err := galpaoAutorizado(c, userID)
	if err != nil {
		return
	}

	// Sem posicao propria, o galpao usa a da granja.
	lat, lon, temPosicao := h.galpaoRepo.CoordenadasDoGalpao(galpao)
	if !temPosicao {
		dto.RespondError(c, http.StatusUnprocessableEntity, "SEM_COORDENADAS", "Cadastre a localização da granja ou do galpão para ver o clima.")
		return
	}

	// MET-001 / INT-011: cache com degradacao honesta. Sem dado real, 503:
	// o app mostra o erro (ou o proprio cache), nunca uma previsao inventada.
	pc, err := h.climaService.Previsao(c.Request.Context(), lat, lon)
	if err != nil {
		h.logger.Warn("previsao do tempo indisponivel", slog.Any("error", err))
		dto.RespondError(c, http.StatusServiceUnavailable, "CLIMA_INDISPONIVEL", "Previsão do tempo indisponível no momento.")
		return
	}

	response := h.climaService.ToPrevisaoResponse(galpao.ID, pc.Previsao)
	response.UpdatedAt = pc.AtualizadoEm
	response.Stale = pc.Stale
	response.Fonte = h.climaService.Fonte()
	dto.RespondSuccess(c, http.StatusOK, response)
}

// Alertas godoc
// @Summary      Alertas climaticos
// @Description  Retorna alertas climaticos ativos baseados na previsao do tempo
// @Tags         clima
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do galpao"
// @Success      200 {object} dto.SuccessResponse{data=dto.AlertasClimaListResponse}
// @Failure      400 {object} dto.ErrorResponse
// @Router       /galpoes/{id}/clima/alertas [get]
func (h *ClimaHandler) Alertas(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	galpao, err := galpaoAutorizado(c, userID)
	if err != nil {
		return
	}

	// Sem posicao propria, o galpao usa a da granja.
	lat, lon, temPosicao := h.galpaoRepo.CoordenadasDoGalpao(galpao)
	if !temPosicao {
		dto.RespondError(c, http.StatusUnprocessableEntity, "SEM_COORDENADAS", "Cadastre a localização da granja ou do galpão para ver o clima.")
		return
	}

	pc, err := h.climaService.Previsao(c.Request.Context(), lat, lon)
	if err != nil {
		dto.RespondError(c, http.StatusServiceUnavailable, "CLIMA_INDISPONIVEL", "Previsão do tempo indisponível no momento.")
		return
	}

	alertas := h.climaService.VerificarAlertasClima(pc.Previsao)
	response := h.climaService.ToAlertasResponse(galpao.ID, alertas)

	dto.RespondSuccess(c, http.StatusOK, response)
}

// galpaoResult guarda os dados minimos do galpao para os handlers de clima.
type galpaoResult struct {
	ID        uuid.UUID
	GranjaID  *uuid.UUID
	Latitude  *float64
	Longitude *float64
}
