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
	ws "github.com/FBSNSOUSA/egranja/backend/internal/websocket"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"github.com/gorilla/websocket"
	"gorm.io/gorm"
)

// MaxWSConnsPerUser limita as conexoes simultaneas de um usuario (IOT-014).
const MaxWSConnsPerUser = 10

// WSHandler gerencia as conexoes WebSocket (chat, notificacoes e IoT ao vivo).
//
// Protocolo (um JSON por frame, IOT-004):
//
//	servidor -> cliente  {"type":"message","data":MensagemResponse}
//	                     {"type":"typing"|"read","data":{"user_id":...}}
//	                     {"type":"notificacao","data":Notificacao}
//	                     {"type":"iot_leitura"|"iot_alerta"|"iot_sensor","data":{...}}
//	cliente -> servidor  {"type":"message","data":{"tipo":"texto","conteudo":"..."}}
//	                     {"type":"message","data":{"tipo":"foto","midia_id":"..."}}
//	                     {"type":"typing"} | {"type":"read"} | {"type":"heartbeat"}
type WSHandler struct {
	hub      *ws.Hub
	chat     *MensagemHandler
	az       *authz.Authorizer
	db       *gorm.DB
	tickets  *auth.TicketStore
	upgrader websocket.Upgrader
	logger   *slog.Logger
}

// NewWSHandler cria o handler. allowedOrigins e a mesma allowlist do CORS:
// navegadores so conectam a partir dela; clientes nativos (sem Origin) passam
// pela autenticacao por ticket normalmente (GO-011, SEC-014).
func NewWSHandler(
	hub *ws.Hub,
	chat *MensagemHandler,
	az *authz.Authorizer,
	db *gorm.DB,
	tickets *auth.TicketStore,
	allowedOrigins []string,
	logger *slog.Logger,
) *WSHandler {
	h := &WSHandler{hub: hub, chat: chat, az: az, db: db, tickets: tickets, logger: logger}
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
// @Description  Emite um ticket opaco de uso unico (30 s) para abrir /ws/...?ticket=
// @Tags         websocket
// @Produce      json
// @Security     BearerAuth
// @Success      201 {object} dto.SuccessResponse
// @Router       /ws/ticket [post]
func (h *WSHandler) IssueTicket(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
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

// consumir valida o ticket e o limite de conexoes.
func (h *WSHandler) consumir(c *gin.Context) (auth.Ticket, bool) {
	t, ok := h.tickets.Consume(c.Query("ticket"))
	if !ok {
		dto.RespondError(c, http.StatusUnauthorized, dto.CodeTokenInvalid, "Ticket de WebSocket inválido ou expirado.")
		return t, false
	}
	if h.hub.UserConnCount(t.UserID.String()) >= MaxWSConnsPerUser {
		dto.RespondError(c, http.StatusTooManyRequests, "TOO_MANY_CONNECTIONS", "Muitas conexoes abertas para este usuário.")
		return t, false
	}
	return t, true
}

func (h *WSHandler) conectar(c *gin.Context, userID uuid.UUID, room string, revalidate func() bool) {
	conn, err := h.upgrader.Upgrade(c.Writer, c.Request, nil)
	if err != nil {
		h.logger.Warn("falha no upgrade WebSocket", slog.String("user_id", userID.String()), slog.Any("error", err))
		return
	}
	client := ws.NewClient(h.hub, conn, userID.String(), room, revalidate, h.logger)
	h.hub.Register(client)
	go client.WritePump()
	go client.ReadPump()
}

func revalidarCom(f func(ctx context.Context) error) func() bool {
	return func() bool {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		return f(ctx) == nil
	}
}

// HandleWebSocket abre o chat do lote: GET /ws/lotes/:id?ticket=
// Conectar exige leitura do lote; enviar mensagens exige a acao Chat (authz).
func (h *WSHandler) HandleWebSocket(c *gin.Context) {
	t, ok := h.consumir(c)
	if !ok {
		return
	}
	loteID, err := uuid.Parse(c.Param("id"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID do lote inválido.")
		return
	}
	// SEC-001 / GO-002: tecnico so entra se vinculado ao dono (authz central).
	if _, _, err := h.az.Lote(c.Request.Context(), t.UserID, loteID, authz.Read); err != nil {
		authz.Respond(c, err, h.logger)
		return
	}
	h.conectar(c, t.UserID, ws.LoteRoom(loteID.String()), revalidarCom(func(ctx context.Context) error {
		_, _, err := h.az.Lote(ctx, t.UserID, loteID, authz.Read)
		return err
	}))
}

// HandleUsuario abre a central de notificacoes ao vivo: GET /ws/usuario?ticket=
func (h *WSHandler) HandleUsuario(c *gin.Context) {
	t, ok := h.consumir(c)
	if !ok {
		return
	}
	h.conectar(c, t.UserID, ws.UsuarioRoom(t.UserID.String()), revalidarCom(func(ctx context.Context) error {
		var ativo bool
		if err := h.db.WithContext(ctx).Raw("SELECT ativo FROM usuarios WHERE id = ?", t.UserID).Scan(&ativo).Error; err != nil {
			return err
		}
		if !ativo {
			return authz.ErrForbidden
		}
		return nil
	}))
}

// HandleGalpao abre as leituras IoT ao vivo: GET /ws/galpoes/:id?ticket= (D45)
func (h *WSHandler) HandleGalpao(c *gin.Context) {
	t, ok := h.consumir(c)
	if !ok {
		return
	}
	galpaoID, err := uuid.Parse(c.Param("id"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID do galpão inválido.")
		return
	}
	if _, _, err := h.az.Galpao(c.Request.Context(), t.UserID, galpaoID, authz.Read); err != nil {
		authz.Respond(c, err, h.logger)
		return
	}
	h.conectar(c, t.UserID, ws.GalpaoRoom(galpaoID.String()), revalidarCom(func(ctx context.Context) error {
		_, _, err := h.az.Galpao(ctx, t.UserID, galpaoID, authz.Read)
		return err
	}))
}

// handleIncomingMessage trata {"type":"message"} vindo do chat do lote.
func (h *WSHandler) handleIncomingMessage(client *ws.Client, data json.RawMessage) {
	userID, err := uuid.Parse(client.UserID())
	if err != nil {
		return
	}
	loteID, err := uuid.Parse(ws.GetClientLoteID(client))
	if err != nil {
		return
	}
	var req dto.CreateMensagemRequest
	if err := json.Unmarshal(data, &req); err != nil {
		h.enviarErro(client, "BAD_REQUEST", "Mensagem inválida.")
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	// Visualizador le, mas nao escreve; acesso revogado durante a conexao tambem bloqueia.
	if _, _, err := h.az.Lote(ctx, userID, loteID, authz.Chat); err != nil {
		h.enviarErro(client, dto.CodeForbidden, "Você não pode enviar mensagens neste lote.")
		return
	}
	if _, err := h.chat.CriarMensagem(ctx, userID, loteID, req); err != nil {
		if em, ok := err.(*errMensagem); ok {
			h.enviarErro(client, em.code, em.msg)
			return
		}
		h.logger.Error("erro ao salvar mensagem via WebSocket", slog.Any("error", err))
		h.enviarErro(client, dto.CodeInternal, "Erro ao enviar mensagem.")
	}
}

// enviarErro responde so a conexao que enviou.
func (h *WSHandler) enviarErro(client *ws.Client, code, msg string) {
	h.hub.SendToClient(client, "error", gin.H{"code": code, "message": msg})
}
