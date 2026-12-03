package handler

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/go-playground/validator/v10"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Estes testes usam o AuthHandler real (QA-002). Os casos que chegam ao banco
// (login, refresh, logout, cadastro) estao em internal/server, com Postgres.

func init() { gin.SetMode(gin.TestMode) }

type errBody struct {
	Error struct {
		Code    string                 `json:"code"`
		Message string                 `json:"message"`
		Details map[string]interface{} `json:"details"`
	} `json:"error"`
}

func authRouter() *gin.Engine {
	// O service nao e alcancado nos casos de validacao abaixo.
	h := NewAuthHandler(&service.AuthService{}, logging.Discard())
	r := gin.New()
	r.POST("/login", h.Login)
	r.POST("/register", h.Register)
	r.POST("/reset", h.ResetPassword)
	return r
}

func post(t *testing.T, r *gin.Engine, path, body string) (*httptest.ResponseRecorder, errBody) {
	t.Helper()
	req := httptest.NewRequest(http.MethodPost, path, bytes.NewBufferString(body))
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)
	var eb errBody
	_ = json.Unmarshal(w.Body.Bytes(), &eb)
	return w, eb
}

func TestLogin_CorpoInvalido(t *testing.T) {
	w, eb := post(t, authRouter(), "/login", "nao-e-json")
	assert.Equal(t, http.StatusBadRequest, w.Code)
	assert.Equal(t, "BAD_REQUEST", eb.Error.Code)
	assert.NotEmpty(t, eb.Error.Message)
	assert.NotContains(t, w.Body.String(), `"success"`, "erro segue o formato {error:{...}}")
}

func TestLogin_CamposObrigatorios(t *testing.T) {
	w, eb := post(t, authRouter(), "/login", `{}`)
	assert.Equal(t, http.StatusUnprocessableEntity, w.Code)
	assert.Equal(t, "VALIDATION_ERROR", eb.Error.Code)
	fields, ok := eb.Error.Details["fields"].(map[string]interface{})
	require.True(t, ok, "details.fields deve listar os campos")
	assert.Contains(t, fields, "Login")
	assert.Contains(t, fields, "Senha")
}

func TestRegister_SenhaCurtaRecusada(t *testing.T) {
	w, eb := post(t, authRouter(), "/register",
		`{"nome":"Fulano","email":"f@x.com","telefone":"49999990000","senha":"1234567"}`)
	assert.Equal(t, http.StatusUnprocessableEntity, w.Code)
	assert.Contains(t, eb.Error.Details["fields"], "Senha")
}

func TestResetPassword_Validacao(t *testing.T) {
	w, eb := post(t, authRouter(), "/reset", `{"token":"","nova_senha":"curta"}`)
	assert.Equal(t, http.StatusUnprocessableEntity, w.Code)
	assert.Equal(t, "VALIDATION_ERROR", eb.Error.Code)
}

func TestTranslateValidationError(t *testing.T) {
	type req struct {
		Nome  string `validate:"required"`
		Login string `validate:"min=3"`
		Texto string `validate:"max=2"`
		Tipo  string `validate:"oneof=a b"`
		Email string `validate:"email"`
		Qtd   int    `validate:"gt=0"`
	}
	err := validator.New().Struct(req{Login: "ab", Texto: "abc", Tipo: "c", Email: "x"})
	require.Error(t, err)
	msgs := map[string]string{}
	for _, fe := range err.(validator.ValidationErrors) {
		msgs[fe.Field()] = translateValidationError(fe)
	}
	assert.Equal(t, "Nome e obrigatorio.", msgs["Nome"])
	assert.Equal(t, "Login deve ter no minimo 3 caracteres.", msgs["Login"])
	assert.Equal(t, "Texto deve ter no maximo 2 caracteres.", msgs["Texto"])
	assert.Equal(t, "Tipo deve ser um dos valores: a b.", msgs["Tipo"])
	assert.Equal(t, "Email deve ser um email valido.", msgs["Email"])
	assert.Equal(t, "Qtd deve ser maior que 0.", msgs["Qtd"])
}
