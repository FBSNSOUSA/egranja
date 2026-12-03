package auth

import (
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const secret = "segredo-de-teste-com-mais-de-32-bytes-0123"

func TestIssueAndParseAccess(t *testing.T) {
	tm := NewTokenManager(secret, "egranja", "egranja-api", 30*time.Minute)
	uid := uuid.New()
	tok, err := tm.IssueAccess(uid, "tecnico")
	require.NoError(t, err)

	c, err := tm.ParseAccess(tok)
	require.NoError(t, err)
	assert.Equal(t, uid, c.UserID)
	assert.Equal(t, "tecnico", c.Tipo)
	assert.Equal(t, TypeAccess, c.Typ)
	assert.NotEmpty(t, c.ID, "jti presente")
	assert.WithinDuration(t, time.Now().Add(30*time.Minute), c.ExpiresAt.Time, 5*time.Second)
}

func TestParseAccess_Expired(t *testing.T) {
	tm := NewTokenManager(secret, "egranja", "egranja-api", time.Minute)
	tm.now = func() time.Time { return time.Now().Add(-2 * time.Hour) }
	tok, err := tm.IssueAccess(uuid.New(), "produtor")
	require.NoError(t, err)

	tm.now = time.Now
	_, err = tm.ParseAccess(tok)
	assert.True(t, errors.Is(err, ErrTokenExpired))
}

func TestParseAccess_OutroEmissorOuSegredo(t *testing.T) {
	a := NewTokenManager(secret, "egranja", "egranja-api", time.Minute)
	tok, err := a.IssueAccess(uuid.New(), "produtor")
	require.NoError(t, err)

	for _, other := range []*TokenManager{
		NewTokenManager(secret, "outro", "egranja-api", time.Minute),
		NewTokenManager(secret, "egranja", "outra-api", time.Minute),
		NewTokenManager(secret+"x", "egranja", "egranja-api", time.Minute),
	} {
		_, err := other.ParseAccess(tok)
		assert.True(t, errors.Is(err, ErrTokenInvalid))
	}
}

func TestOpaqueToken(t *testing.T) {
	raw1, h1, err := NewOpaqueToken()
	require.NoError(t, err)
	raw2, h2, err := NewOpaqueToken()
	require.NoError(t, err)
	assert.NotEqual(t, raw1, raw2)
	assert.Len(t, h1, 64)
	assert.Equal(t, h1, HashToken(raw1))
	assert.NotEqual(t, h1, h2)
	assert.NotContains(t, h1, raw1)
}

func TestTicketStore_UsoUnicoEExpiracao(t *testing.T) {
	s := NewTicketStore(30 * time.Second)
	uid := uuid.New()
	raw, ttl, err := s.Issue(uid, "produtor")
	require.NoError(t, err)
	assert.Equal(t, 30*time.Second, ttl)

	got, ok := s.Consume(raw)
	require.True(t, ok)
	assert.Equal(t, uid, got.UserID)

	_, ok = s.Consume(raw)
	assert.False(t, ok, "ticket e de uso unico")

	raw2, _, _ := s.Issue(uid, "produtor")
	s.now = func() time.Time { return time.Now().Add(time.Minute) }
	_, ok = s.Consume(raw2)
	assert.False(t, ok, "ticket expirado")

	_, ok = s.Consume("")
	assert.False(t, ok)
}

func TestLoginGuard_BloqueiaAposFalhas(t *testing.T) {
	g := NewLoginGuard(3, 15*time.Minute)
	now := time.Now()
	g.now = func() time.Time { return now }

	for i := 0; i < 2; i++ {
		g.Failure("Joao@X.com")
	}
	locked, _ := g.Locked("joao@x.com")
	assert.False(t, locked)

	g.Failure(" joao@x.com ")
	locked, rem := g.Locked("JOAO@X.COM")
	assert.True(t, locked, "3a falha bloqueia, sem diferenciar caixa")
	assert.Equal(t, 15*time.Minute, rem)

	now = now.Add(16 * time.Minute)
	locked, _ = g.Locked("joao@x.com")
	assert.False(t, locked, "bloqueio expira")

	g.Failure("joao@x.com")
	g.Success("joao@x.com")
	g.Failure("joao@x.com")
	g.Failure("joao@x.com")
	locked, _ = g.Locked("joao@x.com")
	assert.False(t, locked, "sucesso zera o contador")
}

func TestLoginGuard_Desligado(t *testing.T) {
	g := NewLoginGuard(0, time.Minute)
	for i := 0; i < 10; i++ {
		g.Failure("a")
	}
	locked, _ := g.Locked("a")
	assert.False(t, locked)
}
