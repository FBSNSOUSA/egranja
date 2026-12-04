package auth

import (
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestTokenTerminal(t *testing.T) {
	m := NewTokenManager("segredo-de-teste-com-mais-de-32-caracteres", "egranja", "egranja-app", 30*time.Minute)
	uid, galpao, dev := uuid.New(), uuid.New(), uuid.New()

	tok, err := m.IssueTerminal(uid, "produtor", galpao, dev, 2*time.Hour)
	require.NoError(t, err)

	// So o middleware (ParseSession) aceita; ParseAccess continua estrito.
	c, err := m.ParseSession(tok)
	require.NoError(t, err)
	assert.Equal(t, TypeTerminal, c.Typ)
	assert.Equal(t, galpao, *c.GalpaoID)
	assert.Equal(t, dev, *c.DeviceID)
	_, err = m.ParseAccess(tok)
	assert.ErrorIs(t, err, ErrTokenInvalid)

	// O access token comum segue valendo e nao carrega galpao.
	acc, err := m.IssueAccess(uid, "produtor")
	require.NoError(t, err)
	c, err = m.ParseSession(acc)
	require.NoError(t, err)
	assert.Nil(t, c.GalpaoID)

	// Expirado.
	m.now = func() time.Time { return time.Now().Add(3 * time.Hour) }
	_, err = m.ParseSession(tok)
	assert.ErrorIs(t, err, ErrTokenExpired)
}
