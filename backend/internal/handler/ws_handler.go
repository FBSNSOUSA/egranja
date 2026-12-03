package handler

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	ws "github.com/FBSNSOUSA/egranja/backend/internal/websocket"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"github.com/gorilla/websocket"
)

// WSHandler gerencia conexoes WebSocket para chat em tempo real.
type WSHandler struct {
	hub          *ws.Hub
	mensagemRepo *repository.MensagemRepository
	az           *authz.Authorizer
	tickets      *auth.TicketStore
	upgrader     websocket.Upgrader
	logger       *slog.Logger
}

// WSMessageData representa os dados de uma mensagem recebida via WebSocket.
type WSMessageData struct {
	Tipo              string  `json:"tipo"`
	Conteudo          *string `json:"conteudo,omitempty"`
	MidiaURL          *string `json:"midia_url,omitempty"`
	MidiaThumbnailURL *string `json:"midia_thumbnail_url,omitempty"`
	SolicitacaoPrazo  *string `json:"solicitacao_prazo,omitempty"`
}

// NewWSHandler cria o handler. allowedOrigins e a mesma allowlist do CORS:
// navegadores so conectam a partir dela; clientes nativos (sem Origin) passam
// pela autenticacao por ticket normalmente (GO-011, SEC-014).
func NewWSHandler(
	hub *ws.Hub,
	mensagemRepo *repository.MensagemRepository,
	az *authz.Authorizer,
	tickets *auth.TicketStore,
	allowedOrigins []string,
	logger *slog.Logger,
) *WSHandler {
	h := &WSHandler{
		hub:          hub,
		mensagemRepo: mensagemRepo,
		az:           az,
		tickets:      tickets,
		logger:       logger,
	}
	h.upgrader = websocket.Upgrader{
		ReadBufferSize:  1024,
		WriteBufferSize: 1024,
		CheckOrigin: func(r *http.Request) bool {
			origin := r.Header.Get("Origin")
			return origin == "" || middleware.OriginAllowed(origin, allowedOrigins)
		},
	}
	hub.SetOnMessage(h.handleIncomingMessage)
	return h
}

// IssueTicket godoc
// @Summary      Ticket de WebSocket
// @Description  Emite um ticket opaco de uso unico (30 s) para abrir /ws/lotes/:id?ticket=
// @Tags         websocket
// @Produce      json
// @Security     BearerAuth
// @Success      201 {object} dto.SuccessResponse
// @Router       /ws/ticket [post]
func (h *WSHandler) IssueTicket(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
		return
	}
	tipo, _ := middleware.GetUserTipoFromContext(c)
	ticket, ttl, err := h.tickets.Issue(userID, tipo)
	if err != nil {
		h.logger.Error("erro ao emitir ticket de WebSocket", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao emitir ticket.")
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, gin.H{"ticket": ticket, "expires_in": int(ttl.Seconds())})
}

