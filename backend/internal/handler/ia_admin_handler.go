package handler

import (
	"errors"
	"log/slog"
	"net/http"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// IAAdminHandler expoe a administracao do Registro de Provedores de IA em
// /api/v1/admin/ai/* (so admin; RequireTipo na rota).
type IAAdminHandler struct {
	admin  *ai.Admin
	logger *slog.Logger
}

// NewIAAdminHandler cria o handler.
func NewIAAdminHandler(admin *ai.Admin, logger *slog.Logger) *IAAdminHandler {
	return &IAAdminHandler{admin: admin, logger: logger}
}

func (h *IAAdminHandler) fail(c *gin.Context, err error) {
	var ve *ai.ValidationError
	var ce *ai.ConflictError
	switch {
	case errors.As(err, &ve):
		details := make([]dto.ErrorDetail, 0, len(ve.Fields))
		for k, v := range ve.Fields {
			details = append(details, dto.ErrorDetail{Field: k, Message: v})
		}
		dto.RespondValidationError(c, details)
	case errors.As(err, &ce):
		dto.RespondErrorDetails(c, http.StatusConflict, dto.CodeConflict, ce.Msg, ce.Details)
	case errors.Is(err, ai.ErrProviderNotFound):
		dto.RespondNotFound(c, "Provedor de IA não encontrado.")
	default:
		h.logger.Error("erro na administracao de IA", slog.String("error", ai.Sanitize(err.Error())))
		dto.RespondInternalError(c, "Erro na administracao de provedores de IA.")
	}
}

func iaActor(c *gin.Context) uuid.UUID {
	id, _ := middleware.GetUserIDFromContext(c)
	return id
}

func iaParamID(c *gin.Context) (uuid.UUID, bool) {
	id, err := uuid.Parse(c.Param("id"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID inválido.")
		return uuid.Nil, false
	}
	return id, true
}

// Adaptadores lista os tipos de adaptador e os presets.
func (h *IAAdminHandler) Adaptadores(c *gin.Context) {
	dto.RespondSuccess(c, http.StatusOK, h.admin.Adaptadores())
}

// List lista os provedores (sem chave; com last4, breaker e custo do mes).
func (h *IAAdminHandler) List(c *gin.Context) {
	ps, err := h.admin.List(c.Request.Context())
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, ps)
}

// Get devolve um provedor.
func (h *IAAdminHandler) Get(c *gin.Context) {
	id, ok := iaParamID(c)
	if !ok {
		return
	}
	p, err := h.admin.Get(c.Request.Context(), id)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, p)
}

// Create cadastra um provedor.
func (h *IAAdminHandler) Create(c *gin.Context) {
	var in ai.ProviderInput
	if err := c.ShouldBindJSON(&in); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	p, err := h.admin.Create(c.Request.Context(), iaActor(c), in)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, p)
}

// Update edita o provedor (api_key ausente mantem a chave; "" remove).
func (h *IAAdminHandler) Update(c *gin.Context) {
	id, ok := iaParamID(c)
	if !ok {
		return
	}
	var in ai.ProviderInput
	if err := c.ShouldBindJSON(&in); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	p, err := h.admin.Update(c.Request.Context(), iaActor(c), id, in)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, p)
}

// SetAtivo ativa ou desativa ({"ativo": bool}).
func (h *IAAdminHandler) SetAtivo(c *gin.Context) {
	id, ok := iaParamID(c)
	if !ok {
		return
	}
	var in struct {
		Ativo *bool `json:"ativo"`
	}
	if err := c.ShouldBindJSON(&in); err != nil || in.Ativo == nil {
		dto.RespondValidationError(c, []dto.ErrorDetail{{Field: "ativo", Message: "Informe ativo (true ou false)."}})
		return
	}
	p, err := h.admin.SetAtivo(c.Request.Context(), iaActor(c), id, *in.Ativo)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, p)
}

// Delete remove (soft delete); ?forcar=true quando e o unico de alguma lista.
func (h *IAAdminHandler) Delete(c *gin.Context) {
	id, ok := iaParamID(c)
	if !ok {
		return
	}
	if err := h.admin.Delete(c.Request.Context(), iaActor(c), id, c.Query("forcar") == "true"); err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, map[string]string{"message": "Provedor removido."})
}

