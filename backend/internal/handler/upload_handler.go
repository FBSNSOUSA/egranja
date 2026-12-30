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
// A midia pertence a um lote (enviar exige Chat no chat ou Write em
// mortalidade, checklist, ia_campo), a uma granja (granja, biosseguranca:
// Write na granja) ou ao proprio usuario (perfil). Ler exige Read no dono.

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
	LoteID      *uuid.UUID `json:"lote_id,omitempty"`
	GranjaID    *uuid.UUID `json:"granja_id,omitempty"`
	Contexto    string     `json:"contexto"`
	ContentType string     `json:"content_type"`
	Tamanho     int64      `json:"tamanho"`
	Status      string     `json:"status"`
	URL         string     `json:"url,omitempty"`
	URLExpiraEm *time.Time `json:"url_expira_em,omitempty"`
	CreatedAt   time.Time  `json:"created_at"`
}

func acaoDoContexto(contexto string) authz.Action {
	switch contexto {
	case service.ContextoChat:
		return authz.Chat
	case service.ContextoDocumento:
		// Foto de anotacao (D101): quem registra no lote (inclui o operador).
		return authz.Registro
	case service.ContextoVisita:
		// Fotos da visita (D127): o tecnico vinculado, mesmo com acesso "leitura".
		return authz.Visita
	case service.ContextoFechamento:
		// Comprovante do papel assinado (D133): tecnico, dono e editor.
		return authz.Chat
	}
	return authz.Write
}

// autorizarAlvo resolve e autoriza o dono da midia pelo contexto: lote
// (lote_id), granja (granja_id: foto da granja e biosseguridade, Write na
// granja) ou o proprio usuario (perfil).
func (h *UploadHandler) autorizarAlvo(c *gin.Context, userID uuid.UUID, loteRaw, granjaRaw, contexto string) (service.AlvoMidia, bool) {
	if !service.ContextoValido(contexto) {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest,
			"Contexto inválido (use chat, mortalidade, checklist, ia_campo, visita, fechamento, granja, biossegurança ou perfil).")
		return service.AlvoMidia{}, false
	}
	if contexto == service.ContextoDocumento {
		// D101: a foto de anotacao so nasce pela rota da foto (que tira os
		// metadados); envio direto nao pode criar midia desse contexto.
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest,
			"A foto de anotação é enviada pela própria tela de foto de anotação.")
		return service.AlvoMidia{}, false
	}
	ctx := c.Request.Context()
	switch {
	case contexto == service.ContextoPerfil:
		return service.AlvoMidia{}, true
	case service.ContextoDeGranja(contexto):
		granjaID, err := uuid.Parse(granjaRaw)
		if err != nil {
			dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Informe o granja_id da mídia.")
			return service.AlvoMidia{}, false
		}
		if _, _, err := h.az.Granja(ctx, userID, granjaID, authz.Write); err != nil {
			authz.Respond(c, err, h.logger)
			return service.AlvoMidia{}, false
		}
		return service.AlvoMidia{GranjaID: &granjaID}, true
	}
	loteID, err := uuid.Parse(loteRaw)
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Informe o lote_id da mídia.")
		return service.AlvoMidia{}, false
	}
	if _, _, err := h.az.Lote(ctx, userID, loteID, acaoDoContexto(contexto)); err != nil {
		authz.Respond(c, err, h.logger)
		return service.AlvoMidia{}, false
	}
	return service.AlvoMidia{LoteID: &loteID}, true
}

// autorizarEscrita confere, na confirmacao, a mesma acao exigida no envio.
func (h *UploadHandler) autorizarEscrita(c *gin.Context, userID uuid.UUID, m *model.Midia) bool {
	var err error
	switch {
	case m.LoteID != nil:
		_, _, err = h.az.Lote(c.Request.Context(), userID, *m.LoteID, acaoDoContexto(m.Contexto))
	case m.GranjaID != nil:
		_, _, err = h.az.Granja(c.Request.Context(), userID, *m.GranjaID, authz.Write)
	}
	if err != nil {
		authz.Respond(c, err, h.logger)
		return false
	}
	return true
}

