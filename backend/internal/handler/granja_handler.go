package handler

import (
	"errors"
	"net/http"
	"strings"
	"time"

	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/gin-gonic/gin"
	"github.com/go-playground/validator/v10"
)

// GranjaHandler gerencia os endpoints de granjas.
type GranjaHandler struct {
	granjaRepo      *repository.GranjaRepository
	loteRepo        *repository.LoteRepository
	colaboradorRepo *repository.GranjaColaboradorRepository
	validate        *validator.Validate
	logger          *slog.Logger
}

// NewGranjaHandler cria uma nova instancia de GranjaHandler.
func NewGranjaHandler(
	granjaRepo *repository.GranjaRepository,
	loteRepo *repository.LoteRepository,
	colaboradorRepo *repository.GranjaColaboradorRepository,
	logger *slog.Logger,
) *GranjaHandler {
	return &GranjaHandler{
		granjaRepo:      granjaRepo,
		loteRepo:        loteRepo,
		colaboradorRepo: colaboradorRepo,
		validate:        validator.New(),
		logger:          logger,
	}
}

// granjaResp monta a resposta comum da granja.
func granjaResp(g *model.Granja, permissao string, lotesAtivos int64) dto.GranjaResponse {
	return dto.GranjaResponse{
		ID: g.ID, UsuarioID: g.UsuarioID, Nome: g.Nome, Endereco: g.Endereco, Cidade: g.Cidade, Estado: g.Estado,
		Latitude: g.Latitude, Longitude: g.Longitude, Timezone: g.Timezone, FotoMidiaID: g.FotoMidiaID,
		Telefone: g.Telefone, IntegradoraNome: g.IntegradoraNome, CodigoParceiro: g.CodigoParceiro,
		CodigoEstabelecimentoOesa: g.CodigoEstabelecimentoOesa,
		TotalGalpaos: len(g.Galpaos), TotalLotesAtivos: int(lotesAtivos), Permissao: permissao,
		CreatedAt: g.CreatedAt, UpdatedAt: g.UpdatedAt,
	}
}

// textoOuNil apara o texto; vazio vira nil.
func textoOuNil(p *string) *string {
	if p == nil {
		return nil
	}
	s := strings.TrimSpace(*p)
	if s == "" {
		return nil
	}
	return &s
}

// validarGranja le e valida o corpo de criacao/edicao. Em falha ja respondeu.
func (h *GranjaHandler) validarGranja(c *gin.Context) (*dto.CreateGranjaRequest, bool) {
	var req dto.CreateGranjaRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Corpo da requisição inválido.")
		return nil, false
	}
	if err := h.validate.Struct(req); err != nil {
		var validationErrors validator.ValidationErrors
		if errors.As(err, &validationErrors) {
			details := make([]dto.ErrorDetail, 0, len(validationErrors))
			for _, fe := range validationErrors {
				details = append(details, dto.ErrorDetail{Field: fe.Field(), Message: translateValidationError(fe)})
			}
			dto.RespondValidationError(c, details)
			return nil, false
		}
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Erro de validação.")
		return nil, false
	}
	if req.Timezone != nil && *req.Timezone != "" {
		if _, err := time.LoadLocation(*req.Timezone); err != nil {
			dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, "Fuso horário inválido (use um nome IANA, ex.: America/Cuiaba).",
				dto.ErrorDetail{Field: "timezone", Message: "fuso inválido"})
			return nil, false
		}
	}
	return &req, true
}

