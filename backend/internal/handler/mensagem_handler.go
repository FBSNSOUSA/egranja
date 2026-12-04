package handler

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strings"
	"time"

	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/go-playground/validator/v10"
	"github.com/google/uuid"
)

// ChatRealtime e o que o chat precisa do hub WebSocket.
type ChatRealtime interface {
	BroadcastToLote(loteID, msgType string, data interface{}, exceptUserID string)
}

// MensagemHandler gerencia os endpoints de mensagens (chat).
// Mensagens criadas por REST (inclusive pelo sync offline) e por WebSocket
// passam pelo mesmo caminho: gravam, vao ao vivo para a sala do lote (IOT-013)
// e notificam os outros participantes (D42).
type MensagemHandler struct {
	mensagemRepo *repository.MensagemRepository
	loteRepo     *repository.LoteRepository
	validate     *validator.Validate
	az           *authz.Authorizer
	midias       *service.MidiaService
	rt           ChatRealtime
	notif        *notificacao.Service
	logger       *slog.Logger
}

// NewMensagemHandler cria uma nova instancia de MensagemHandler.
func NewMensagemHandler(mensagemRepo *repository.MensagemRepository, loteRepo *repository.LoteRepository, logger *slog.Logger) *MensagemHandler {
	return &MensagemHandler{
		mensagemRepo: mensagemRepo,
		loteRepo:     loteRepo,
		validate:     validator.New(),
		logger:       logger,
	}
}

// WithIntegracoes injeta storage de midia, hub e notificacoes (P2-C).
func (h *MensagemHandler) WithIntegracoes(midias *service.MidiaService, rt ChatRealtime, notif *notificacao.Service) *MensagemHandler {
	h.midias, h.rt, h.notif = midias, rt, notif
	return h
}

