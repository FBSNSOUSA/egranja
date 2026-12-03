package middleware

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/gin-gonic/gin"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func limitedRouter(t *testing.T, trusted []string) *gin.Engine {
	t.Helper()
	r := gin.New()
	require.NoError(t, r.SetTrustedProxies(trusted))
	rl := PerMinute(1)
	t.Cleanup(rl.Stop)
	r.Use(rl.Middleware())
	r.GET("/x", func(c *gin.Context) { c.Status(http.StatusOK) })
	return r
}

func hit(r *gin.Engine, remote, xff string) int {
	req := httptest.NewRequest(http.MethodGet, "/x", nil)
	req.RemoteAddr = remote
	if xff != "" {
		req.Header.Set("X-Forwarded-For", xff)
	}
	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)
	return w.Code
}

// SEC-006 / GO-021: sem proxy confiavel, trocar o X-Forwarded-For nao burla o limite.
func TestRateLimit_SpoofedXFFIgnoredWithoutTrustedProxy(t *testing.T) {
	r := limitedRouter(t, nil)
	assert.Equal(t, http.StatusOK, hit(r, "203.0.113.7:1000", "1.1.1.1"))
	assert.Equal(t, http.StatusTooManyRequests, hit(r, "203.0.113.7:1000", "2.2.2.2"))
	assert.Equal(t, http.StatusTooManyRequests, hit(r, "203.0.113.7:1000", "3.3.3.3"))
}

// D15: atras de um proxy confiavel, o IP real do cliente (XFF) e a chave.
func TestRateLimit_UsesXFFFromTrustedProxy(t *testing.T) {
	r := limitedRouter(t, []string{"10.0.0.9"})
	assert.Equal(t, http.StatusOK, hit(r, "10.0.0.9:5000", "198.51.100.1"))
	assert.Equal(t, http.StatusOK, hit(r, "10.0.0.9:5000", "198.51.100.2"))
	assert.Equal(t, http.StatusTooManyRequests, hit(r, "10.0.0.9:5000", "198.51.100.1"))
}

func TestRateLimit_RetryAfterHeader(t *testing.T) {
	r := limitedRouter(t, nil)
	hit(r, "198.51.100.9:1", "")
	req := httptest.NewRequest(http.MethodGet, "/x", nil)
	req.RemoteAddr = "198.51.100.9:1"
	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)
	assert.Equal(t, http.StatusTooManyRequests, w.Code)
	assert.NotEmpty(t, w.Header().Get("Retry-After"))
	assert.Contains(t, w.Body.String(), `"code":"RATE_LIMIT_EXCEEDED"`)
}

func TestOriginAllowed(t *testing.T) {
	allowed := []string{"https://app.egranja.com.br", "http://localhost:*"}
	assert.True(t, OriginAllowed("https://app.egranja.com.br", allowed))
	assert.True(t, OriginAllowed("http://localhost:5173", allowed))
	assert.False(t, OriginAllowed("http://localhost.evil.com", allowed))
	assert.False(t, OriginAllowed("http://localhost:80abc", allowed))
	assert.False(t, OriginAllowed("https://evil.com", allowed))
	assert.False(t, OriginAllowed("", allowed))
}

// SEC-023: allowlist, sem "*", sem credenciais e Max-Age numerico.
func TestCORS_Allowlist(t *testing.T) {
	r := gin.New()
	r.Use(CORSMiddleware([]string{"https://app.egranja.com.br"}))
	r.GET("/x", func(c *gin.Context) { c.Status(http.StatusOK) })

	req := httptest.NewRequest(http.MethodOptions, "/x", nil)
	req.Header.Set("Origin", "https://app.egranja.com.br")
	req.Header.Set("Access-Control-Request-Method", "GET")
	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)
	assert.Equal(t, http.StatusNoContent, w.Code)
	assert.Equal(t, "https://app.egranja.com.br", w.Header().Get("Access-Control-Allow-Origin"))
	assert.Equal(t, "86400", w.Header().Get("Access-Control-Max-Age"))
	assert.Empty(t, w.Header().Get("Access-Control-Allow-Credentials"))
	assert.Contains(t, w.Header().Values("Vary"), "Origin")

	req = httptest.NewRequest(http.MethodOptions, "/x", nil)
	req.Header.Set("Origin", "https://evil.com")
	req.Header.Set("Access-Control-Request-Method", "GET")
	w = httptest.NewRecorder()
	r.ServeHTTP(w, req)
	assert.Equal(t, http.StatusForbidden, w.Code)
	assert.Empty(t, w.Header().Get("Access-Control-Allow-Origin"))

	req = httptest.NewRequest(http.MethodGet, "/x", nil)
	req.Header.Set("Origin", "https://evil.com")
	w = httptest.NewRecorder()
	r.ServeHTTP(w, req)
	assert.Equal(t, http.StatusOK, w.Code, "requisicao simples segue; o navegador bloqueia pela falta do cabecalho")
	assert.Empty(t, w.Header().Get("Access-Control-Allow-Origin"))
}
