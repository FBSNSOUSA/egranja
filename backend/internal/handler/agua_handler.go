package handler

import (
	"errors"
	"net/http"
	"time"

	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/go-playground/validator/v10"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// AguaHandler gerencia os endpoints de consumo de agua.
type AguaHandler struct {
	waterRepo *repository.WaterRepository
	loteRepo  *repository.LoteRepository
	validate  *validator.Validate
	logger    *slog.Logger
	dominio   *service.IndicadoresService
}

// NewAguaHandler cria uma nova instancia de AguaHandler.
func NewAguaHandler(waterRepo *repository.WaterRepository, loteRepo *repository.LoteRepository, logger *slog.Logger) *AguaHandler {
	return &AguaHandler{
		waterRepo: waterRepo,
		loteRepo:  loteRepo,
		validate:  validator.New(),
		logger:    logger,
	}
}

// List godoc
// @Summary      Listar consumos de agua
// @Description  Lista consumos de agua de um lote com paginacao
// @Tags         agua
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Success      200 {object} dto.SuccessResponse{data=[]dto.WaterConsumptionResponse}
// @Router       /lotes/{id}/water_consumptions [get]
func (h *AguaHandler) List(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	lote, err := getLoteAutenticadoHelper(c, h.loteRepo, userID, h.logger)
	if err != nil {
		return
	}

	page, perPage := dto.ParsePagination(c)

	consumptions, total, err := h.waterRepo.FindByLote(lote.ID, page, perPage)
	if err != nil {
		h.logger.Error("Erro ao listar consumos de agua", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao listar consumos de agua.")
		return
	}

	var response []dto.WaterConsumptionResponse
	for _, wc := range consumptions {
		response = append(response, dto.WaterConsumptionResponse{
			ID:               wc.ID,
			LoteID:           wc.LoteID,
			Data:             wc.Data,
			QuantidadeLitros: wc.QuantidadeLitros, LeituraHidrometroM3: wc.LeituraHidrometroM3,
			LidoEm: wc.LidoEm, TrocaHidrometro: wc.TrocaHidrometro,
			CreatedAt: wc.CreatedAt,
		})
	}

	meta := dto.NewPaginationMeta(page, perPage, total)
	dto.RespondSuccessWithPagination(c, response, meta)
}

// Create godoc
// @Summary      Registrar consumo de agua
// @Description  Registra o consumo em litros ou a leitura do hidrometro (D118: consumo derivado da leitura anterior).
// @Tags         agua
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        body body service.ConsumoAguaInput true "Dados do consumo"
// @Success      201 {object} dto.SuccessResponse{data=dto.WaterConsumptionResponse}
// @Router       /lotes/{id}/water_consumptions [post]
func (h *AguaHandler) Create(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	lote, err := getLoteAutenticadoHelper(c, h.loteRepo, userID, h.logger)
	if err != nil {
		return
	}

	var req service.ConsumoAguaInput
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Corpo da requisição inválido.")
		return
	}

	if err := h.validate.Struct(req); err != nil {
		var validationErrors validator.ValidationErrors
		if errors.As(err, &validationErrors) {
			details := make([]dto.ErrorDetail, 0, len(validationErrors))
			for _, fe := range validationErrors {
				details = append(details, dto.ErrorDetail{
					Field:   fe.Field(),
					Message: translateValidationError(fe),
				})
			}
			dto.RespondValidationError(c, details)
			return
		}
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Erro de validação.")
		return
	}

	data, err := time.Parse("2006-01-02", req.Data)
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Data inválida. Use formato YYYY-MM-DD.")
		return
	}
	if !validarRegistro(c, h.dominio, lote, data, h.logger) {
		return
	}

	var row *service.ConsumoAguaRow
	err = h.waterRepo.DB().Transaction(func(tx *gorm.DB) error {
		var err error
		row, err = service.GravarConsumoAgua(tx, lote.ID, uuid.New(), nil, false, req, data)
		return err
	})
	if err != nil {
		if respondErroDominio(c, err) {
			return
		}
		h.logger.Error("Erro ao registrar consumo de agua", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao registrar consumo de agua.")
		return
	}

	dto.RespondSuccess(c, http.StatusCreated, dto.WaterConsumptionResponse{
		ID: row.ID, LoteID: row.LoteID, Data: row.Data, QuantidadeLitros: row.QuantidadeLitros,
		LeituraHidrometroM3: row.LeituraHidrometroM3, LidoEm: row.LidoEm, TrocaHidrometro: row.TrocaHidrometro,
		CreatedAt: time.Now().UTC(),
	})
}
