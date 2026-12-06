package middleware

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"log/slog"
	"net/http"
	"runtime/debug"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/gin-gonic/gin"
)

// ContextKeyRequestID guarda o identificador da requisicao.
const ContextKeyRequestID = "request_id"

// RequestID aceita um X-Request-Id curto do cliente ou gera um novo.
func RequestID() gin.HandlerFunc {
	return func(c *gin.Context) {
		id := c.GetHeader("X-Request-Id")
		if id == "" || len(id) > 64 {
			b := make([]byte, 8)
			_, _ = rand.Read(b)
			id = hex.EncodeToString(b)
		}
		c.Set(ContextKeyRequestID, id)
		c.Header("X-Request-Id", id)
		c.Next()
	}
}

// RequestLogger registra cada requisicao em log estruturado. Grava a rota
// (template, ex.: /api/v1/lotes/:id), nunca a query string nem o corpo:
// tokens de WebSocket e dados pessoais nao vao para o log (IOT-003, GO-012).
func RequestLogger(logger *slog.Logger) gin.HandlerFunc {
	return func(c *gin.Context) {
		start := time.Now()
		c.Next()

		route := c.FullPath()
		if route == "" {
			route = "(sem rota)"
		}
		status := c.Writer.Status()
		attrs := []any{
			slog.Int("status", status),
			slog.String("method", c.Request.Method),
			slog.String("route", route),
			slog.Duration("latency", time.Since(start)),
			slog.String("request_id", c.GetString(ContextKeyRequestID)),
		}
		if uid, ok := GetUserIDFromContext(c); ok {
			attrs = append(attrs, slog.String("user_id", uid.String()))
		}
		if len(c.Errors) > 0 {
			attrs = append(attrs, slog.String("errors", c.Errors.ByType(gin.ErrorTypePrivate).String()))
		}
		switch {
		case status >= 500:
			logger.Error("requisicao com erro do servidor", attrs...)
		case status >= 400:
			logger.Warn("requisicao com erro do cliente", attrs...)
		default:
			logger.Info("requisicao processada", attrs...)
		}
	}
}

// Recovery converte panics em 500 no formato padrao, com stack so no log.
func Recovery(logger *slog.Logger) gin.HandlerFunc {
	return func(c *gin.Context) {
		defer func() {
			if r := recover(); r != nil {
				if err, ok := r.(error); ok && errors.Is(err, http.ErrAbortHandler) {
					panic(r)
				}
				logger.Error("panic na requisicao",
					slog.Any("panic", r),
					slog.String("route", c.FullPath()),
					slog.String("stack", string(debug.Stack())))
				if !c.Writer.Written() {
					dto.AbortError(c, http.StatusInternalServerError, dto.CodeInternal, "Erro interno do servidor.")
				} else {
					c.Abort()
				}
			}
		}()
		c.Next()
	}
}

// SecurityHeaders adiciona cabecalhos defensivos (SEC-024).
func SecurityHeaders() gin.HandlerFunc {
	return func(c *gin.Context) {
		h := c.Writer.Header()
		h.Set("X-Content-Type-Options", "nosniff")
		h.Set("X-Frame-Options", "DENY")
		h.Set("Referrer-Policy", "no-referrer")
		h.Set("Cross-Origin-Resource-Policy", "same-site")
		h.Set("Content-Security-Policy", "default-src 'none'; frame-ancestors 'none'")
		if c.Request.TLS != nil || c.GetHeader("X-Forwarded-Proto") == "https" {
			h.Set("Strict-Transport-Security", "max-age=31536000; includeSubDomains")
		}
		c.Next()
	}
}

// BodyLimit limita o corpo das requisicoes (SEC-017). overrides define limites
// por rota (template do Gin, ex.: "/api/v1/upload").
func BodyLimit(defaultMax int64, overrides map[string]int64) gin.HandlerFunc {
	return func(c *gin.Context) {
		maxBytes := defaultMax
		if v, ok := overrides[c.FullPath()]; ok {
			maxBytes = v
		}
		if c.Request.ContentLength > maxBytes {
			dto.AbortError(c, http.StatusRequestEntityTooLarge, dto.CodePayloadTooLarge, "Corpo da requisição excede o limite permitido.")
			return
		}
		if c.Request.Body != nil {
			c.Request.Body = http.MaxBytesReader(c.Writer, c.Request.Body, maxBytes)
		}
		c.Next()
	}
}

// NotFound responde rotas inexistentes no formato padrao.
func NotFound() gin.HandlerFunc {
	return func(c *gin.Context) {
		dto.RespondError(c, http.StatusNotFound, dto.CodeNotFound, "Rota não encontrada.")
	}
}

// MethodNotAllowed responde metodos nao suportados no formato padrao.
func MethodNotAllowed() gin.HandlerFunc {
	return func(c *gin.Context) {
		dto.RespondError(c, http.StatusMethodNotAllowed, "METHOD_NOT_ALLOWED", "Método não permitido para esta rota.")
	}
}
