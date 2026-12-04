package ai

import (
	"sync"
	"time"

	"github.com/google/uuid"
)

// Estados do circuit breaker.
const (
	BreakerFechado    = "fechado"
	BreakerAberto     = "aberto"
	BreakerMeioAberto = "meio_aberto"
)

// BreakerConfig parametriza o breaker de cada provedor.
type BreakerConfig struct {
	// Falhas retentaveis consecutivas que abrem o circuito.
	Falhas int
	// Tempo aberto antes de liberar 1 chamada de prova.
	Aberto time.Duration
}

// DefaultBreakerConfig: 5 falhas seguidas abrem por 30 s.
var DefaultBreakerConfig = BreakerConfig{Falhas: 5, Aberto: 30 * time.Second}

type breaker struct {
	state      string
	falhas     int
	abertoEm   time.Time
	provaUsada bool
}

// BreakerSet guarda um breaker em memoria por provedor (1 replica, D46).
// Implementacao propria e pequena em vez de sony/gobreaker: so precisamos
// do criterio de falhas consecutivas e de meia-abertura com 1 prova.
type BreakerSet struct {
	mu     sync.Mutex
	cfg    BreakerConfig
	m      map[uuid.UUID]*breaker
	now    func() time.Time
	onOpen func(id uuid.UUID)
}

// NewBreakerSet cria o conjunto. onOpen (opcional) e chamado quando um
// circuito abre (alerta ao admin).
func NewBreakerSet(cfg BreakerConfig, onOpen func(uuid.UUID)) *BreakerSet {
	if cfg.Falhas <= 0 {
		cfg = DefaultBreakerConfig
	}
	return &BreakerSet{cfg: cfg, m: map[uuid.UUID]*breaker{}, now: time.Now, onOpen: onOpen}
}

func (s *BreakerSet) get(id uuid.UUID) *breaker {
	b, ok := s.m[id]
	if !ok {
		b = &breaker{state: BreakerFechado}
		s.m[id] = b
	}
	return b
}

// Allow informa se o provedor pode receber a chamada agora.
func (s *BreakerSet) Allow(id uuid.UUID) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	b := s.get(id)
	switch b.state {
	case BreakerAberto:
		if s.now().Sub(b.abertoEm) < s.cfg.Aberto {
			return false
		}
		b.state = BreakerMeioAberto
		b.provaUsada = true
		return true
	case BreakerMeioAberto:
		if b.provaUsada {
			return false
		}
		b.provaUsada = true
		return true
	}
	return true
}

// Success fecha o circuito.
func (s *BreakerSet) Success(id uuid.UUID) {
	s.mu.Lock()
	defer s.mu.Unlock()
	b := s.get(id)
	b.state, b.falhas, b.provaUsada = BreakerFechado, 0, false
}

// Failure registra uma falha retentavel.
func (s *BreakerSet) Failure(id uuid.UUID) {
	s.mu.Lock()
	b := s.get(id)
	abriu := false
	switch b.state {
	case BreakerMeioAberto:
		b.state, b.abertoEm, b.provaUsada = BreakerAberto, s.now(), false
		abriu = true
	case BreakerFechado:
		b.falhas++
		if b.falhas >= s.cfg.Falhas {
			b.state, b.abertoEm = BreakerAberto, s.now()
			abriu = true
		}
	}
	s.mu.Unlock()
	if abriu && s.onOpen != nil {
		s.onOpen(id)
	}
}

// State devolve o estado atual (sem consumir a prova).
func (s *BreakerSet) State(id uuid.UUID) string {
	s.mu.Lock()
	defer s.mu.Unlock()
	b, ok := s.m[id]
	if !ok {
		return BreakerFechado
	}
	if b.state == BreakerAberto && s.now().Sub(b.abertoEm) >= s.cfg.Aberto {
		return BreakerMeioAberto
	}
	return b.state
}

// Reset fecha o circuito manualmente (acao do admin).
func (s *BreakerSet) Reset(id uuid.UUID) {
	s.mu.Lock()
	defer s.mu.Unlock()
	delete(s.m, id)
}
