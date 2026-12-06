// Package websocket implementa o hub de tempo real do Granjex.
//
// Cada conexao pertence a uma sala:
//
//	lote:<id>     chat do lote
//	usuario:<id>  central de notificacoes do usuario (D42)
//	galpao:<id>   leituras e alertas IoT ao vivo (D45, IOT-005)
//
// Protocolo: cada frame de texto carrega exatamente um JSON
// {"type": "...", "data": {...}} (IOT-004: nunca dois JSON no mesmo frame).
// O hub vive em memoria: o backend roda com 1 replica (D46). Para escalar,
// troque o fan-out por um broker (PG LISTEN/NOTIFY ou Redis), ver docs/notificacoes.md.
package websocket

import (
	"encoding/json"
	"log/slog"
	"strings"
	"sync"
)

// Prefixos de sala.
const (
	RoomLote    = "lote:"
	RoomUsuario = "usuario:"
	RoomGalpao  = "galpao:"
)

// LoteRoom, UsuarioRoom e GalpaoRoom montam o nome da sala.
func LoteRoom(id string) string    { return RoomLote + id }
func UsuarioRoom(id string) string { return RoomUsuario + id }
func GalpaoRoom(id string) string  { return RoomGalpao + id }

// MessageHandler e chamado quando um cliente envia {"type":"message"}.
type MessageHandler func(client *Client, data json.RawMessage)

// WSMessage e o envelope de todo frame.
type WSMessage struct {
	Type string          `json:"type"`
	Data json.RawMessage `json:"data,omitempty"`
}

type broadcastMsg struct {
	room     string
	payload  []byte
	exceptID string
	direct   *Client // entrega so a esta conexao
}

// Hub gerencia as salas. Um unico goroutine (Run) altera o mapa.
type Hub struct {
	mu      sync.RWMutex
	rooms   map[string]map[*Client]struct{}
	perUser map[string]int

	register   chan *Client
	unregister chan *Client
	broadcast  chan broadcastMsg

	onMessage MessageHandler

	quit     chan struct{}
	quitOnce sync.Once
	done     chan struct{}

	logger *slog.Logger
}

// NewHub cria o hub.
func NewHub(logger *slog.Logger) *Hub {
	return &Hub{
		rooms:      make(map[string]map[*Client]struct{}),
		perUser:    make(map[string]int),
		register:   make(chan *Client),
		unregister: make(chan *Client, 64),
		broadcast:  make(chan broadcastMsg, 1024),
		quit:       make(chan struct{}),
		done:       make(chan struct{}),
		logger:     logger,
	}
}

// Stop encerra o hub: cada cliente recebe o close frame e a conexao termina.
// Seguro para chamar mais de uma vez.
func (h *Hub) Stop() {
	h.quitOnce.Do(func() { close(h.quit) })
}

// Run e o loop principal (go hub.Run()).
func (h *Hub) Run() {
	defer close(h.done)
	for {
		select {
		case <-h.quit:
			h.closeAll()
			return
		case c := <-h.register:
			h.mu.Lock()
			if h.rooms[c.room] == nil {
				h.rooms[c.room] = make(map[*Client]struct{})
			}
			h.rooms[c.room][c] = struct{}{}
			h.perUser[c.userID]++
			h.mu.Unlock()
			h.logger.Debug("cliente WebSocket registrado", slog.String("sala", c.room), slog.String("user_id", c.userID))
		case c := <-h.unregister:
			h.remove(c)
		case m := <-h.broadcast:
			h.deliver(m)
		}
	}
}

func (h *Hub) remove(c *Client) {
	h.mu.Lock()
	defer h.mu.Unlock()
	clients, ok := h.rooms[c.room]
	if !ok {
		return
	}
	if _, exists := clients[c]; !exists {
		return
	}
	delete(clients, c)
	close(c.send)
	if len(clients) == 0 {
		delete(h.rooms, c.room)
	}
	if h.perUser[c.userID]--; h.perUser[c.userID] <= 0 {
		delete(h.perUser, c.userID)
	}
}

