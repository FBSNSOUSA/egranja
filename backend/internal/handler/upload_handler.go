package handler

import (
	"errors"
	"log/slog"
	"net/http"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// UploadHandler gerencia o envio e a leitura de midias (INT-001, SEC-016).
// Toda midia pertence a um lote: enviar exige Chat (contexto chat) ou Write
// (mortalidade, checklist, ia_campo) no lote; ler exige Read.
type UploadHandler struct {
	midias *service.MidiaService
	az     *authz.Authorizer
	logger *slog.Logger
}

// NewUploadHandler cria o handler.
func NewUploadHandler(midias *service.MidiaService, az *authz.Authorizer, logger *slog.Logger) *UploadHandler {
	return &UploadHandler{midias: midias, az: az, logger: logger}
}

// MidiaResponse e a representacao publica de uma midia.
type MidiaResponse struct {
	ID          uuid.UUID  `json:"id"`
	LoteID      uuid.UUID  `json:"lote_id"`
	Contexto    string     `json:"contexto"`
	ContentType string     `json:"content_type"`
	Tamanho     int64      `json:"tamanho"`
	Status      string     `json:"status"`
	URL         string     `json:"url,omitempty"`
	URLExpiraEm *time.Time `json:"url_expira_em,omitempty"`
	CreatedAt   time.Time  `json:"created_at"`
}

func acaoDoContexto(contexto string) authz.Action {
	if contexto == service.ContextoChat {
		return authz.Chat
	}
	return authz.Write
}

func (h *UploadHandler) autorizarLote(c *gin.Context, userID uuid.UUID, loteRaw, contexto string) (uuid.UUID, bool) {
	if !service.ContextoValido(contexto) {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Contexto invalido (use chat, mortalidade, checklist ou ia_campo).")
		return uuid.Nil, false
	}
	loteID, err := uuid.Parse(loteRaw)
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Informe o lote_id da midia.")
		return uuid.Nil, false
	}
	if _, _, err := h.az.Lote(c.Request.Context(), userID, loteID, acaoDoContexto(contexto)); err != nil {
		authz.Respond(c, err, h.logger)
		return uuid.Nil, false
	}
	return loteID, true
}

func (h *UploadHandler) responder(c *gin.Context, status int, m *model.Midia) {
	r := MidiaResponse{ID: m.ID, LoteID: m.LoteID, Contexto: m.Contexto, ContentType: m.ContentType,
		Tamanho: m.Tamanho, Status: m.Status, CreatedAt: m.CreatedAt}
	if m.Status == "ativo" {
		if u, exp, err := h.midias.URL(c.Request.Context(), m); err == nil {
			r.URL, r.URLExpiraEm = u, &exp
		}
	}
	dto.RespondSuccess(c, status, r)
}

func (h *UploadHandler) erroMidia(c *gin.Context, err error) {
	switch {
	case errors.Is(err, service.ErrStorageOff):
		dto.RespondError(c, http.StatusNotImplemented, "STORAGE_INDISPONIVEL", "Envio de midia indisponivel: storage nao configurado.")
	case errors.Is(err, service.ErrMidiaTipo), errors.Is(err, service.ErrMidiaVazia):
		dto.RespondError(c, http.StatusUnsupportedMediaType, "INVALID_FILE", err.Error())
	case errors.Is(err, service.ErrMidiaTamanho):
		dto.RespondError(c, http.StatusRequestEntityTooLarge, "FILE_TOO_LARGE", "Arquivo maior que o permitido (8 MB).")
	case errors.Is(err, service.ErrMidiaNaoExiste):
		dto.RespondNotFound(c, "Midia nao encontrada.")
	case errors.Is(err, service.ErrMidiaNaoEnviada):
		dto.RespondError(c, http.StatusConflict, "UPLOAD_PENDENTE", "O arquivo ainda nao foi enviado ao storage.")
	case errors.Is(err, service.ErrMidiaPendente):
		dto.RespondError(c, http.StatusConflict, "UPLOAD_PENDENTE", "Midia ainda nao confirmada.")
	default:
		h.logger.Error("erro de midia", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao processar a midia.")
	}
}

// Upload godoc
// @Summary      Envia midia (multipart)
// @Description  Campos: file, lote_id, contexto (chat|mortalidade|checklist|ia_campo). Tipo detectado pelo conteudo.
// @Tags         midias
// @Accept       multipart/form-data
// @Produce      json
// @Security     BearerAuth
// @Success      201 {object} dto.SuccessResponse{data=MidiaResponse}
// @Router       /upload [post]
func (h *UploadHandler) Upload(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
		return
	}
	contexto := c.DefaultPostForm("contexto", service.ContextoChat)
	loteID, ok := h.autorizarLote(c, userID, c.PostForm("lote_id"), contexto)
	if !ok {
		return
	}
	file, header, err := c.Request.FormFile("file")
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Arquivo nao encontrado no request. Use o campo 'file'.")
		return
	}
	defer file.Close()
	m, err := h.midias.Enviar(c.Request.Context(), userID, loteID, contexto, header.Header.Get("Content-Type"), file, header.Size)
	if err != nil {
		h.erroMidia(c, err)
		return
	}
	h.responder(c, http.StatusCreated, m)
}

