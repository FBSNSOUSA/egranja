package handler

import (
	"errors"
	"log/slog"
	"net/http"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// NotificacaoHandler: central in-app, preferencias e assinatura push (D42).
type NotificacaoHandler struct {
	svc           *notificacao.Service
	assinante     notificacao.Assinante
	ntfyPublicURL string
	logger        *slog.Logger
}

// NewNotificacaoHandler cria o handler. assinante nil = push desligado.
func NewNotificacaoHandler(svc *notificacao.Service, assinante notificacao.Assinante, ntfyPublicURL string, logger *slog.Logger) *NotificacaoHandler {
	return &NotificacaoHandler{svc: svc, assinante: assinante, ntfyPublicURL: ntfyPublicURL, logger: logger}
}

func usuario(c *gin.Context) (uuid.UUID, bool) {
	id, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
	}
	return id, ok
}

// Listar godoc
// @Summary      Central de notificacoes do usuario
// @Tags         notificacoes
// @Produce      json
// @Security     BearerAuth
// @Param        nao_lidas query bool false "So nao lidas"
// @Router       /notificacoes [get]
func (h *NotificacaoHandler) Listar(c *gin.Context) {
	uid, ok := usuario(c)
	if !ok {
		return
	}
	page, size := dto.ParsePagination(c)
	itens, total, err := h.svc.Listar(c.Request.Context(), uid, c.Query("nao_lidas") == "true", page, size)
	if err != nil {
		h.logger.Error("erro ao listar notificacoes", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao listar notificacoes.")
		return
	}
	dto.RespondSuccessWithPagination(c, itens, dto.NewPaginationMeta(page, size, total))
}

// Contagem godoc
// @Summary      Numero de notificacoes nao lidas
// @Tags         notificacoes
// @Security     BearerAuth
// @Router       /notificacoes/nao-lidas [get]
func (h *NotificacaoHandler) Contagem(c *gin.Context) {
	uid, ok := usuario(c)
	if !ok {
		return
	}
	n, err := h.svc.ContarNaoLidas(c.Request.Context(), uid)
	if err != nil {
		dto.RespondInternalError(c, "Erro ao contar notificacoes.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{"nao_lidas": n})
}

// MarcarLida godoc
// @Summary      Marca uma notificacao como lida
// @Tags         notificacoes
// @Security     BearerAuth
// @Router       /notificacoes/{nid}/lida [patch]
func (h *NotificacaoHandler) MarcarLida(c *gin.Context) {
	uid, ok := usuario(c)
	if !ok {
		return
	}
	id, err := uuid.Parse(c.Param("nid"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID invalido.")
		return
	}
	if err := h.svc.MarcarLida(c.Request.Context(), uid, id); err != nil {
		if errors.Is(err, notificacao.ErrNaoEncontrada) {
			dto.RespondNotFound(c, "Notificacao nao encontrada.")
			return
		}
		dto.RespondInternalError(c, "Erro ao marcar notificacao.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{"lida": true})
}

// MarcarTodas godoc
// @Summary      Marca todas como lidas
// @Tags         notificacoes
// @Security     BearerAuth
// @Router       /notificacoes/lidas [post]
func (h *NotificacaoHandler) MarcarTodas(c *gin.Context) {
	uid, ok := usuario(c)
	if !ok {
		return
	}
	n, err := h.svc.MarcarTodasLidas(c.Request.Context(), uid)
	if err != nil {
		dto.RespondInternalError(c, "Erro ao marcar notificacoes.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{"marcadas": n})
}

// Preferencias godoc
// @Summary      Preferencias de canal por tipo de notificacao
// @Tags         notificacoes
// @Security     BearerAuth
// @Router       /notificacoes/preferencias [get]
func (h *NotificacaoHandler) Preferencias(c *gin.Context) {
	uid, ok := usuario(c)
	if !ok {
		return
	}
	prefs, err := h.svc.Preferencias(c.Request.Context(), uid)
	if err != nil {
		dto.RespondInternalError(c, "Erro ao buscar preferencias.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{
		"preferencias":     prefs,
		"push_disponivel":  h.svc.PushHabilitado() && h.assinante != nil,
		"email_disponivel": h.svc.EmailHabilitado(),
	})
}

// SalvarPreferencias godoc
// @Summary      Salva preferencias (lista de {tipo, push, email})
// @Tags         notificacoes
// @Accept       json
// @Security     BearerAuth
// @Router       /notificacoes/preferencias [put]
func (h *NotificacaoHandler) SalvarPreferencias(c *gin.Context) {
	uid, ok := usuario(c)
	if !ok {
		return
	}
	var req struct {
		Preferencias []notificacao.Preferencia `json:"preferencias"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo invalido.")
		return
	}
	if err := h.svc.SalvarPreferencias(c.Request.Context(), uid, req.Preferencias); err != nil {
		if errors.Is(err, notificacao.ErrTipoInvalido) {
			dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, err.Error())
			return
		}
		dto.RespondInternalError(c, "Erro ao salvar preferencias.")
		return
	}
	h.Preferencias(c)
}

// AssinarPush godoc
// @Summary      Emite topico e token so-leitura do ntfy para este usuario
// @Description  O app assina wss://<servidor>/<topico>/ws com o token. Chamar de novo rotaciona o token.
// @Tags         notificacoes
// @Security     BearerAuth
// @Router       /notificacoes/push/assinatura [post]
func (h *NotificacaoHandler) AssinarPush(c *gin.Context) {
	uid, ok := usuario(c)
	if !ok {
		return
	}
	a, err := h.svc.EmitirAssinaturaPush(c.Request.Context(), h.assinante, h.ntfyPublicURL, uid)
	if err != nil {
		if errors.Is(err, notificacao.ErrPushDesligado) {
			dto.RespondError(c, http.StatusNotImplemented, "PUSH_INDISPONIVEL", "Push nao configurado neste servidor.")
			return
		}
		h.logger.Error("erro ao emitir assinatura push", slog.Any("error", err))
		dto.RespondError(c, http.StatusBadGateway, dto.CodeUnavailable, "Servidor de push indisponivel.")
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, a)
}

// RevogarPush godoc
// @Summary      Revoga a assinatura push (logout do aparelho)
// @Tags         notificacoes
// @Security     BearerAuth
// @Router       /notificacoes/push/assinatura [delete]
func (h *NotificacaoHandler) RevogarPush(c *gin.Context) {
	uid, ok := usuario(c)
	if !ok {
		return
	}
	if err := h.svc.RevogarAssinaturaPush(c.Request.Context(), h.assinante, uid); err != nil {
		dto.RespondInternalError(c, "Erro ao revogar assinatura.")
		return
	}
	c.Status(http.StatusNoContent)
}