// List godoc
// @Summary      Listar mensagens
// @Description  Lista mensagens de um lote com paginacao; midias vem com URL pre-assinada (15 min)
// @Tags         mensagens
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Success      200 {object} dto.SuccessResponse{data=[]dto.MensagemResponse}
// @Router       /lotes/{id}/mensagens [get]
func (h *MensagemHandler) List(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	page, perPage := dto.ParsePagination(c)
	mensagens, total, err := h.mensagemRepo.FindByLote(lote.ID, page, perPage)
	if err != nil {
		h.logger.Error("Erro ao listar mensagens", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao listar mensagens.")
		return
	}
	response := make([]dto.MensagemResponse, 0, len(mensagens))
	for i := range mensagens {
		response = append(response, h.buildMensagemResponse(c.Request.Context(), &mensagens[i]))
	}
	dto.RespondSuccessWithPagination(c, response, dto.NewPaginationMeta(page, perPage, total))
}

// errMensagem e um erro de validacao do chat, com codigo e status.
type errMensagem struct {
	status int
	code   string
	msg    string
}

func (e *errMensagem) Error() string { return e.msg }

// CriarMensagem valida, grava, transmite e notifica. Usado por REST e WS.
// A autorizacao (acao Chat no lote) ja foi feita pelo chamador.
func (h *MensagemHandler) CriarMensagem(ctx context.Context, userID, loteID uuid.UUID, req dto.CreateMensagemRequest) (*dto.MensagemResponse, error) {
	if err := h.validate.Struct(req); err != nil {
		return nil, &errMensagem{http.StatusUnprocessableEntity, dto.CodeValidation, "Tipo de mensagem invalido."}
	}
	mensagem := model.Mensagem{LoteID: loteID, RemetenteID: userID, Tipo: req.Tipo, Conteudo: req.Conteudo}

	switch req.Tipo {
	case "foto", "audio":
		// IOT-016/SEC-016: so midia do proprio storage, do mesmo lote e ativa.
		if req.MidiaID == nil {
			return nil, &errMensagem{http.StatusUnprocessableEntity, dto.CodeValidation, "Envie a midia antes (POST /upload) e informe midia_id."}
		}
		if h.midias == nil {
			return nil, &errMensagem{http.StatusNotImplemented, "STORAGE_INDISPONIVEL", "Envio de midia indisponivel."}
		}
		m, err := h.midias.Buscar(ctx, *req.MidiaID)
		if err != nil || m.LoteID == nil || *m.LoteID != loteID || m.Status != "ativo" {
			return nil, &errMensagem{http.StatusUnprocessableEntity, "MIDIA_INVALIDA", "Midia inexistente, pendente ou de outro lote."}
		}
		if (req.Tipo == "audio") != strings.HasPrefix(m.ContentType, "audio/") {
			return nil, &errMensagem{http.StatusUnprocessableEntity, "MIDIA_INVALIDA", "O tipo da mensagem nao combina com a midia."}
		}
		mensagem.MidiaID = &m.ID
	case "texto":
		if req.Conteudo == nil || strings.TrimSpace(*req.Conteudo) == "" {
			return nil, &errMensagem{http.StatusUnprocessableEntity, dto.CodeValidation, "Mensagem vazia."}
		}
	case "solicitacao":
		status := "pendente"
		mensagem.SolicitacaoStatus = &status
		if req.SolicitacaoPrazo != nil {
			if prazo, err := time.Parse("2006-01-02T15:04:05", *req.SolicitacaoPrazo); err == nil {
				mensagem.SolicitacaoPrazo = &prazo
			} else if prazo, err := time.Parse(time.RFC3339, *req.SolicitacaoPrazo); err == nil {
				mensagem.SolicitacaoPrazo = &prazo
			}
		}
	}
	if req.Conteudo != nil && len(*req.Conteudo) > 4000 {
		return nil, &errMensagem{http.StatusUnprocessableEntity, dto.CodeValidation, "Mensagem muito longa (maximo 4000 caracteres)."}
	}

	if err := h.mensagemRepo.Create(&mensagem); err != nil {
		return nil, err
	}
	completa, err := h.mensagemRepo.FindByID(mensagem.ID)
	if err != nil || completa == nil {
		completa = &mensagem
	}
	resp := h.buildMensagemResponse(ctx, completa)
	h.publicar(ctx, userID, loteID, completa, resp)
	return &resp, nil
}

func (h *MensagemHandler) publicar(ctx context.Context, userID, loteID uuid.UUID, m *model.Mensagem, resp dto.MensagemResponse) {
	if h.rt != nil {
		// Inclui o remetente: ele recebe o ID gerado e as outras abas dele atualizam.
		h.rt.BroadcastToLote(loteID.String(), "message", resp, "")
	}
	if h.notif == nil {
		return
	}
	tipo := notificacao.TipoChatMensagem
	titulo := "Nova mensagem no chat do lote"
	if m.Tipo == "solicitacao" {
		tipo, titulo = notificacao.TipoChatSolicitacao, "Nova solicitacao do tecnico"
	}
	if m.Remetente.Nome != "" {
		titulo += " (" + m.Remetente.Nome + ")"
	}
	corpo := "Toque para abrir a conversa."
	switch {
	case m.Tipo == "foto":
		corpo = "Foto enviada."
	case m.Tipo == "audio":
		corpo = "Audio enviado."
	case m.Conteudo != nil:
		corpo = truncarTexto(*m.Conteudo, 140)
	}
	msg := notificacao.Mensagem{Tipo: tipo, Titulo: titulo, Corpo: corpo, Dados: map[string]interface{}{
		"lote_id": loteID.String(), "mensagem_id": m.ID.String(), "rota": "/chat/" + loteID.String(),
	}}
	nctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 10*time.Second)
	defer cancel()
	if err := h.notif.EnviarParaLote(nctx, loteID, userID, msg); err != nil {
		h.logger.Warn("falha ao notificar mensagem do chat", slog.Any("error", err))
	}
}

func truncarTexto(s string, n int) string {
	r := []rune(s)
	if len(r) <= n {
		return s
	}
	return string(r[:n-1]) + "…"
}

func (h *MensagemHandler) responderErro(c *gin.Context, err error) {
	var em *errMensagem
	if errors.As(err, &em) {
		dto.RespondError(c, em.status, em.code, em.msg)
		return
	}
	h.logger.Error("Erro ao enviar mensagem", slog.Any("error", err))
	dto.RespondInternalError(c, "Erro ao enviar mensagem.")
}

