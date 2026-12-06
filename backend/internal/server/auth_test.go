package server

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func (e *env) login(email, senha string) resp {
	return e.do("POST", "/api/v1/auth/login", "", map[string]string{"login": email, "senha": senha})
}

func TestLoginRefreshLogout_D12(t *testing.T) {
	e := newEnv(t)

	res := e.login("JOAO.PRODUTOR@egranja.dev", seed.Produtor1.Senha) // login sem diferenciar caixa
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	d := res.data(t)
	access, refresh1 := d["access_token"].(string), d["refresh_token"].(string)
	assert.EqualValues(t, 1800, d["expires_in"], "access de 30 min")

	assert.Equal(t, http.StatusOK, e.doBearer("GET", "/api/v1/auth/profile", access, nil).Code)
	// SEC-004: o refresh (opaco) nao serve como Bearer.
	assert.Equal(t, http.StatusUnauthorized, e.doBearer("GET", "/api/v1/auth/profile", refresh1, nil).Code)

	// Rotacao: refresh1 -> refresh2.
	res = e.do("POST", "/api/v1/auth/refresh", "", map[string]string{"refresh_token": refresh1})
	require.Equal(t, http.StatusOK, res.Code)
	refresh2 := res.data(t)["refresh_token"].(string)
	assert.NotEqual(t, refresh1, refresh2)

	// Reuso do refresh1 revoga a familia: refresh2 tambem para de valer.
	res = e.do("POST", "/api/v1/auth/refresh", "", map[string]string{"refresh_token": refresh1})
	assert.Equal(t, http.StatusUnauthorized, res.Code)
	assert.Equal(t, "INVALID_REFRESH_TOKEN", res.errCode(t))
	assert.Equal(t, http.StatusUnauthorized, e.do("POST", "/api/v1/auth/refresh", "", map[string]string{"refresh_token": refresh2}).Code)

	// Sem refresh_token: 401 (o cliente trata 400/401/403 como sessao invalida).
	assert.Equal(t, http.StatusUnauthorized, e.do("POST", "/api/v1/auth/refresh", "", map[string]string{}).Code)

	// Logout no servidor.
	res = e.login(seed.Produtor1.Email, seed.Produtor1.Senha)
	refresh3, access3 := res.data(t)["refresh_token"].(string), res.data(t)["access_token"].(string)
	assert.Equal(t, http.StatusNoContent, e.doBearer("POST", "/api/v1/auth/logout", access3, map[string]string{"refresh_token": refresh3}).Code)
	assert.Equal(t, http.StatusUnauthorized, e.do("POST", "/api/v1/auth/refresh", "", map[string]string{"refresh_token": refresh3}).Code)

	// Hash no banco, nunca o token.
	var n int64
	e.db.Model(&model.RefreshToken{}).Where("token_hash = ?", refresh3).Count(&n)
	assert.Zero(t, n)
	e.db.Model(&model.RefreshToken{}).Where("token_hash = ?", auth.HashToken(refresh3)).Count(&n)
	assert.Equal(t, int64(1), n)
}

func TestLogoutTodasAsSessoes(t *testing.T) {
	e := newEnv(t)
	r1 := e.login(seed.Produtor2.Email, seed.Produtor2.Senha).data(t)
	r2 := e.login(seed.Produtor2.Email, seed.Produtor2.Senha).data(t)
	assert.Equal(t, http.StatusNoContent, e.doBearer("POST", "/api/v1/auth/logout", r1["access_token"].(string), map[string]bool{"todas": true}).Code)
	for _, r := range []map[string]interface{}{r1, r2} {
		assert.Equal(t, http.StatusUnauthorized, e.do("POST", "/api/v1/auth/refresh", "", map[string]interface{}{"refresh_token": r["refresh_token"]}).Code)
	}
}

func TestLoginInvalidoEBloqueioPorConta(t *testing.T) {
	e := newEnv(t)
	res := e.login("ninguem@egranja.dev", "qualquer")
	assert.Equal(t, http.StatusUnauthorized, res.Code)
	assert.Equal(t, "INVALID_CREDENTIALS", res.errCode(t))

	for i := 0; i < 5; i++ {
		assert.Equal(t, http.StatusUnauthorized, e.login(seed.Produtor2.Email, "errada").Code)
	}
	res = e.login(seed.Produtor2.Email, seed.Produtor2.Senha)
	assert.Equal(t, http.StatusTooManyRequests, res.Code, "SEC-006: conta bloqueada apos 5 falhas")
	assert.Equal(t, "ACCOUNT_LOCKED", res.errCode(t))
}

