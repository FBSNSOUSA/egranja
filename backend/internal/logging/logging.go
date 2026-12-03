// Package logging configura o logger estruturado (log/slog) do backend.
//
// Regras (IOT-003, LGPD-004, GO-012): nenhum token, senha ou dado pessoal
// direto vai para o log. Atributos com nomes sensiveis sao mascarados pelo
// ReplaceAttr, e o logger de requisicoes nunca grava a query string.
package logging

import (
	"io"
	"log/slog"
	"os"
	"strings"
)

// Redacted e o valor gravado no lugar de um atributo sensivel.
const Redacted = "[REDACTED]"

// sensitiveKeys sao nomes de atributo (comparacao sem caixa) sempre mascarados.
var sensitiveKeys = map[string]struct{}{
	"token": {}, "access_token": {}, "refresh_token": {}, "reset_token": {},
	"ticket": {}, "authorization": {}, "senha": {}, "password": {},
	"secret": {}, "api_key": {}, "email": {}, "telefone": {}, "cpf": {},
	"documento": {}, "payload": {}, "query": {},
}

// IsSensitiveKey informa se um atributo com esse nome deve ser mascarado.
func IsSensitiveKey(k string) bool {
	_, ok := sensitiveKeys[strings.ToLower(k)]
	return ok
}

func redact(_ []string, a slog.Attr) slog.Attr {
	if IsSensitiveKey(a.Key) {
		return slog.String(a.Key, Redacted)
	}
	return a
}

// ParseLevel converte "debug|info|warn|error" em slog.Level (padrao: info).
func ParseLevel(s string) slog.Level {
	switch strings.ToLower(s) {
	case "debug":
		return slog.LevelDebug
	case "warn", "warning":
		return slog.LevelWarn
	case "error":
		return slog.LevelError
	default:
		return slog.LevelInfo
	}
}

// New cria o logger. format: "json" (producao) ou "text" (desenvolvimento).
func New(w io.Writer, format, level string) *slog.Logger {
	if w == nil {
		w = os.Stdout
	}
	opts := &slog.HandlerOptions{Level: ParseLevel(level), ReplaceAttr: redact}
	var h slog.Handler
	if format == "text" {
		h = slog.NewTextHandler(w, opts)
	} else {
		h = slog.NewJSONHandler(w, opts)
	}
	return slog.New(h)
}

// Discard devolve um logger que descarta tudo (testes).
func Discard() *slog.Logger {
	return slog.New(slog.NewTextHandler(io.Discard, &slog.HandlerOptions{Level: slog.LevelError + 1}))
}
