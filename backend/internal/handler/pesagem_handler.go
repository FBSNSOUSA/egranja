package handler

import (
	"errors"
	"net/http"
	"time"

	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/go-playground/validator/v10"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// PesagemHandler gerencia os endpoints de pesagens.
type PesagemHandler struct {
	pesagemRepo *repository.PesagemRepository
	loteRepo    *repository.LoteRepository
	blockchain  *service.BlockchainService
	validate    *validator.Validate
	logger      *slog.Logger
	dominio     *service.IndicadoresService
}

// NewPesagemHandler cria uma nova instancia de PesagemHandler.
func NewPesagemHandler(pesagemRepo *repository.PesagemRepository, loteRepo *repository.LoteRepository, blockchain *service.BlockchainService, logger *slog.Logger) *PesagemHandler {
	return &PesagemHandler{
		pesagemRepo: pesagemRepo,
		loteRepo:    loteRepo,
		blockchain:  blockchain,
		validate:    validator.New(),
		logger:      logger,
	}
}

// List godoc
// @Summary      Listar pesagens
// @Description  Lista pesagens de um lote com paginacao
// @Tags         pesagens
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        page query int false "Pagina" default(1)
// @Param        per_page query int false "Itens por pagina" default(20)
// @Success      200 {object} dto.SuccessResponse{data=[]dto.PesagemResponse}
// @Router       /lotes/{id}/pesagens [get]
func (h *PesagemHandler) List(c *gin.Context) {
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

	pesagens, total, err := h.pesagemRepo.FindByLote(lote.ID, page, perPage)
	if err != nil {
		h.logger.Error("Erro ao listar pesagens", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao listar pesagens.")
		return
	}

	var response []dto.PesagemResponse
	for _, p := range pesagens {
		response = append(response, buildPesagemResponse(lote, &p))
	}

	meta := dto.NewPaginationMeta(page, perPage, total)
	dto.RespondSuccessWithPagination(c, response, meta)
}

// Create godoc
// @Summary      Criar pesagem
// @Description  Cria uma nova pesagem com items (amostras) nested
// @Tags         pesagens
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        body body dto.CreatePesagemRequest true "Dados da pesagem"
// @Success      201 {object} dto.SuccessResponse{data=dto.PesagemResponse}
// @Failure      400 {object} dto.ErrorResponse
// @Router       /lotes/{id}/pesagens [post]
func (h *PesagemHandler) Create(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	lote, err := getLoteAutenticadoHelper(c, h.loteRepo, userID, h.logger)
	if err != nil {
		return
	}

	var req dto.CreatePesagemRequest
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

	// D24: ave a ave (CV e uniformidade) ou em grupo; pesos em gramas.
	montada, err := service.MontarPesagem(lote.ID, data, req)
	if err != nil {
		if !respondErroDominio(c, err) {
			dto.RespondInternalError(c, "Erro ao montar a pesagem.")
		}
		return
	}
	pesagem := *montada
	quantidadeTotal, pesoTotal := pesagem.QuantidadeTotal, pesagem.PesoTotal

	// Pesagem e evento da trilha de auditoria na mesma transacao (D17).
	err = h.loteRepo.DB().WithContext(c.Request.Context()).Transaction(func(tx *gorm.DB) error {
		if err := repository.NewPesagemRepository(tx).Create(&pesagem); err != nil {
			return err
		}
		if service.HookPesagemRegistrada != nil {
			if err := service.HookPesagemRegistrada(tx, lote.ID, pesagem.IdadeProgramada, userID); err != nil {
				return err
			}
		}
		if h.blockchain == nil {
			return nil
		}
		return h.blockchain.RegistrarEventoTx(tx, lote.ID, "pesagem", map[string]interface{}{
			"data":         data.Format("2006-01-02"),
			"quantidade":   quantidadeTotal,
			"peso_total_g": pesoTotal,
			"peso_medio_g": pesagem.PesoMedio,
			"metodo":       pesagem.Metodo,
		})
	})
	if err != nil {
		h.logger.Error("Erro ao criar pesagem", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao criar pesagem.")
		return
	}

	resp := buildPesagemResponse(lote, &pesagem)
	dto.RespondSuccess(c, http.StatusCreated, resp)
}

// Get godoc
// @Summary      Detalhes da pesagem
// @Description  Retorna os detalhes de uma pesagem com seus items
// @Tags         pesagens
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        pid path string true "ID da pesagem"
// @Success      200 {object} dto.SuccessResponse{data=dto.PesagemResponse}
// @Router       /lotes/{id}/pesagens/{pid} [get]
func (h *PesagemHandler) Get(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	lote, err := getLoteAutenticadoHelper(c, h.loteRepo, userID, h.logger)
	if err != nil {
		return
	}

	pid, err := uuid.Parse(c.Param("pid"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "ID da pesagem inválido.")
		return
	}

	pesagem, err := h.pesagemRepo.FindByID(lote.ID, pid)
	if err != nil {
		if errors.Is(err, repository.ErrPesagemNotFound) {
			dto.RespondNotFound(c, "Pesagem não encontrada.")
			return
		}
		h.logger.Error("Erro ao buscar pesagem", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao buscar pesagem.")
		return
	}

	resp := buildPesagemResponse(lote, pesagem)
	dto.RespondSuccess(c, http.StatusOK, resp)
}

func buildPesagemResponse(lote *model.Lote, p *model.Pesagem) dto.PesagemResponse {
	idade, padrao, desvio := service.DesvioPesagem(lote, p.Data, p.PesoMedio)
	resp := dto.PesagemResponse{
		ID:              p.ID,
		LoteID:          p.LoteID,
		Data:            p.Data,
		IdadeDias:       idade,
		Metodo:          p.Metodo,
		QuantidadeTotal: p.QuantidadeTotal,
		PesoTotalG:      p.PesoTotal,
		PesoMedioG:      p.PesoMedio,
		CVPct:           p.CVPct,
		UniformidadePct: p.UniformidadePct,
		IdadeProgramada: p.IdadeProgramada,
		PesoPadraoG:     padrao,
		DesvioPct:       desvio,
		CreatedAt:       p.CreatedAt,
	}

	for _, item := range p.Items {
		resp.Items = append(resp.Items, dto.PesagemItemResponse{
			ID:         item.ID,
			Quantidade: item.Quantidade,
			PesoG:      item.Peso,
			PesoMedioG: item.PesoMedio,
		})
	}

	return resp
}
