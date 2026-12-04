package websocket

import (
	"encoding/json"
	"log/slog"
	"time"

	"github.com/gorilla/websocket"
)

const (
	writeWait      = 10 * time.Second
	pongWait       = 60 * time.Second
	pingPeriod     = 54 * time.Second
	maxMessageSize = 64 << 10

	// RevalidatePeriod e o intervalo de revalidacao do acesso (IOT-014).
	RevalidatePeriod = 5 * time.Minute

	// CloseForbidden e o codigo de fechamento quando o acesso foi revogado.
	CloseForbidden = 4403
)

// Client e uma conexao WebSocket numa sala.
type Client struct {
	hub    *Hub
	conn   *websocket.Conn
	send   chan []byte
	userID string
	room   string
	logger *slog.Logger

	// revalidate devolve false quando o usuario perdeu o acesso a sala.
	revalidate func() bool
	// rate limita mensagens recebidas (token bucket simples).
	tokens    float64
	lastToken time.Time
}

// NewClient cria um cliente. revalidate pode ser nil.
func NewClient(hub *Hub, conn *websocket.Conn, userID, room string, revalidate func() bool, logger *slog.Logger) *Client {
	return &Client{
		hub: hub, conn: conn, send: make(chan []byte, 256),
		userID: userID, room: room, logger: logger,
		revalidate: revalidate, tokens: msgBurst, lastToken: time.Now(),
	}
}

// UserID devolve o usuario da conexao.
func (c *Client) UserID() string { return c.userID }

// Room devolve a sala da conexao.
func (c *Client) Room() string { return c.room }

// GetClientUserID e GetClientLoteID mantem a API antiga do handler de chat.
func GetClientUserID(c *Client) string { return c.userID }

// GetClientLoteID devolve o lote da sala de chat ("" se nao for sala de lote).
func GetClientLoteID(c *Client) string {
	id, _ := RoomID(c.room, RoomLote)
	return id
}

// Limite de mensagens recebidas por conexao: rajada de 20, 5 por segundo.
const (
	msgBurst  = 20.0
	msgPerSec = 5.0
)

func (c *Client) allow() bool {
	now := time.Now()
	c.tokens += now.Sub(c.lastToken).Seconds() * msgPerSec
	if c.tokens > msgBurst {
		c.tokens = msgBurst
	}
	c.lastToken = now
	if c.tokens < 1 {
		return false
	}
	c.tokens--
	return true
}

// ReadPump le mensagens do cliente ate a conexao fechar.
func (c *Client) ReadPump() {
	defer func() {
		c.hub.unregisterClient(c)
		_ = c.conn.Close()
	}()
	c.conn.SetReadLimit(maxMessageSize)
	_ = c.conn.SetReadDeadline(time.Now().Add(pongWait))
	c.conn.SetPongHandler(func(string) error {
		return c.conn.SetReadDeadline(time.Now().Add(pongWait))
	})

	_, isLote := RoomID(c.room, RoomLote)
	for {
		_, raw, err := c.conn.ReadMessage()
		if err != nil {
			if websocket.IsUnexpectedCloseError(err, websocket.CloseGoingAway, websocket.CloseNormalClosure) {
				c.logger.Debug("WebSocket fechado de forma inesperada", slog.String("sala", c.room), slog.Any("error", err))
			}
			return
		}
		_ = c.conn.SetReadDeadline(time.Now().Add(pongWait))
		if !c.allow() {
			continue // flood: descarta
		}
		var msg WSMessage
		if err := json.Unmarshal(raw, &msg); err != nil {
			continue
		}
		switch msg.Type {
		case "heartbeat":
			// so renova o deadline
		case "typing", "read":
			if isLote {
				c.hub.Broadcast(c.room, msg.Type, map[string]string{"user_id": c.userID}, c.userID)
			}
		case "message":
			if isLote && c.hub.onMessage != nil {
				c.hub.onMessage(c, msg.Data)
			}
		}
	}
}

// WritePump envia as mensagens da fila, uma por frame (IOT-004), e pings.
func (c *Client) WritePump() {
	ping := time.NewTicker(pingPeriod)
	reval := time.NewTicker(RevalidatePeriod)
	defer func() {
		ping.Stop()
		reval.Stop()
		_ = c.conn.Close()
	}()
	for {
		select {
		case msg, ok := <-c.send:
			_ = c.conn.SetWriteDeadline(time.Now().Add(writeWait))
			if !ok {
				_ = c.conn.WriteMessage(websocket.CloseMessage,
					websocket.FormatCloseMessage(websocket.CloseGoingAway, "servidor encerrando"))
				return
			}
			if err := c.conn.WriteMessage(websocket.TextMessage, msg); err != nil {
				return
			}
		case <-ping.C:
			_ = c.conn.SetWriteDeadline(time.Now().Add(writeWait))
			if err := c.conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				return
			}
		case <-reval.C:
			if c.revalidate != nil && !c.revalidate() {
				_ = c.conn.SetWriteDeadline(time.Now().Add(writeWait))
				_ = c.conn.WriteMessage(websocket.CloseMessage,
					websocket.FormatCloseMessage(CloseForbidden, "acesso revogado"))
				return
			}
		}
	}
}
