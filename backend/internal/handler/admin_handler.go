package handler

import (
	"errors"
	"log/slog"
	"net/http"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/go-playground/validator/v10"
	"github.com/google/uuid"
)

// AdminHandler expoe /api/v1/admin/* (so tipo admin; D10).
type AdminHandler struct {
	svc      *service.AdminService
	validate *validator.Validate
	logger   *slog.Logger
}

// NewAdminHandler cria o handler.
func NewAdminHandler(svc *service.AdminService, logger *slog.Logger) *AdminHandler {
	return &AdminHandler{svc: svc, validate: validator.New(), logger: logger}
}

// bindAndValidate le o JSON e valida; responde o erro padrao se falhar.
func bindAndValidate(c *gin.Context, v *validator.Validate, req interface{}) bool {
	if err := c.ShouldBindJSON(req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return false
	}
	if err := v.Struct(req); err != nil {
		var ves validator.ValidationErrors
		if errors.As(err, &ves) {
			details := make([]dto.ErrorDetail, 0, len(ves))
			for _, fe := range ves {
				details = append(details, dto.ErrorDetail{Field: fe.Field(), Message: translateValidationError(fe)})
			}
			dto.RespondValidationError(c, details)
			return false
		}
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Erro de validação.")
		return false
	}
	return true
}

func pathUUID(c *gin.Context, name string) (uuid.UUID, bool) {
	id, err := uuid.Parse(c.Param(name))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Identificador inválido na rota.")
		return uuid.Nil, false
	}
	return id, true
}

func (h *AdminHandler) fail(c *gin.Context, err error) {
	switch {
	case errors.Is(err, service.ErrUserNotFound), errors.Is(err, service.ErrNotTecnico):
		dto.RespondNotFound(c, "Técnico não encontrado.")
	case errors.Is(err, service.ErrNotProdutor):
		dto.RespondError(c, http.StatusUnprocessableEntity, "INVALID_PRODUTOR", "O usuário informado não é um produtor ativo.")
	case errors.Is(err, service.ErrEmailAlreadyExists):
		dto.RespondError(c, http.StatusConflict, "EMAIL_EXISTS", "Este email já está cadastrado.")
	case errors.Is(err, repository.ErrVinculoNotFound):
		dto.RespondNotFound(c, "Vínculo não encontrado.")
	default:
		h.logger.Error("erro na administracao", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro interno.")
	}
}

func adminList(users []model.Usuario) []dto.UsuarioAdminResponse {
	out := make([]dto.UsuarioAdminResponse, 0, len(users))
	for i := range users {
		out = append(out, service.ToAdminResponse(&users[i]))
	}
	return out
}

// ListTecnicos GET /admin/tecnicos
func (h *AdminHandler) ListTecnicos(c *gin.Context) { h.listByTipo(c, model.TipoTecnico) }

// ListProdutores GET /admin/produtores (para escolher o vinculo).
func (h *AdminHandler) ListProdutores(c *gin.Context) { h.listByTipo(c, model.TipoProdutor) }

func (h *AdminHandler) listByTipo(c *gin.Context, tipo string) {
	page, size := dto.ParsePagination(c)
	users, total, err := h.svc.ListByTipo(c.Request.Context(), tipo, page, size)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccessWithPagination(c, adminList(users), dto.NewPaginationMeta(page, size, total))
}

// CreateTecnico POST /admin/tecnicos
func (h *AdminHandler) CreateTecnico(c *gin.Context) {
	var req dto.CreateTecnicoRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	u, err := h.svc.CreateTecnico(c.Request.Context(), req)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, service.ToAdminResponse(u))
}

// GetTecnico GET /admin/tecnicos/:id
func (h *AdminHandler) GetTecnico(c *gin.Context) {
	id, ok := pathUUID(c, "id")
	if !ok {
		return
	}
	u, err := h.svc.GetTecnico(c.Request.Context(), id)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, service.ToAdminResponse(u))
}

// UpdateTecnico PATCH /admin/tecnicos/:id
func (h *AdminHandler) UpdateTecnico(c *gin.Context) {
	id, ok := pathUUID(c, "id")
	if !ok {
		return
	}
	var req dto.UpdateTecnicoRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	u, err := h.svc.UpdateTecnico(c.Request.Context(), id, req)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, service.ToAdminResponse(u))
}

// DeleteTecnico DELETE /admin/tecnicos/:id (desativa; o historico fica).
func (h *AdminHandler) DeleteTecnico(c *gin.Context) {
	id, ok := pathUUID(c, "id")
	if !ok {
		return
	}
	if err := h.svc.DeactivateTecnico(c.Request.Context(), id); err != nil {
		h.fail(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}

// ListProdutoresDoTecnico GET /admin/tecnicos/:id/produtores
func (h *AdminHandler) ListProdutoresDoTecnico(c *gin.Context) {
	id, ok := pathUUID(c, "id")
	if !ok {
		return
	}
	users, err := h.svc.ListProdutoresDoTecnico(c.Request.Context(), id)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, adminList(users))
}

// VincularProdutor POST /admin/tecnicos/:id/produtores
func (h *AdminHandler) VincularProdutor(c *gin.Context) {
	id, ok := pathUUID(c, "id")
	if !ok {
		return
	}
	var req dto.VincularProdutorRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	if err := h.svc.Vincular(c.Request.Context(), id, req.ProdutorID); err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, gin.H{"tecnico_id": id, "produtor_id": req.ProdutorID})
}

// DesvincularProdutor DELETE /admin/tecnicos/:id/produtores/:pid
func (h *AdminHandler) DesvincularProdutor(c *gin.Context) {
	id, ok := pathUUID(c, "id")
	if !ok {
		return
	}
	pid, ok := pathUUID(c, "pid")
	if !ok {
		return
	}
	if err := h.svc.Desvincular(c.Request.Context(), id, pid); err != nil {
		h.fail(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}
