package middleware

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/gin-gonic/gin"
	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const testSecret = "test-jwt-secret-middleware-0123456789abcdef"

func init() {
	gin.SetMode(gin.TestMode)
}

func newTM() *auth.TokenManager {
	return auth.NewTokenManager(testSecret, "egranja", "egranja-api", 30*time.Minute)
}

func setupRouter(tm *auth.TokenManager) *gin.Engine {
	r := gin.New()
	r.Use(AuthMiddleware(tm, logging.Discard()))
	r.GET("/test", func(c *gin.Context) {
		userID, _ := GetUserIDFromContext(c)
		tipo, _ := GetUserTipoFromContext(c)
		c.JSON(http.StatusOK, gin.H{"user_id": userID.String(), "tipo": tipo})
	})
	return r
}

func doGet(r *gin.Engine, authz string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodGet, "/test", nil)
	if authz != "" {
		req.Header.Set("Authorization", authz)
	}
	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)
	return w
}

func errorCode(t *testing.T, w *httptest.ResponseRecorder) string {
	t.Helper()
	var body struct {
		Error struct {
			Code string `json:"code"`
		} `json:"error"`
	}
	require.NoError(t, json.Unmarshal(w.Body.Bytes(), &body))
	return body.Error.Code
}

// sign assina claims arbitrarias com o segredo de teste (para forjar tokens).
func sign(t *testing.T, claims jwt.Claims, method jwt.SigningMethod, key interface{}) string {
	t.Helper()
	s, err := jwt.NewWithClaims(method, claims).SignedString(key)
	require.NoError(t, err)
	return s
}

func baseClaims(userID uuid.UUID, typ string, exp time.Duration) auth.Claims {
	now := time.Now()
	return auth.Claims{
		UserID: userID, Tipo: "produtor", Typ: typ,
		RegisteredClaims: jwt.RegisteredClaims{
			Issuer: "egranja", Audience: jwt.ClaimStrings{"egranja-api"},
			IssuedAt: jwt.NewNumericDate(now), ExpiresAt: jwt.NewNumericDate(now.Add(exp)),
		},
	}
}

func TestAuthMiddleware_ValidAccessToken(t *testing.T) {
	tm := newTM()
	userID := uuid.New()
	token, err := tm.IssueAccess(userID, "produtor")
	require.NoError(t, err)

	w := doGet(setupRouter(tm), "Bearer "+token)
	assert.Equal(t, http.StatusOK, w.Code)
	assert.Contains(t, w.Body.String(), userID.String())
	assert.Contains(t, w.Body.String(), "produtor")
}

func TestAuthMiddleware_NoToken(t *testing.T) {
	w := doGet(setupRouter(newTM()), "")
	assert.Equal(t, http.StatusUnauthorized, w.Code)
	assert.Equal(t, "UNAUTHORIZED", errorCode(t, w))
}

func TestAuthMiddleware_InvalidFormat(t *testing.T) {
	w := doGet(setupRouter(newTM()), "Token abc123")
	assert.Equal(t, http.StatusUnauthorized, w.Code)
}

func TestAuthMiddleware_GarbageToken(t *testing.T) {
	w := doGet(setupRouter(newTM()), "Bearer token-invalido-qualquer")
	assert.Equal(t, http.StatusUnauthorized, w.Code)
	assert.Equal(t, "TOKEN_INVALID", errorCode(t, w))
}

// SEC-028: o codigo TOKEN_EXPIRED precisa ser emitido de fato.
func TestAuthMiddleware_ExpiredTokenReturnsTokenExpired(t *testing.T) {
	tok := sign(t, baseClaims(uuid.New(), auth.TypeAccess, -time.Minute), jwt.SigningMethodHS256, []byte(testSecret))
	w := doGet(setupRouter(newTM()), "Bearer "+tok)
	assert.Equal(t, http.StatusUnauthorized, w.Code)
	assert.Equal(t, "TOKEN_EXPIRED", errorCode(t, w))
}

func TestAuthMiddleware_WrongSecret(t *testing.T) {
	tok := sign(t, baseClaims(uuid.New(), auth.TypeAccess, time.Hour), jwt.SigningMethodHS256, []byte("outra-chave-secreta-0123456789abcdef"))
	w := doGet(setupRouter(newTM()), "Bearer "+tok)
	assert.Equal(t, http.StatusUnauthorized, w.Code)
	assert.Equal(t, "TOKEN_INVALID", errorCode(t, w))
}

// SEC-004 / D12: um token com typ diferente de "access" nao serve como Bearer.
func TestAuthMiddleware_RejectsNonAccessTyp(t *testing.T) {
	for _, typ := range []string{"refresh", "", "ws"} {
		tok := sign(t, baseClaims(uuid.New(), typ, time.Hour), jwt.SigningMethodHS256, []byte(testSecret))
		w := doGet(setupRouter(newTM()), "Bearer "+tok)
		assert.Equal(t, http.StatusUnauthorized, w.Code, "typ=%q deveria ser recusado", typ)
	}
}

func TestAuthMiddleware_RejectsWrongIssuerAndAudience(t *testing.T) {
	c := baseClaims(uuid.New(), auth.TypeAccess, time.Hour)
	c.Issuer = "egranja-refresh"
	w := doGet(setupRouter(newTM()), "Bearer "+sign(t, c, jwt.SigningMethodHS256, []byte(testSecret)))
	assert.Equal(t, http.StatusUnauthorized, w.Code)

	c = baseClaims(uuid.New(), auth.TypeAccess, time.Hour)
	c.Audience = jwt.ClaimStrings{"outro-servico"}
	w = doGet(setupRouter(newTM()), "Bearer "+sign(t, c, jwt.SigningMethodHS256, []byte(testSecret)))
	assert.Equal(t, http.StatusUnauthorized, w.Code)
}

func TestAuthMiddleware_RejectsOtherAlgorithms(t *testing.T) {
	c := baseClaims(uuid.New(), auth.TypeAccess, time.Hour)
	// HS512 com o mesmo segredo: so HS256 e aceito.
	w := doGet(setupRouter(newTM()), "Bearer "+sign(t, c, jwt.SigningMethodHS512, []byte(testSecret)))
	assert.Equal(t, http.StatusUnauthorized, w.Code)
	// alg=none
	w = doGet(setupRouter(newTM()), "Bearer "+sign(t, c, jwt.SigningMethodNone, jwt.UnsafeAllowNoneSignatureType))
	assert.Equal(t, http.StatusUnauthorized, w.Code)
}

func TestRequireTipo(t *testing.T) {
	tm := newTM()
	r := gin.New()
	r.Use(AuthMiddleware(tm, logging.Discard()))
	r.GET("/admin", RequireTipo(TipoAdmin), func(c *gin.Context) { c.Status(http.StatusOK) })

	call := func(tipo string) int {
		tok, err := tm.IssueAccess(uuid.New(), tipo)
		require.NoError(t, err)
		req := httptest.NewRequest(http.MethodGet, "/admin", nil)
		req.Header.Set("Authorization", "Bearer "+tok)
		w := httptest.NewRecorder()
		r.ServeHTTP(w, req)
		return w.Code
	}

	assert.Equal(t, http.StatusOK, call(TipoAdmin))
	assert.Equal(t, http.StatusForbidden, call(TipoProdutor))
	assert.Equal(t, http.StatusForbidden, call(TipoTecnico))
}
