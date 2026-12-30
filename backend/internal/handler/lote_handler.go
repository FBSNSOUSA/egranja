package handler

import (
	"errors"
	"net/http"
	"time"

	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/operacional"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/go-playground/validator/v10"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// LoteHandler gerencia os endpoints de lotes.
type LoteHandler struct {
	loteRepo        *repository.LoteRepository
	galpaoRepo      *repository.GalpaoRepository
	granjaRepo      *repository.GranjaRepository
	colaboradorRepo *repository.GranjaColaboradorRepository
	indicadores     *service.IndicadoresService
	blockchain      *service.BlockchainService
	validate        *validator.Validate
	az              *authz.Authorizer
	logger          *slog.Logger
}

// NewLoteHandler cria uma nova instancia de LoteHandler.
func NewLoteHandler(
	loteRepo *repository.LoteRepository,
	galpaoRepo *repository.GalpaoRepository,
	granjaRepo *repository.GranjaRepository,
	colaboradorRepo *repository.GranjaColaboradorRepository,
	indicadores *service.IndicadoresService,
	blockchain *service.BlockchainService,
	logger *slog.Logger,
) *LoteHandler {
	return &LoteHandler{
		loteRepo:        loteRepo,
		galpaoRepo:      galpaoRepo,
		granjaRepo:      granjaRepo,
		colaboradorRepo: colaboradorRepo,
		indicadores:     indicadores,
		blockchain:      blockchain,
		validate:        validator.New(),
		logger:          logger,
	}
}

// List godoc
// @Summary      Listar lotes
// @Description  Lista lotes acessiveis ao usuario autenticado com paginacao e filtro de status
// @Tags         lotes
// @Produce      json
// @Security     BearerAuth
// @Param        status query string false "Filtro de status (ativo, finalizado)"
// @Param        page query int false "Pagina" default(1)
// @Param        per_page query int false "Itens por pagina" default(20)
// @Success      200 {object} dto.SuccessResponse{data=[]dto.LoteResponse}
// @Router       /lotes [get]
func (h *LoteHandler) List(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	status := c.Query("status")
	page, perPage := dto.ParsePagination(c)

	// Buscar IDs de granjas colaboradas para incluir lotes
	granjaIDs, _ := h.colaboradorRepo.FindGranjaIDsAcessiveis(userID)

	lotes, total, err := h.loteRepo.FindAcessiveis(userID, granjaIDs, status, page, perPage)
	if err != nil {
		h.logger.Error("Erro ao listar lotes", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao listar lotes.")
		return
	}

	var response []dto.LoteResponse
	for _, l := range lotes {
		resp := h.buildLoteResponse(&l)
		response = append(response, resp)
	}

	meta := dto.NewPaginationMeta(page, perPage, total)
	dto.RespondSuccessWithPagination(c, response, meta)
}

// Create godoc
// @Summary      Criar lote
// @Description  Cria um novo lote de aves
// @Tags         lotes
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        body body dto.CreateLoteRequest true "Dados do lote"
// @Success      201 {object} dto.SuccessResponse{data=dto.LoteResponse}
// @Failure      400 {object} dto.ErrorResponse
// @Failure      422 {object} dto.ErrorResponse
// @Router       /lotes [post]
func (h *LoteHandler) Create(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	var req dto.CreateLoteRequest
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

	// Criar lote exige escrita no galpao (dono ou editor da granja).
	galpao, _, err := h.az.Galpao(c.Request.Context(), userID, req.GalpaoID, authz.Write)
	if err != nil {
		authz.Respond(c, err, h.logger)
		return
	}

	dataAlojamento, err := time.Parse("2006-01-02", req.DataAlojamento)
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Data de alojamento inválida. Use formato YYYY-MM-DD.")
		return
	}

	dataPrevistaAbate, err := time.Parse("2006-01-02", req.DataPrevistaAbate)
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Data prevista de abate inválida. Use formato YYYY-MM-DD.")
		return
	}

	db := h.loteRepo.DB().WithContext(c.Request.Context())
	if err := service.ValidarTecnico(db, req.TecnicoID); err != nil {
		if errors.Is(err, service.ErrTecnicoInvalido) {
			dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, "O técnico informado não existe.",
				dto.ErrorDetail{Field: "tecnico_id", Message: "técnico inválido"})
			return
		}
		h.logger.Error("Erro ao validar tecnico", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao criar lote.")
		return
	}

	// I1: vazio sanitario (bloqueia com ciclo iniciado, salvo justificativa).
	if err := operacional.VerificarVazio(h.loteRepo.DB().WithContext(c.Request.Context()), req.GalpaoID, dataAlojamento, req.VazioJustificativa, userID); err != nil {
		if st, code, msg, det, ok := operacional.ErroParaResposta(err); ok {
			dto.RespondErrorDetails(c, st, code, msg, det)
			return
		}
		h.logger.Error("Erro ao verificar vazio sanitario", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao criar lote.")
		return
	}

	lote := model.Lote{
		UsuarioID:         galpao.UsuarioID, // dono da granja, mesmo quando um editor cria
		GalpaoID:          req.GalpaoID,
		DataAlojamento:    dataAlojamento,
		DataPrevistaAbate: dataPrevistaAbate,
		Quantidade:        req.Quantidade,
		Tipo:              req.Tipo,
		Linhagem:          req.Linhagem,
	}

	if req.PesoInicialG != nil {
		lote.PesoInicialG = *req.PesoInicialG
	}
	// D102: identificacao na integradora; cama padrao = anterior do galpao + 1.
	lote.CodigoIntegradora = textoOuNil(req.CodigoIntegradora)
	lote.TecnicoID = req.TecnicoID
	if req.CamaCiclo != nil {
		lote.CamaCiclo = req.CamaCiclo
	} else {
		cama, err := service.CamaPadrao(db, req.GalpaoID, uuid.Nil, dataAlojamento)
		if err != nil {
			h.logger.Error("Erro ao calcular a cama", slog.Any("error", err))
			dto.RespondInternalError(c, "Erro ao criar lote.")
			return
		}
		lote.CamaCiclo = &cama
	}

	// Lote, evento de alojamento da trilha (D17) e sobra pendente do lote
	// anterior do galpao (D22) numa unica transacao.
	err = h.loteRepo.DB().WithContext(c.Request.Context()).Transaction(func(tx *gorm.DB) error {
		if err := tx.Create(&lote).Error; err != nil {
			return err
		}
		if h.blockchain != nil {
			if err := h.blockchain.RegistrarEventoTx(tx, lote.ID, "alojamento", map[string]interface{}{
				"quantidade":      lote.Quantidade,
				"tipo":            lote.Tipo,
				"linhagem":        lote.Linhagem,
				"data_alojamento": lote.DataAlojamento.Format("2006-01-02"),
				"peso_inicial_g":  lote.PesoInicialG,
			}); err != nil {
				return err
			}
		}
		if _, err := service.TransferirSobraPendenteTx(tx, &lote); err != nil {
			return err
		}
		if service.HookLoteCriado != nil { // lembretes das pesagens programadas (D117)
			return service.HookLoteCriado(tx, lote.ID)
		}
		return nil
	})
	if err != nil {
		h.logger.Error("Erro ao criar lote", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao criar lote.")
		return
	}

	// Recarregar com galpao
	lote.Galpao = *galpao

	resp := h.buildLoteResponse(&lote)
	dto.RespondSuccess(c, http.StatusCreated, resp)
}

// Get godoc
// @Summary      Detalhes do lote
// @Description  Retorna os detalhes de um lote com indicadores basicos
// @Tags         lotes
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Success      200 {object} dto.SuccessResponse{data=dto.LoteResponse}
// @Failure      404 {object} dto.ErrorResponse
// @Router       /lotes/{id} [get]
func (h *LoteHandler) Get(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return // erro ja respondido
	}

	resp := h.buildLoteResponse(lote)
	if d, ok := authz.DecisionFrom(c); ok {
		resp.Permissao = d.Papel()
	}
	dto.RespondSuccess(c, http.StatusOK, resp)
}

// Finalizar godoc
// @Summary      Finalizar lote
// @Description  Finaliza um lote ativo
// @Tags         lotes
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        body body dto.FinalizarLoteRequest true "Dados de finalizacao"
// @Success      200 {object} dto.SuccessResponse{data=dto.LoteResponse}
// @Failure      400 {object} dto.ErrorResponse
// @Router       /lotes/{id}/finalizar [patch]
func (h *LoteHandler) Finalizar(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return
	}

	if !lote.IsAtivo() {
		dto.RespondError(c, http.StatusConflict, service.CodeLoteFinalizado, "Lote já foi finalizado.")
		return
	}

	var req dto.FinalizarLoteRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Corpo da requisição inválido.")
		return
	}

	if err := h.validate.Struct(req); err != nil {
		var validationErrors validator.ValidationErrors
		if errors.As(err, &validationErrors) {
			details := make([]dto.ErrorDetail, 0, len(validationErrors))
			for _, fe := range validationErrors {
				details = append(details, dto.ErrorDetail{Field: fe.Field(), Message: translateValidationError(fe)})
			}
			dto.RespondValidationError(c, details)
			return
		}
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Erro de validação.")
		return
	}

	// D22/D26/GO-005: tudo numa transacao no service (sobra, snapshot,
	// carencia, alertas e transferencia da sobra).
	// O evento "finalizacao" da trilha (com CA, IEP e mortalidade, REQ-018) e
	// gravado pelo service dentro da mesma transacao.
	res, err := h.indicadores.FinalizarLote(c.Request.Context(), lote, req, userID)
	if err != nil {
		if !respondErroDominio(c, err) {
			h.logger.Error("Erro ao finalizar lote", slog.Any("error", err))
			dto.RespondInternalError(c, "Erro ao finalizar lote.")
		}
		return
	}
	f := res.Fechamento

	res.Lote.Galpao = lote.Galpao
	dto.RespondSuccess(c, http.StatusOK, gin.H{
		"lote":                   h.buildLoteResponse(res.Lote),
		"fechamento":             f,
		"sobra_transferida_para": res.SobraTransferidaPara,
		"entrega_do_romaneio":    res.EntregaDoRomaneio,
	})
}