// HandleWebSocket faz o upgrade para WebSocket.
// Rota: GET /ws/lotes/:id?ticket=<ticket de POST /api/v1/ws/ticket>
// Conectar exige leitura do lote; enviar mensagens exige a acao Chat (authz).
func (h *WSHandler) HandleWebSocket(c *gin.Context) {
	t, ok := h.tickets.Consume(c.Query("ticket"))
	if !ok {
		dto.RespondError(c, http.StatusUnauthorized, dto.CodeTokenInvalid, "Ticket de WebSocket invalido ou expirado.")
		return
	}

	loteID, err := uuid.Parse(c.Param("id"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID do lote invalido.")
		return
	}

	// SEC-001 / GO-002: tecnico so entra se vinculado ao dono (authz central).
	if _, _, err := h.az.Lote(c.Request.Context(), t.UserID, loteID, authz.Read); err != nil {
		authz.Respond(c, err, h.logger)
		return
	}

	conn, err := h.upgrader.Upgrade(c.Writer, c.Request, nil)
	if err != nil {
		h.logger.Warn("falha no upgrade WebSocket", slog.String("user_id", t.UserID.String()), slog.Any("error", err))
		return
	}

	client := ws.NewClient(h.hub, conn, t.UserID.String(), loteID.String(), h.logger)
	h.hub.Register(client)
	go client.WritePump()
	go client.ReadPump()
}

// podeConversar revalida, a cada mensagem, se o usuario ainda pode conversar no lote.
func (h *WSHandler) podeConversar(userID, loteID uuid.UUID) bool {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_, _, err := h.az.Lote(ctx, userID, loteID, authz.Chat)
	return err == nil
}

func (h *WSHandler) handleIncomingMessage(client *ws.Client, data json.RawMessage) {
	userID := ws.GetClientUserID(client)
	loteID := ws.GetClientLoteID(client)

	// Decodificar dados da mensagem
	var msgData WSMessageData
	if err := json.Unmarshal(data, &msgData); err != nil {
		h.logger.Warn("Dados de mensagem WebSocket invalidos",
			slog.String("user_id", userID),
			slog.Any("error", err),
		)
		return
	}

	// Validar tipo
	validTypes := map[string]bool{
		"texto": true, "foto": true, "audio": true, "solicitacao": true,
	}
	if !validTypes[msgData.Tipo] {
		h.logger.Warn("Tipo de mensagem invalido via WebSocket",
			slog.String("tipo", msgData.Tipo),
			slog.String("user_id", userID),
		)
		return
	}

	// Converter IDs
	parsedUserID, err := uuid.Parse(userID)
	if err != nil {
		h.logger.Error("Erro ao parsear user_id do WebSocket", slog.Any("error", err))
		return
	}
	parsedLoteID, err := uuid.Parse(loteID)
	if err != nil {
		h.logger.Error("Erro ao parsear lote_id do WebSocket", slog.Any("error", err))
		return
	}

	// Visualizador le, mas nao escreve; acesso revogado durante a conexao tambem bloqueia.
	if !h.podeConversar(parsedUserID, parsedLoteID) {
		h.logger.Warn("mensagem WebSocket recusada pela autorizacao",
			slog.String("user_id", userID), slog.String("lote_id", loteID))
		return
	}

	// Criar mensagem no banco
	mensagem := model.Mensagem{
		LoteID:            parsedLoteID,
		RemetenteID:       parsedUserID,
		Tipo:              msgData.Tipo,
		Conteudo:          msgData.Conteudo,
		MidiaURL:          msgData.MidiaURL,
		MidiaThumbnailURL: msgData.MidiaThumbnailURL,
	}

	if msgData.Tipo == "solicitacao" {
		status := "pendente"
		mensagem.SolicitacaoStatus = &status
		if msgData.SolicitacaoPrazo != nil {
			prazo, err := time.Parse("2006-01-02T15:04:05", *msgData.SolicitacaoPrazo)
			if err == nil {
				mensagem.SolicitacaoPrazo = &prazo
			}
		}
	}

	if err := h.mensagemRepo.Create(&mensagem); err != nil {
		h.logger.Error("Erro ao salvar mensagem via WebSocket",
			slog.String("user_id", userID),
			slog.String("lote_id", loteID),
			slog.Any("error", err),
		)
		return
	}

	// Recarregar com remetente
	mensagemCompleta, _ := h.mensagemRepo.FindByID(mensagem.ID)

	var response interface{}
	if mensagemCompleta != nil {
		response = dto.MensagemResponse{
			ID:                mensagemCompleta.ID,
			LoteID:            mensagemCompleta.LoteID,
			RemetenteID:       mensagemCompleta.RemetenteID,
			RemetenteNome:     mensagemCompleta.Remetente.Nome,
			RemetenteTipo:     mensagemCompleta.Remetente.Tipo,
			Tipo:              mensagemCompleta.Tipo,
			Conteudo:          mensagemCompleta.Conteudo,
			MidiaURL:          mensagemCompleta.MidiaURL,
			MidiaThumbnailURL: mensagemCompleta.MidiaThumbnailURL,
			SolicitacaoStatus: mensagemCompleta.SolicitacaoStatus,
			SolicitacaoPrazo:  mensagemCompleta.SolicitacaoPrazo,
			Lida:              mensagemCompleta.Lida,
			CreatedAt:         mensagemCompleta.CreatedAt,
		}
	} else {
		response = mensagem
	}

	// Broadcast para todos os clients do lote (incluindo o remetente, pois ele precisa do ID gerado)
	h.hub.BroadcastToLote(loteID, "message", response, "")

	h.logger.Debug("Mensagem WebSocket processada",
		slog.String("user_id", userID),
		slog.String("lote_id", loteID),
		slog.String("tipo", msgData.Tipo),
	)
}