// List godoc
// @Summary      Listar granjas
// @Description  Lista todas as granjas do usuario autenticado (proprias + colaboradas)
// @Tags         granjas
// @Produce      json
// @Security     BearerAuth
// @Success      200 {object} dto.SuccessResponse{data=[]dto.GranjaResponse}
// @Failure      401 {object} dto.ErrorResponse
// @Router       /granjas [get]
func (h *GranjaHandler) List(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	granjas, err := h.granjaRepo.FindAcessiveis(userID)
	if err != nil {
		h.logger.Error("Erro ao listar granjas", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao listar granjas.")
		return
	}

	var response []dto.GranjaResponse
	for i := range granjas {
		g := &granjas[i]
		lotesAtivos, _ := h.granjaRepo.CountLotesAtivos(g.ID)
		response = append(response, granjaResp(&g.Granja, g.Permissao, lotesAtivos))
	}

	dto.RespondSuccess(c, http.StatusOK, response)
}

// Create godoc
// @Summary      Criar granja
// @Description  Cria uma nova granja para o usuario autenticado
// @Tags         granjas
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        body body dto.CreateGranjaRequest true "Dados da granja"
// @Success      201 {object} dto.SuccessResponse{data=dto.GranjaResponse}
// @Failure      400 {object} dto.ErrorResponse
// @Failure      422 {object} dto.ErrorResponse
// @Router       /granjas [post]
func (h *GranjaHandler) Create(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	req, ok := h.validarGranja(c)
	if !ok {
		return
	}

	granja := model.Granja{
		UsuarioID:                 userID,
		Nome:                      strings.TrimSpace(req.Nome),
		Latitude:                  req.Latitude,
		Longitude:                 req.Longitude,
		Telefone:                  textoOuNil(req.Telefone),
		IntegradoraNome:           textoOuNil(req.IntegradoraNome),
		CodigoParceiro:            textoOuNil(req.CodigoParceiro),
		CodigoEstabelecimentoOesa: textoOuNil(req.CodigoEstabelecimentoOesa),
	}
	if req.Endereco != nil {
		granja.Endereco = *req.Endereco
	}
	if req.Cidade != nil {
		granja.Cidade = *req.Cidade
	}
	if req.Estado != nil {
		granja.Estado = strings.ToUpper(*req.Estado)
	}
	// D27: fuso por granja (padrao America/Sao_Paulo).
	granja.Timezone = model.FusoPadrao
	if req.Timezone != nil && *req.Timezone != "" {
		granja.Timezone = *req.Timezone
	}

	if err := h.granjaRepo.Create(&granja); err != nil {
		h.logger.Error("Erro ao criar granja", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao criar granja.")
		return
	}

	dto.RespondSuccess(c, http.StatusCreated, granjaResp(&granja, "proprietario", 0))
}

// Update godoc
// @Summary      Editar granja
// @Description  Atualiza os dados da granja (formulario completo, como no POST)
// @Tags         granjas
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID da granja"
// @Param        body body dto.CreateGranjaRequest true "Dados da granja"
// @Success      200 {object} dto.SuccessResponse{data=dto.GranjaResponse}
// @Router       /granjas/{id} [patch]
func (h *GranjaHandler) Update(c *gin.Context) {
	granja, decisao, err := granjaAutorizada(c)
	if err != nil {
		return
	}
	req, ok := h.validarGranja(c)
	if !ok {
		return
	}
	texto := func(p *string) string {
		if p == nil {
			return ""
		}
		return strings.TrimSpace(*p)
	}
	campos := map[string]interface{}{
		"nome": strings.TrimSpace(req.Nome), "endereco": texto(req.Endereco), "cidade": texto(req.Cidade),
		"estado": strings.ToUpper(texto(req.Estado)), "latitude": req.Latitude, "longitude": req.Longitude,
		"telefone": textoOuNil(req.Telefone), "integradora_nome": textoOuNil(req.IntegradoraNome),
		"codigo_parceiro": textoOuNil(req.CodigoParceiro), "codigo_estabelecimento_oesa": textoOuNil(req.CodigoEstabelecimentoOesa),
	}
	if req.Timezone != nil && *req.Timezone != "" {
		campos["timezone"] = *req.Timezone
	}
	if err := h.granjaRepo.UpdateCampos(granja.ID, campos); err != nil {
		h.logger.Error("Erro ao editar granja", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao editar granja.")
		return
	}
	atual, err := h.granjaRepo.FindByID(granja.ID)
	if err != nil {
		h.logger.Error("Erro ao recarregar granja", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao editar granja.")
		return
	}
	lotesAtivos, _ := h.granjaRepo.CountLotesAtivos(granja.ID)
	dto.RespondSuccess(c, http.StatusOK, granjaResp(atual, decisao.Papel(), lotesAtivos))
}

// Get godoc
// @Summary      Detalhes da granja
// @Description  Retorna os detalhes de uma granja com seus galpoes
// @Tags         granjas
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID da granja"
// @Success      200 {object} dto.SuccessResponse{data=dto.GranjaResponse}
// @Failure      404 {object} dto.ErrorResponse
// @Router       /granjas/{id} [get]
func (h *GranjaHandler) Get(c *gin.Context) {
	granja, decisao, err := granjaAutorizada(c)
	if err != nil {
		return
	}
	lotesAtivos, _ := h.granjaRepo.CountLotesAtivos(granja.ID)
	dto.RespondSuccess(c, http.StatusOK, granjaResp(granja, decisao.Papel(), lotesAtivos))
}
