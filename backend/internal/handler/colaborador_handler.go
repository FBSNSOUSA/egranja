package handler

import (
	"errors"
	"net/http"

	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/gin-gonic/gin"
	"github.com/go-playground/validator/v10"
	"github.com/google/uuid"
)

// ColaboradorHandler gerencia os endpoints de colaboradores de granjas.
type ColaboradorHandler struct {
	colaboradorRepo *repository.GranjaColaboradorRepository
	granjaRepo      *repository.GranjaRepository
	usuarioRepo     *repository.UsuarioRepository
	validate        *validator.Validate
	logger          *slog.Logger
}

// NewColaboradorHandler cria uma nova instancia de ColaboradorHandler.
func NewColaboradorHandler(
	colaboradorRepo *repository.GranjaColaboradorRepository,
	granjaRepo *repository.GranjaRepository,
	usuarioRepo *repository.UsuarioRepository,
	logger *slog.Logger,
) *ColaboradorHandler {
	return &ColaboradorHandler{
		colaboradorRepo: colaboradorRepo,
		granjaRepo:      granjaRepo,
		usuarioRepo:     usuarioRepo,
		validate:        validator.New(),
		logger:          logger,
	}
}

// List godoc
// @Summary      Listar colaboradores
// @Description  Lista todos os colaboradores de uma granja
// @Tags         colaboradores
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID da granja"
// @Success      200 {object} dto.SuccessResponse{data=[]dto.ColaboradorResponse}
// @Router       /granjas/{id}/colaboradores [get]
func (h *ColaboradorHandler) List(c *gin.Context) {
	_, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	granjaID, err := uuid.Parse(c.Param("id"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "ID inválido.")
		return
	}

	// Verificar se a granja existe e o usuario e proprietario
	granja, err := h.granjaRepo.FindByID(granjaID)
	if err != nil {
		if errors.Is(err, repository.ErrGranjaNotFound) {
			dto.RespondNotFound(c, "Granja não encontrada.")
			return
		}
		h.logger.Error("Erro ao buscar granja", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao buscar granja.")
		return
	}

	if !granjaGerenciavel(c, granja) {
		dto.RespondForbidden(c, "Apenas o proprietário pode gerenciar colaboradores.")
		return
	}

	colabs, err := h.colaboradorRepo.FindByGranja(granjaID)
	if err != nil {
		h.logger.Error("Erro ao listar colaboradores", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao listar colaboradores.")
		return
	}

	var response []dto.ColaboradorResponse
	for _, c := range colabs {
		response = append(response, dto.ColaboradorResponse{
			ID:          c.ID,
			GranjaID:    c.GranjaID,
			UsuarioID:   c.UsuarioID,
			UsuarioNome: c.Usuario.Nome,
			Permissao:   c.Permissao,
			CreatedAt:   c.CreatedAt,
		})
	}

	dto.RespondSuccess(c, http.StatusOK, response)
}

// Add godoc
// @Summary      Adicionar colaborador
// @Description  Adiciona um colaborador a uma granja (somente proprietario)
// @Tags         colaboradores
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID da granja"
// @Param        body body dto.AddColaboradorRequest true "Dados do colaborador"
// @Success      201 {object} dto.SuccessResponse{data=dto.ColaboradorResponse}
// @Router       /granjas/{id}/colaboradores [post]
func (h *ColaboradorHandler) Add(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	granjaID, err := uuid.Parse(c.Param("id"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "ID inválido.")
		return
	}

	// Verificar se a granja existe e o usuario e proprietario
	granja, err := h.granjaRepo.FindByID(granjaID)
	if err != nil {
		if errors.Is(err, repository.ErrGranjaNotFound) {
			dto.RespondNotFound(c, "Granja não encontrada.")
			return
		}
		h.logger.Error("Erro ao buscar granja", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao buscar granja.")
		return
	}

	if !granjaGerenciavel(c, granja) {
		dto.RespondForbidden(c, "Apenas o proprietário pode adicionar colaboradores.")
		return
	}

	var req dto.AddColaboradorRequest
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

	// Nao pode adicionar a si mesmo
	if req.UsuarioID == userID {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Você já é proprietário desta granja.")
		return
	}

	// Verificar se o usuario convidado existe
	convidado, err := h.usuarioRepo.FindByID(req.UsuarioID)
	if err != nil {
		dto.RespondNotFound(c, "Usuário convidado não encontrado.")
		return
	}

	colab := model.GranjaColaborador{
		GranjaID:     granjaID,
		UsuarioID:    req.UsuarioID,
		Permissao:    req.Permissao,
		ConvidadoPor: userID,
	}

	if err := h.colaboradorRepo.Create(&colab); err != nil {
		if errors.Is(err, repository.ErrColaboradorDuplicado) {
			dto.RespondError(c, http.StatusConflict, "CONFLICT", "Este usuário já é colaborador desta granja.")
			return
		}
		h.logger.Error("Erro ao adicionar colaborador", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao adicionar colaborador.")
		return
	}

	resp := dto.ColaboradorResponse{
		ID:          colab.ID,
		GranjaID:    colab.GranjaID,
		UsuarioID:   colab.UsuarioID,
		UsuarioNome: convidado.Nome,
		Permissao:   colab.Permissao,
		CreatedAt:   colab.CreatedAt,
	}

	dto.RespondSuccess(c, http.StatusCreated, resp)
}

// Remove godoc
// @Summary      Remover colaborador
// @Description  Remove um colaborador de uma granja (somente proprietario)
// @Tags         colaboradores
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID da granja"
// @Param        uid path string true "ID do usuario colaborador"
// @Success      200 {object} dto.SuccessResponse
// @Router       /granjas/{id}/colaboradores/{uid} [delete]
func (h *ColaboradorHandler) Remove(c *gin.Context) {
	_, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}

	granjaID, err := uuid.Parse(c.Param("id"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "ID da granja inválido.")
		return
	}

	colaboradorUID, err := uuid.Parse(c.Param("uid"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "ID do colaborador inválido.")
		return
	}

	// Verificar se a granja existe e o usuario e proprietario
	granja, err := h.granjaRepo.FindByID(granjaID)
	if err != nil {
		if errors.Is(err, repository.ErrGranjaNotFound) {
			dto.RespondNotFound(c, "Granja não encontrada.")
			return
		}
		h.logger.Error("Erro ao buscar granja", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao buscar granja.")
		return
	}

	if !granjaGerenciavel(c, granja) {
		dto.RespondForbidden(c, "Apenas o proprietário pode remover colaboradores.")
		return
	}

	if err := h.colaboradorRepo.Delete(granjaID, colaboradorUID); err != nil {
		if errors.Is(err, repository.ErrColaboradorNotFound) {
			dto.RespondNotFound(c, "Colaborador não encontrado nesta granja.")
			return
		}
		h.logger.Error("Erro ao remover colaborador", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao remover colaborador.")
		return
	}

	dto.RespondSuccess(c, http.StatusOK, gin.H{"message": "Colaborador removido com sucesso."})
}