type presignRequest struct {
	LoteID      string `json:"lote_id"`
	Contexto    string `json:"contexto"`
	ContentType string `json:"content_type"`
	Tamanho     int64  `json:"tamanho"`
}

// Presign godoc
// @Summary      Prepara envio direto ao storage
// @Description  Devolve uma URL PUT pre-assinada (15 min). Depois do PUT, chame POST /midias/{id}/confirmar.
// @Tags         midias
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Router       /midias/presign [post]
func (h *UploadHandler) Presign(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
		return
	}
	var req presignRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisicao invalido.")
		return
	}
	if req.Contexto == "" {
		req.Contexto = service.ContextoChat
	}
	loteID, ok := h.autorizarLote(c, userID, req.LoteID, req.Contexto)
	if !ok {
		return
	}
	up, err := h.midias.PrepararUpload(c.Request.Context(), userID, loteID, req.Contexto, req.ContentType, req.Tamanho)
	if err != nil {
		h.erroMidia(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, gin.H{
		"id":         up.Midia.ID,
		"upload_url": up.UploadURL,
		"metodo":     http.MethodPut,
		"headers":    gin.H{"Content-Type": up.Midia.ContentType},
		"expira_em":  up.ExpiraEm,
	})
}

// Confirmar godoc
// @Summary      Confirma envio direto
// @Tags         midias
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID da midia"
// @Router       /midias/{id}/confirmar [post]
func (h *UploadHandler) Confirmar(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
		return
	}
	id, err := uuid.Parse(c.Param("id"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID da midia invalido.")
		return
	}
	// So quem preparou confirma; e ainda precisa poder escrever no lote.
	pre, err := h.az.Midia(c.Request.Context(), userID, id, authz.Read)
	if err != nil {
		authz.Respond(c, err, h.logger)
		return
	}
	if _, _, err := h.az.Lote(c.Request.Context(), userID, pre.LoteID, acaoDoContexto(pre.Contexto)); err != nil {
		authz.Respond(c, err, h.logger)
		return
	}
	m, err := h.midias.Confirmar(c.Request.Context(), userID, id)
	if err != nil {
		h.erroMidia(c, err)
		return
	}
	h.responder(c, http.StatusOK, m)
}

// Get godoc
// @Summary      Dados e URL pre-assinada (15 min) de uma midia
// @Tags         midias
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID da midia"
// @Router       /midias/{id} [get]
func (h *UploadHandler) Get(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
		return
	}
	id, err := uuid.Parse(c.Param("id"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID da midia invalido.")
		return
	}
	m, err := h.az.Midia(c.Request.Context(), userID, id, authz.Read)
	if err != nil {
		authz.Respond(c, err, h.logger)
		return
	}
	h.responder(c, http.StatusOK, m)
}