func (h *Hub) deliver(m broadcastMsg) {
	h.mu.RLock()
	var lentos []*Client
	if m.direct != nil {
		if _, ok := h.rooms[m.direct.room][m.direct]; ok {
			select {
			case m.direct.send <- m.payload:
			default:
			}
		}
		h.mu.RUnlock()
		return
	}
	for c := range h.rooms[m.room] {
		if m.exceptID != "" && c.userID == m.exceptID {
			continue
		}
		select {
		case c.send <- m.payload:
		default:
			lentos = append(lentos, c) // buffer cheio: remove uma unica vez (IOT-015)
		}
	}
	h.mu.RUnlock()
	for _, c := range lentos {
		h.logger.Warn("cliente WebSocket lento removido", slog.String("sala", c.room), slog.String("user_id", c.userID))
		h.remove(c)
	}
}

func (h *Hub) closeAll() {
	h.mu.Lock()
	defer h.mu.Unlock()
	for room, clients := range h.rooms {
		for c := range clients {
			close(c.send)
		}
		delete(h.rooms, room)
	}
	h.perUser = map[string]int{}
}

// Broadcast envia {"type","data"} a todos da sala, exceto exceptUserID ("" = todos).
func (h *Hub) Broadcast(room, msgType string, data interface{}, exceptUserID string) {
	h.enqueue(broadcastMsg{room: room, exceptID: exceptUserID}, msgType, data)
}

// SendToClient envia so para uma conexao (ex.: erro de validacao do autor).
func (h *Hub) SendToClient(c *Client, msgType string, data interface{}) {
	h.enqueue(broadcastMsg{room: c.room, direct: c}, msgType, data)
}

func (h *Hub) enqueue(m broadcastMsg, msgType string, data interface{}) {
	raw, err := json.Marshal(data)
	if err != nil {
		h.logger.Error("erro ao serializar dados do WebSocket", slog.Any("error", err))
		return
	}
	payload, err := json.Marshal(WSMessage{Type: msgType, Data: raw})
	if err != nil {
		return
	}
	m.payload = payload
	room := m.room
	select {
	case h.broadcast <- m:
	case <-h.quit:
	default:
		h.logger.Warn("fila de broadcast do WebSocket cheia; mensagem descartada", slog.String("sala", room))
	}
}

// BroadcastToLote envia para a sala do chat do lote.
func (h *Hub) BroadcastToLote(loteID, msgType string, data interface{}, exceptUserID string) {
	h.Broadcast(LoteRoom(loteID), msgType, data, exceptUserID)
}

// EnviarParaUsuario envia para todas as conexoes do usuario na sala pessoal.
func (h *Hub) EnviarParaUsuario(userID, msgType string, data interface{}) {
	h.Broadcast(UsuarioRoom(userID), msgType, data, "")
}

// BroadcastToGalpao envia para quem acompanha o galpao ao vivo.
func (h *Hub) BroadcastToGalpao(galpaoID, msgType string, data interface{}) {
	h.Broadcast(GalpaoRoom(galpaoID), msgType, data, "")
}

// Register registra um cliente.
func (h *Hub) Register(c *Client) {
	select {
	case h.register <- c:
	case <-h.quit:
		close(c.send)
	}
}

func (h *Hub) unregisterClient(c *Client) {
	select {
	case h.unregister <- c:
	case <-h.done:
	}
}

// SetOnMessage define o callback de mensagens de chat.
func (h *Hub) SetOnMessage(handler MessageHandler) { h.onMessage = handler }

// ClientCount devolve o numero de clientes na sala.
func (h *Hub) ClientCount(room string) int {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return len(h.rooms[room])
}

// UserConnCount devolve quantas conexoes o usuario tem abertas (IOT-014).
func (h *Hub) UserConnCount(userID string) int {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return h.perUser[userID]
}

// TotalClients devolve o total de conexoes.
func (h *Hub) TotalClients() int {
	h.mu.RLock()
	defer h.mu.RUnlock()
	n := 0
	for _, c := range h.rooms {
		n += len(c)
	}
	return n
}

// RoomID devolve o ID depois do prefixo, se a sala tiver o prefixo.
func RoomID(room, prefix string) (string, bool) {
	if !strings.HasPrefix(room, prefix) {
		return "", false
	}
	return strings.TrimPrefix(room, prefix), true
}
