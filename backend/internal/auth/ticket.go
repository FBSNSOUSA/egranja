package auth

import (
	"sync"
	"time"

	"github.com/google/uuid"
)

// WSTicketTTL e a validade de um ticket de WebSocket (IOT-003).
const WSTicketTTL = 30 * time.Second

// Ticket identifica quem pediu a conexao WebSocket.
type Ticket struct {
	UserID uuid.UUID
	Tipo   string
	exp    time.Time
}

// TicketStore guarda tickets opacos de uso unico para o WebSocket.
//
// O cliente obtem o ticket com o access token no header (POST /ws/ticket) e
// abre o WS com ?ticket=. Assim nenhum JWT vai na URL (que acaba em logs de
// proxy), e o refresh token nunca serve para o WS (D12). Em memoria: o backend
// roda com 1 replica (D46).
type TicketStore struct {
	mu      sync.Mutex
	tickets map[string]Ticket // chave: hash do ticket
	ttl     time.Duration
	now     func() time.Time
}

// NewTicketStore cria o repositorio de tickets.
func NewTicketStore(ttl time.Duration) *TicketStore {
	if ttl <= 0 {
		ttl = WSTicketTTL
	}
	return &TicketStore{tickets: make(map[string]Ticket), ttl: ttl, now: time.Now}
}

// Issue cria um ticket para o usuario e devolve o valor opaco.
func (s *TicketStore) Issue(userID uuid.UUID, tipo string) (string, time.Duration, error) {
	raw, hash, err := NewOpaqueToken()
	if err != nil {
		return "", 0, err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.now()
	for k, t := range s.tickets { // limpeza oportunista
		if now.After(t.exp) {
			delete(s.tickets, k)
		}
	}
	s.tickets[hash] = Ticket{UserID: userID, Tipo: tipo, exp: now.Add(s.ttl)}
	return raw, s.ttl, nil
}

// Consume valida e remove o ticket (uso unico).
func (s *TicketStore) Consume(raw string) (Ticket, bool) {
	if raw == "" {
		return Ticket{}, false
	}
	h := HashToken(raw)
	s.mu.Lock()
	defer s.mu.Unlock()
	t, ok := s.tickets[h]
	if !ok {
		return Ticket{}, false
	}
	delete(s.tickets, h)
	if s.now().After(t.exp) {
		return Ticket{}, false
	}
	return t, true
}
