package middleware

import (
	"net/http"
	"strconv"
	"strings"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/gin-gonic/gin"
)

const (
	corsAllowMethods  = "GET, POST, PUT, PATCH, DELETE, OPTIONS"
	corsAllowHeaders  = "Origin, Content-Type, Accept, Authorization, X-Requested-With, X-Request-Id"
	corsExposeHeaders = "Content-Length, Content-Type, X-Request-Id, Retry-After"
	corsMaxAgeSeconds = 86400
)

// OriginAllowed verifica a origem contra a allowlist (SEC-023).
// Aceita entradas exatas ("https://app.egranja.com.br") e curinga de porta
// ("http://localhost:*"), este ultimo so aceito em development pela config.
func OriginAllowed(origin string, allowed []string) bool {
	if origin == "" {
		return false
	}
	for _, a := range allowed {
		if a == origin {
			return true
		}
		if strings.HasSuffix(a, ":*") {
			prefix := strings.TrimSuffix(a, "*") // "http://localhost:"
			if strings.HasPrefix(origin, prefix) {
				port := strings.TrimPrefix(origin, prefix)
				if _, err := strconv.Atoi(port); err == nil {
					return true
				}
			}
		}
	}
	return false
}

// CORSMiddleware aplica CORS por allowlist (CORS_ALLOWED_ORIGINS). Nunca
// devolve "*" e nao envia Allow-Credentials: a autenticacao e por Bearer.
func CORSMiddleware(allowed []string) gin.HandlerFunc {
	maxAge := strconv.Itoa(corsMaxAgeSeconds)
	return func(c *gin.Context) {
		origin := c.GetHeader("Origin")
		c.Writer.Header().Add("Vary", "Origin")

		ok := OriginAllowed(origin, allowed)
		if ok {
			h := c.Writer.Header()
			h.Set("Access-Control-Allow-Origin", origin)
			h.Set("Access-Control-Allow-Methods", corsAllowMethods)
			h.Set("Access-Control-Allow-Headers", corsAllowHeaders)
			h.Set("Access-Control-Expose-Headers", corsExposeHeaders)
			h.Set("Access-Control-Max-Age", maxAge)
		}

		if c.Request.Method == http.MethodOptions && c.GetHeader("Access-Control-Request-Method") != "" {
			if !ok {
				dto.AbortError(c, http.StatusForbidden, dto.CodeForbidden, "Origem nao permitida.")
				return
			}
			c.AbortWithStatus(http.StatusNoContent)
			return
		}
		c.Next()
	}
}