// SEC-001 / D10: o cadastro publico cria sempre produtor.
func TestCadastroPublicoSoCriaProdutor(t *testing.T) {
	e := newEnv(t)
	res := e.do("POST", "/api/v1/auth/register", "", map[string]string{
		"nome": "Falso Tecnico", "email": "Falso@X.com", "telefone": "49999990000",
		"senha": "senha-forte-123", "tipo": "tecnico", "aceite_privacidade_versao": privacidade.VersaoAviso,
		"aceite_termo_uso_versao": privacidade.VersaoTermoUso,
	})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	usuario := res.data(t)["usuario"].(map[string]interface{})
	assert.Equal(t, "produtor", usuario["tipo"])

	res = e.do("POST", "/api/v1/auth/register", "", map[string]string{
		"nome": "Outro", "email": "falso@x.com", "telefone": "49999990000", "senha": "senha-forte-123", "aceite_privacidade_versao": privacidade.VersaoAviso,
		"aceite_termo_uso_versao": privacidade.VersaoTermoUso,
	})
	assert.Equal(t, http.StatusConflict, res.Code, "e-mail unico sem diferenciar caixa")

	res = e.login("falso@x.com", "senha-forte-123")
	assert.Equal(t, http.StatusOK, res.Code)
}

// SEC-015: reset com token de uso unico, guardado como hash; derruba as sessoes.
func TestEsqueciEResetDeSenha(t *testing.T) {
	e := newEnv(t)
	sessao := e.login(seed.Produtor1.Email, seed.Produtor1.Senha).data(t)

	res := e.do("POST", "/api/v1/auth/forgot-password", "", map[string]string{"email": seed.Produtor1.Email})
	require.Equal(t, http.StatusOK, res.Code)
	assert.NotContains(t, string(res.Body), "token")

	// O token so existe para quem entrega o e-mail: obtem-se pelo service.
	svc := service.NewAuthService(repository.NewUsuarioRepository(e.db), repository.NewRefreshTokenRepository(e.db),
		e.srv.Tokens, nil, e.srv.cfg, logging.Discard())
	_, token, err := svc.ForgotPassword(dto.ForgotPasswordRequest{Email: seed.Produtor1.Email})
	require.NoError(t, err)
	require.NotEmpty(t, token)

	var u model.Usuario
	require.NoError(t, e.db.First(&u, "login = ?", seed.Produtor1.Email).Error)
	assert.Equal(t, auth.HashToken(token), u.ResetTokenHash)

	assert.Equal(t, http.StatusBadRequest, e.do("POST", "/api/v1/auth/reset-password", "", map[string]string{"token": "invalido", "nova_senha": "nova-senha-123"}).Code)
	assert.Equal(t, http.StatusNoContent, e.do("POST", "/api/v1/auth/reset-password", "", map[string]string{"token": token, "nova_senha": "nova-senha-123"}).Code)
	assert.Equal(t, http.StatusBadRequest, e.do("POST", "/api/v1/auth/reset-password", "", map[string]string{"token": token, "nova_senha": "outra-senha-123"}).Code, "uso unico")

	assert.Equal(t, http.StatusUnauthorized, e.do("POST", "/api/v1/auth/refresh", "", map[string]interface{}{"refresh_token": sessao["refresh_token"]}).Code)
	assert.Equal(t, http.StatusOK, e.login(seed.Produtor1.Email, "nova-senha-123").Code)
}