// buildLoteResponse constroi a resposta de um lote.
func (h *LoteHandler) buildLoteResponse(lote *model.Lote) dto.LoteResponse {
	resp := dto.LoteResponse{
		ID:                lote.ID,
		UsuarioID:         lote.UsuarioID,
		GalpaoID:          lote.GalpaoID,
		GalpaoNome:        lote.Galpao.Nome,
		DataAlojamento:    lote.DataAlojamento,
		DataPrevistaAbate: lote.DataPrevistaAbate,
		Quantidade:        lote.Quantidade,
		Tipo:              lote.Tipo,
		Linhagem:          lote.Linhagem,
		PesoInicialG:      lote.PesoInicialG,
		Status:            lote.Status,
		DiasDeVida:        lote.DiasDeVidaEm(time.Now(), h.indicadores.Fuso(lote)), // D27
		DataFinalizacao:   lote.DataFinalizacao,
		AvesEntregues:     lote.AvesEntregues,
		PesoEntregueG:     lote.PesoEntregueG,
		CreatedAt:         lote.CreatedAt,
		UpdatedAt:         lote.UpdatedAt,
		CodigoIntegradora: lote.CodigoIntegradora,
		TecnicoID:         lote.TecnicoID,
		CamaCiclo:         lote.CamaCiclo,
	}
	db := h.loteRepo.DB()
	if dias, err := service.IntervaloDias(db, lote.GalpaoID, lote.ID, lote.DataAlojamento); err == nil {
		resp.IntervaloDias = dias
	}
	if lote.TecnicoID != nil {
		var nome string
		if err := db.Raw(`SELECT nome FROM usuarios WHERE id = ?`, *lote.TecnicoID).Row().Scan(&nome); err == nil {
			resp.TecnicoNome = &nome
		}
	}

	// Calcular mortalidade e aves vivas
	mortalidadeTotal, err := h.loteRepo.GetMortalidadeTotal(lote.ID)
	if err == nil {
		resp.MortalidadeTotal = mortalidadeTotal
		resp.AvesVivas = lote.Quantidade - mortalidadeTotal
	} else {
		resp.AvesVivas = lote.Quantidade
	}

	// Ultimo peso medio
	ultimoPeso, err := h.loteRepo.GetUltimoPesoMedio(lote.ID)
	if err == nil {
		resp.UltimoPesoMedio = ultimoPeso
	}

	return resp
}
