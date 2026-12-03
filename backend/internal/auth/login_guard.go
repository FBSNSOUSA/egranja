package auth

import (
	"strings"
	"sync"
	"time"
)

// LoginGuard bloqueia temporariamente um login apos N falhas seguidas dentro
// da janela, independente do IP (SEC-006: o limite por IP sozinho nao segura
// ataque distribuido contra uma conta).
type LoginGuard struct {
	mu          sync.Mutex
	maxFailures int
	window      time.Duration
	entries     map[string]*loginEntry
	now         func() time.Time
}

type loginEntry struct {
	failures    int
	first       time.Time
	lockedUntil time.Time
}

// NewLoginGuard cria o guarda. maxFailures <= 0 desliga o bloqueio.
func NewLoginGuard(maxFailures int, window time.Duration) *LoginGuard {
	return &LoginGuard{maxFailures: maxFailures, window: window, entries: map[string]*loginEntry{}, now: time.Now}
}

func key(login string) string { return strings.ToLower(strings.TrimSpace(login)) }

// Locked informa se o login esta bloqueado e por quanto tempo ainda.
func (g *LoginGuard) Locked(login string) (bool, time.Duration) {
	if g == nil || g.maxFailures <= 0 {
		return false, 0
	}
	g.mu.Lock()
	defer g.mu.Unlock()
	e, ok := g.entries[key(login)]
	if !ok {
		return false, 0
	}
	if rem := e.lockedUntil.Sub(g.now()); rem > 0 {
		return true, rem
	}
	return false, 0
}

// Failure registra uma falha de senha.
func (g *LoginGuard) Failure(login string) {
	if g == nil || g.maxFailures <= 0 {
		return
	}
	g.mu.Lock()
	defer g.mu.Unlock()
	now := g.now()
	k := key(login)
	e, ok := g.entries[k]
	if !ok || now.Sub(e.first) > g.window {
		e = &loginEntry{first: now}
		g.entries[k] = e
	}
	e.failures++
	if e.failures >= g.maxFailures {
		e.lockedUntil = now.Add(g.window)
		e.failures = 0
		e.first = now
	}
	if len(g.entries) > 10000 { // limite de memoria
		for k2, e2 := range g.entries {
			if now.Sub(e2.first) > g.window && now.After(e2.lockedUntil) {
				delete(g.entries, k2)
			}
		}
	}
}

// Success limpa o historico do login.
func (g *LoginGuard) Success(login string) {
	if g == nil {
		return
	}
	g.mu.Lock()
	defer g.mu.Unlock()
	delete(g.entries, key(login))
}