// D10: CRUD de tecnicos e vinculo pelo admin.
func TestAdminTecnicosEVinculo(t *testing.T) {
	e := newEnv(t)
	assert.Equal(t, http.StatusForbidden, e.do("GET", "/api/v1/admin/tecnicos", atorA, nil).Code)
	assert.Equal(t, http.StatusForbidden, e.do("GET", "/api/v1/admin/tecnicos", atorTec, nil).Code)

	res := e.do("POST", "/api/v1/admin/tecnicos", atorAdmin, map[string]string{
		"nome": "Bruna Tecnica", "email": "bruna@egranja.dev", "telefone": "49999990009", "senha": "Bruna@Dev2026",
	})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	tecID := res.data(t)["id"].(string)
	assert.Equal(t, "tecnico", res.data(t)["tipo"])

	res = e.do("GET", "/api/v1/admin/tecnicos", atorAdmin, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.EqualValues(t, 4, res.json(t)["meta"].(map[string]interface{})["total"], "Carlos, Vera, solto e Bruna")

	login := e.login("bruna@egranja.dev", "Bruna@Dev2026").data(t)
	bruna := login["access_token"].(string)
	loteB := "/api/v1/lotes/" + s(e.seed.LoteAtivoB)
	assert.Equal(t, http.StatusNotFound, e.doBearer("GET", loteB, bruna, nil).Code, "sem vinculo")

	res = e.do("POST", "/api/v1/admin/tecnicos/"+tecID+"/produtores", atorAdmin, map[string]interface{}{"produtor_id": e.seed.Usuarios[seed.Produtor2.Email]})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	assert.Equal(t, http.StatusOK, e.doBearer("GET", loteB, bruna, nil).Code, "vinculada le o lote de B")
	assert.Equal(t, http.StatusForbidden, e.doBearer("POST", loteB+"/pesagens", bruna, map[string]string{}).Code, "tecnico nao escreve registros")

	res = e.do("GET", "/api/v1/admin/tecnicos/"+tecID+"/produtores", atorAdmin, nil)
	assert.Contains(t, string(res.Body), seed.Produtor2.Email)

	// Vincular a um nao-produtor e recusado.
	res = e.do("POST", "/api/v1/admin/tecnicos/"+tecID+"/produtores", atorAdmin, map[string]interface{}{"produtor_id": e.seed.Usuarios[seed.Admin.Email]})
	assert.Equal(t, http.StatusUnprocessableEntity, res.Code)

	assert.Equal(t, http.StatusNoContent, e.do("DELETE", "/api/v1/admin/tecnicos/"+tecID+"/produtores/"+s(e.seed.Usuarios[seed.Produtor2.Email]), atorAdmin, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.doBearer("GET", loteB, bruna, nil).Code, "desvinculada perde acesso na hora")

	// Desativar: login falha e as sessoes sao revogadas.
	assert.Equal(t, http.StatusNoContent, e.do("DELETE", "/api/v1/admin/tecnicos/"+tecID, atorAdmin, nil).Code)
	assert.Equal(t, http.StatusUnauthorized, e.login("bruna@egranja.dev", "Bruna@Dev2026").Code)
	assert.Equal(t, http.StatusUnauthorized, e.do("POST", "/api/v1/auth/refresh", "", map[string]interface{}{"refresh_token": login["refresh_token"]}).Code)

	// Produtor nao e tratado como tecnico.
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/admin/tecnicos/"+s(e.seed.Usuarios[seed.Produtor1.Email]), atorAdmin, nil).Code)
}

// Admin nao tem acesso implicito a dados de granjas (minimizacao).
func TestAdminSemAcessoADadosDeGranja(t *testing.T) {
	e := newEnv(t)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/lotes/"+s(e.seed.LoteAtivoA), atorAdmin, nil).Code)
}

func TestReadyHealthEErrosPadrao(t *testing.T) {
	e := newEnv(t)
	res := e.do("GET", "/ready", "", nil)
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	assert.Equal(t, "ready", res.data(t)["status"])
	assert.Equal(t, res.data(t)["expected_version"], res.data(t)["schema_version"])

	// Schema desatualizado -> 503.
	require.NoError(t, e.db.Exec("UPDATE schema_migrations SET version = 1").Error)
	res = e.do("GET", "/ready", "", nil)
	assert.Equal(t, http.StatusServiceUnavailable, res.Code)
	assert.Contains(t, string(res.Body), "schema_outdated")

	assert.Equal(t, http.StatusOK, e.do("GET", "/health", "", nil).Code)

	res = e.do("GET", "/api/v1/nao-existe", atorA, nil)
	assert.Equal(t, http.StatusNotFound, res.Code)
	assert.Equal(t, "NOT_FOUND", res.errCode(t))

	res = e.do("GET", "/api/v1/auth/profile", "", nil)
	assert.Equal(t, "UNAUTHORIZED", res.errCode(t))

	// SEC-024: cabecalhos de seguranca.
	req := httptest.NewRequest("GET", "/health", nil)
	w := httptest.NewRecorder()
	e.srv.Router.ServeHTTP(w, req)
	assert.Equal(t, "nosniff", w.Header().Get("X-Content-Type-Options"))
	assert.Equal(t, "DENY", w.Header().Get("X-Frame-Options"))
	assert.NotEmpty(t, w.Header().Get("X-Request-Id"))
}

// SEC-017: corpo acima do limite e recusado.
func TestLimiteDeCorpo(t *testing.T) {
	e := newEnv(t, func(c *config.Config) { c.MaxBodyBytes = 1024 })
	grande := bytes.Repeat([]byte("a"), 4096)
	res := e.do("POST", "/api/v1/auth/login", "", `{"login":"`+string(grande)+`","senha":"x"}`)
	assert.Equal(t, http.StatusRequestEntityTooLarge, res.Code)
}

// D15: limites proprios de cadastro, login e esqueci-a-senha.
func TestRateLimitDoCadastro(t *testing.T) {
	e := newEnv(t, func(c *config.Config) { c.RateLimitRegister = 2 })
	codes := []int{}
	for i := 0; i < 3; i++ {
		codes = append(codes, e.do("POST", "/api/v1/auth/register", "", map[string]string{}).Code)
	}
	assert.Equal(t, http.StatusTooManyRequests, codes[2], "%v", codes)
	assert.NotEqual(t, http.StatusTooManyRequests, e.login("x@x.com", "y").Code, "login tem limite separado")
}
