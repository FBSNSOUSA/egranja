package logging

import (
	"bytes"
	"log/slog"
	"testing"

	"github.com/stretchr/testify/assert"
)

// IOT-003 / LGPD-004: atributos sensiveis nunca chegam ao log.
func TestRedacaoDeAtributosSensiveis(t *testing.T) {
	var buf bytes.Buffer
	l := New(&buf, "json", "debug")
	l.Info("teste",
		slog.String("token", "eyJhbGciOi.segredo"),
		slog.String("refresh_token", "abc"),
		slog.String("Senha", "123456"),
		slog.String("email", "joao@x.com"),
		slog.String("query", "token=eyJ"),
		slog.String("user_id", "u-1"),
	)
	out := buf.String()
	for _, vazado := range []string{"eyJhbGciOi", "abc\"", "123456", "joao@x.com", "token=eyJ"} {
		assert.NotContains(t, out, vazado)
	}
	assert.Contains(t, out, Redacted)
	assert.Contains(t, out, `"user_id":"u-1"`)
}

func TestNivelEFormato(t *testing.T) {
	var buf bytes.Buffer
	l := New(&buf, "text", "warn")
	l.Info("nao aparece")
	l.Warn("aparece")
	assert.NotContains(t, buf.String(), "nao aparece")
	assert.Contains(t, buf.String(), "aparece")
	assert.Equal(t, slog.LevelError, ParseLevel("ERROR"))
	assert.Equal(t, slog.LevelInfo, ParseLevel("qualquer"))
}