func (h *UploadHandler) responder(c *gin.Context, status int, m *model.Midia) {
	r := MidiaResponse{ID: m.ID, LoteID: m.LoteID, GranjaID: m.GranjaID, Contexto: m.Contexto, ContentType: m.ContentType,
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
		dto.RespondError(c, http.StatusNotImplemented, "STORAGE_INDISPONIVEL", "Envio de mídia indisponível: storage não configurado.")
	case errors.Is(err, service.ErrMidiaTipo), errors.Is(err, service.ErrMidiaVazia):
		dto.RespondError(c, http.StatusUnsupportedMediaType, "INVALID_FILE", err.Error())
	case errors.Is(err, service.ErrMidiaTamanho):
		dto.RespondError(c, http.StatusRequestEntityTooLarge, "FILE_TOO_LARGE", "Arquivo maior que o permitido (8 MB).")
	case errors.Is(err, service.ErrMidiaNaoExiste):
		dto.RespondNotFound(c, "Mídia não encontrada.")
	case errors.Is(err, service.ErrMidiaNaoEnviada):
		dto.RespondError(c, http.StatusConflict, "UPLOAD_PENDENTE", "O arquivo ainda não foi enviado ao storage.")
	case errors.Is(err, service.ErrMidiaPendente):
		dto.RespondError(c, http.StatusConflict, "UPLOAD_PENDENTE", "Mídia ainda não confirmada.")
	default:
		h.logger.Error("erro de midia", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao processar a mídia.")
	}
}

// Upload godoc
// @Summary      Envia midia (multipart)
// @Description  Campos: file, contexto (chat|mortalidade|checklist|ia_campo com lote_id; granja|biosseguranca com granja_id; perfil). Tipo detectado pelo conteudo.
// @Tags         midias
// @Accept       multipart/form-data
// @Produce      json
// @Security     BearerAuth
// @Success      201 {object} dto.SuccessResponse{data=MidiaResponse}
// @Router       /upload [post]
func (h *UploadHandler) Upload(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	contexto := c.DefaultPostForm("contexto", service.ContextoChat)
	alvo, ok := h.autorizarAlvo(c, userID, c.PostForm("lote_id"), c.PostForm("granja_id"), contexto)
	if !ok {
		return
	}
	file, header, err := c.Request.FormFile("file")
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Arquivo não encontrado no request. Use o campo 'file'.")
		return
	}
	defer file.Close()
	m, err := h.midias.Enviar(c.Request.Context(), userID, alvo, contexto, header.Header.Get("Content-Type"), file, header.Size)
	if err != nil {
		h.erroMidia(c, err)
		return
	}
	h.responder(c, http.StatusCreated, m)
}

type presignRequest struct {
	LoteID      string `json:"lote_id"`
	GranjaID    string `json:"granja_id"`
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
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	var req presignRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	if req.Contexto == "" {
		req.Contexto = service.ContextoChat
	}
	alvo, ok := h.autorizarAlvo(c, userID, req.LoteID, req.GranjaID, req.Contexto)
	if !ok {
		return
	}
	up, err := h.midias.PrepararUpload(c.Request.Context(), userID, alvo, req.Contexto, req.ContentType, req.Tamanho)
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
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	id, err := uuid.Parse(c.Param("id"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID da mídia inválido.")
		return
	}
	// So quem preparou confirma; e ainda precisa poder escrever no lote.
	pre, err := h.az.Midia(c.Request.Context(), userID, id, authz.Read)
	if err != nil {
		authz.Respond(c, err, h.logger)
		return
	}
	if !h.autorizarEscrita(c, userID, pre) {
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
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	id, err := uuid.Parse(c.Param("id"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID da mídia inválido.")
		return
	}
	m, err := h.az.Midia(c.Request.Context(), userID, id, authz.Read)
	if err != nil {
		authz.Respond(c, err, h.logger)
		return
	}
	h.responder(c, http.StatusOK, m)
}