// Test testa a conexao do provedor salvo.
func (h *IAAdminHandler) Test(c *gin.Context) {
	id, ok := iaParamID(c)
	if !ok {
		return
	}
	res, err := h.admin.Test(c.Request.Context(), iaActor(c), id)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, res)
}

// TestDraft testa os dados do formulario antes de salvar. Com
// ?provider_id= e sem api_key, usa a chave ja salva.
func (h *IAAdminHandler) TestDraft(c *gin.Context) {
	var in ai.ProviderInput
	if err := c.ShouldBindJSON(&in); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	var existing *uuid.UUID
	if s := c.Query("provider_id"); s != "" {
		id, err := uuid.Parse(s)
		if err != nil {
			dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "provider_id inválido.")
			return
		}
		existing = &id
	}
	res, err := h.admin.TestDraft(c.Request.Context(), in, existing)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, res)
}

// GetOrdem devolve a ordem por capacidade (?escopo=global|granja&id=).
func (h *IAAdminHandler) GetOrdem(c *gin.Context) {
	tipo, id, err := ai.ParseEscopo(c.Query("escopo"), c.Query("id"))
	if err != nil {
		h.fail(c, err)
		return
	}
	o, err := h.admin.GetOrdem(c.Request.Context(), tipo, id)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, o)
}

// SetOrdem substitui a lista de uma capacidade:
// {"escopo_tipo","escopo_id","capacidade","provider_ids":[...]}.
func (h *IAAdminHandler) SetOrdem(c *gin.Context) {
	var in struct {
		EscopoTipo  string      `json:"escopo_tipo"`
		EscopoID    string      `json:"escopo_id"`
		Capacidade  string      `json:"capacidade"`
		ProviderIDs []uuid.UUID `json:"provider_ids"`
	}
	if err := c.ShouldBindJSON(&in); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	tipo, id, err := ai.ParseEscopo(in.EscopoTipo, in.EscopoID)
	if err != nil {
		h.fail(c, err)
		return
	}
	cap, ok := ai.ParseCapability(in.Capacidade)
	if !ok {
		dto.RespondValidationError(c, []dto.ErrorDetail{{Field: "capacidade", Message: "Use text, vision, audio ou embeddings."}})
		return
	}
	o, err := h.admin.SetOrdem(c.Request.Context(), iaActor(c), tipo, id, cap, in.ProviderIDs)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, o)
}

// ResetBreaker fecha o circuit breaker do provedor.
func (h *IAAdminHandler) ResetBreaker(c *gin.Context) {
	id, ok := iaParamID(c)
	if !ok {
		return
	}
	if err := h.admin.ResetBreaker(c.Request.Context(), iaActor(c), id); err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, map[string]string{"message": "Circuito fechado."})
}

// Uso devolve o painel de uso e custo (?mes=AAAA-MM&provider_id=).
func (h *IAAdminHandler) Uso(c *gin.Context) {
	var pid *uuid.UUID
	if s := c.Query("provider_id"); s != "" {
		id, err := uuid.Parse(s)
		if err != nil {
			dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "provider_id inválido.")
			return
		}
		pid = &id
	}
	u, err := h.admin.Uso(c.Request.Context(), c.Query("mes"), pid)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, u)
}

// Auditoria lista a trilha de alteracoes (paginada).
func (h *IAAdminHandler) Auditoria(c *gin.Context) {
	page, size := dto.ParsePagination(c)
	items, total, err := h.admin.Auditoria(c.Request.Context(), page, size)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccessWithPagination(c, items, dto.NewPaginationMeta(page, size, total))
}

// GetConfig devolve a configuracao global (limite diario por usuario).
func (h *IAAdminHandler) GetConfig(c *gin.Context) {
	dto.RespondSuccess(c, http.StatusOK, h.admin.GetConfig(c.Request.Context()))
}

// SetConfig altera a configuracao global.
func (h *IAAdminHandler) SetConfig(c *gin.Context) {
	var in ai.ConfigView
	if err := c.ShouldBindJSON(&in); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	out, err := h.admin.SetConfig(c.Request.Context(), iaActor(c), in)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, out)
}