// Create godoc
// @Summary      Enviar mensagem
// @Description  Envia uma mensagem no chat do lote. Foto/audio: envie antes por /upload (contexto chat) e informe midia_id.
// @Tags         mensagens
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        body body dto.CreateMensagemRequest true "Dados da mensagem"
// @Success      201 {object} dto.SuccessResponse{data=dto.MensagemResponse}
// @Router       /lotes/{id}/mensagens [post]
func (h *MensagemHandler) Create(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
		return
	}
	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return
	}
	var req dto.CreateMensagemRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Corpo da requisicao invalido.")
		return
	}
	resp, err := h.CriarMensagem(c.Request.Context(), userID, lote.ID, req)
	if err != nil {
		h.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, resp)
}

// MarcarLida godoc
// @Summary      Marcar mensagem como lida
// @Tags         mensagens
// @Produce      json
// @Security     BearerAuth
// @Param        mid path string true "ID da mensagem"
// @Success      200 {object} dto.SuccessResponse
// @Router       /mensagens/{mid}/lida [patch]
func (h *MensagemHandler) MarcarLida(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
		return
	}
	mid, err := uuid.Parse(c.Param("mid"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "ID da mensagem invalido.")
		return
	}
	// SEC-025: so quem le o lote marca a mensagem, e nunca a propria.
	msg, err := h.az.Mensagem(c.Request.Context(), userID, mid, authz.Read)
	if err != nil {
		authz.Respond(c, err, h.logger)
		return
	}
	if msg.RemetenteID == userID {
		dto.RespondError(c, http.StatusUnprocessableEntity, "OWN_MESSAGE", "O remetente nao marca a propria mensagem como lida.")
		return
	}
	if err := h.mensagemRepo.MarcarLida(msg.ID); err != nil {
		if errors.Is(err, repository.ErrMensagemNotFound) {
			dto.RespondNotFound(c, "Mensagem nao encontrada.")
			return
		}
		h.logger.Error("Erro ao marcar mensagem como lida", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao marcar mensagem como lida.")
		return
	}
	if h.rt != nil {
		h.rt.BroadcastToLote(msg.LoteID.String(), "read", map[string]string{"mensagem_id": msg.ID.String(), "user_id": userID.String()}, "")
	}
	dto.RespondSuccess(c, http.StatusOK, map[string]string{"message": "Mensagem marcada como lida."})
}

// CriarVisita godoc
// @Summary      Registrar visita tecnica
// @Tags         mensagens
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        body body dto.VisitaRequest true "Dados da visita"
// @Success      201 {object} dto.SuccessResponse{data=dto.MensagemResponse}
// @Router       /lotes/{id}/visitas [post]
func (h *MensagemHandler) CriarVisita(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
		return
	}
	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return
	}
	var req dto.VisitaRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Corpo da requisicao invalido.")
		return
	}
	conteudo := fmt.Sprintf("Visita tecnica em %s", req.DataHora)
	if req.Observacoes != nil {
		conteudo += "\nObservacoes: " + *req.Observacoes
	}
	mensagem := model.Mensagem{LoteID: lote.ID, RemetenteID: userID, Tipo: "visita", Conteudo: &conteudo}
	if err := h.mensagemRepo.Create(&mensagem); err != nil {
		h.logger.Error("Erro ao registrar visita", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao registrar visita.")
		return
	}
	completa, _ := h.mensagemRepo.FindByID(mensagem.ID)
	if completa == nil {
		completa = &mensagem
	}
	resp := h.buildMensagemResponse(c.Request.Context(), completa)
	h.publicar(c.Request.Context(), userID, lote.ID, completa, resp)
	dto.RespondSuccess(c, http.StatusCreated, resp)
}

func (h *MensagemHandler) buildMensagemResponse(ctx context.Context, m *model.Mensagem) dto.MensagemResponse {
	resp := dto.MensagemResponse{
		ID:                m.ID,
		LoteID:            m.LoteID,
		RemetenteID:       m.RemetenteID,
		RemetenteNome:     m.Remetente.Nome,
		RemetenteTipo:     m.Remetente.Tipo,
		Tipo:              m.Tipo,
		Conteudo:          m.Conteudo,
		MidiaID:           m.MidiaID,
		SolicitacaoStatus: m.SolicitacaoStatus,
		SolicitacaoPrazo:  m.SolicitacaoPrazo,
		Lida:              m.Lida,
		CreatedAt:         m.CreatedAt,
	}
	if m.MidiaID != nil && h.midias != nil {
		if u := h.midias.URLPorID(ctx, *m.MidiaID); u != "" {
			resp.MidiaURL = &u
		}
	}
	return resp
}
