package middleware

import (
	"errors"
	"log/slog"
	"net/http"
	"strings"

	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

const (
	// ContextKeyUserID e a chave para o user_id no contexto do Gin.
	ContextKeyUserID = "user_id"
	// ContextKeyUserTipo e a chave para o tipo do usuario no contexto do Gin.
	ContextKeyUserTipo = "user_tipo"
	// ContextKeyTerminalGalpao e ContextKeyTerminalDevice existem so quando a
	// sessao e um token de terminal (L7).
	ContextKeyTerminalGalpao = "terminal_galpao"
	ContextKeyTerminalDevice = "terminal_device"
)

// Tipos de usuario (D10).
const (
	TipoAdmin    = "admin"
	TipoProdutor = "produtor"
	TipoTecnico  = "tecnico"
)

// AuthMiddleware valida o access token no header Authorization (Bearer).
// Refresh tokens e tokens de outro emissor/audiencia sao recusados (D12, SEC-004).
func AuthMiddleware(tm *auth.TokenManager, logger *slog.Logger) gin.HandlerFunc {
	return func(c *gin.Context) {
		authHeader := c.GetHeader("Authorization")
		if authHeader == "" {
			dto.AbortError(c, http.StatusUnauthorized, dto.CodeUnauthorized, "Token de autenticacao nao fornecido.")
			return
		}

		parts := strings.SplitN(authHeader, " ", 2)
		if len(parts) != 2 || !strings.EqualFold(parts[0], "Bearer") || strings.TrimSpace(parts[1]) == "" {
			dto.AbortError(c, http.StatusUnauthorized, dto.CodeUnauthorized, "Formato de token invalido. Use: Bearer <token>.")
			return
		}

		claims, err := tm.ParseSession(strings.TrimSpace(parts[1]))
		if err != nil {
			if errors.Is(err, auth.ErrTokenExpired) {
				dto.AbortError(c, http.StatusUnauthorized, dto.CodeTokenExpired, "Token expirado. Renove usando o refresh token.")
				return
			}
			logger.Debug("access token recusado", slog.String("motivo", err.Error()))
			dto.AbortError(c, http.StatusUnauthorized, dto.CodeTokenInvalid, "Token invalido.")
			return
		}

		c.Set(ContextKeyUserID, claims.UserID)
		c.Set(ContextKeyUserTipo, claims.Tipo)
		if claims.Typ == auth.TypeTerminal {
			c.Set(ContextKeyTerminalGalpao, *claims.GalpaoID)
			c.Set(ContextKeyTerminalDevice, *claims.DeviceID)
		}
		c.Next()
	}
}

// GetUserIDFromContext extrai o user_id do contexto do Gin.
func GetUserIDFromContext(c *gin.Context) (uuid.UUID, bool) {
	val, exists := c.Get(ContextKeyUserID)
	if !exists {
		return uuid.Nil, false
	}
	userID, ok := val.(uuid.UUID)
	return userID, ok
}

// GetUserTipoFromContext extrai o tipo do usuario do contexto do Gin.
func GetUserTipoFromContext(c *gin.Context) (string, bool) {
	val, exists := c.Get(ContextKeyUserTipo)
	if !exists {
		return "", false
	}
	tipo, ok := val.(string)
	return tipo, ok
}

// RequireTipo exige um dos tipos de usuario informados.
func RequireTipo(tipos ...string) gin.HandlerFunc {
	return func(c *gin.Context) {
		tipo, ok := GetUserTipoFromContext(c)
		if !ok {
			dto.AbortError(c, http.StatusUnauthorized, dto.CodeUnauthorized, "Usuario nao autenticado.")
			return
		}
		for _, t := range tipos {
			if tipo == t {
				c.Next()
				return
			}
		}
		dto.AbortError(c, http.StatusForbidden, dto.CodeForbidden, "Acesso nao permitido para seu tipo de usuario.")
	}
}
