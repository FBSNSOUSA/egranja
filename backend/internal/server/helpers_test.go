package server

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/FBSNSOUSA/egranja/backend/internal/testutil"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"
	"golang.org/x/crypto/bcrypt"
	"gorm.io/gorm"
)

// env e o ambiente de teste: banco real com o seed de desenvolvimento e o
// roteador de producao (mesmas rotas e middlewares de cmd/server).
type env struct {
	t      *testing.T
	db     *gorm.DB
	srv    *Server
	seed   *seed.Resultado
	tokens map[string]string // por ator
}

// Atores dos testes BOLA.
const (
	atorA     = "produtorA" // dono da granja A
	atorB     = "produtorB" // dono da granja B
	atorTec   = "tecnico"   // tecnico vinculado a A
	atorTecX  = "tecnicoSemVinculo"
	atorVis   = "visualizadora" // colaboradora visualizadora da granja A
	atorAdmin = "admin"
)

func testConfig() *config.Config {
	return &config.Config{
		AppEnv:            config.EnvTest,
		JWTSecret:         "segredo-de-teste-de-integracao-0123456789",
		JWTIssuer:         "egranja",
		JWTAudience:       "egranja-api",
		JWTAccessExpiry:   30 * time.Minute,
		JWTRefreshExpiry:  30 * 24 * time.Hour,
		BcryptCost:        bcrypt.MinCost,
		MaxBodyBytes:      1 << 20,
		RateLimitGeneral:  100000,
		RateLimitLogin:    100000,
		RateLimitRegister: 100000,
		RateLimitRefresh:  100000,
		RateLimitForgot:   100000,
		LoginMaxFailures:  5,
		LoginLockout:      15 * time.Minute,
		CORSOrigins:       []string{"https://app.egranja.test"},
		LogFormat:         "json",
		// Testes nao dependem da Open-Meteo publica (cota diaria por IP).
		ClimaProvedor: "fixture",
	}
}

func newEnv(t *testing.T, mutate ...func(*config.Config)) *env {
	return newEnvWith(t, nil, mutate...)
}

// newEnvWith aceita opcoes do servidor (storage e notificacoes falsos, P2-C).
func newEnvWith(t *testing.T, opts []Option, mutate ...func(*config.Config)) *env {
	t.Helper()
	db, _ := testutil.NewDB(t)
	res, err := seed.Run(context.Background(), db, seed.Options{BcryptCost: bcrypt.MinCost})
	require.NoError(t, err)

	cfg := testConfig()
	for _, m := range mutate {
		m(cfg)
	}
	srv, err := New(cfg, db, logging.Discard(), opts...)
	require.NoError(t, err)
	t.Cleanup(srv.StopBackground)

	// Tecnico sem vinculo com ninguem.
	tx := model.Usuario{Login: "tecnico.solto@egranja.dev", Email: "tecnico.solto@egranja.dev", Nome: "Tecnico Solto", Tipo: model.TipoTecnico, Ativo: true}
	require.NoError(t, tx.SetPassword("Solto@Dev2026", bcrypt.MinCost))
	require.NoError(t, db.Create(&tx).Error)

	e := &env{t: t, db: db, srv: srv, seed: res, tokens: map[string]string{}}
	ids := map[string]struct {
		id   uuid.UUID
		tipo string
	}{
		atorA:     {res.Usuarios[seed.Produtor1.Email], model.TipoProdutor},
		atorB:     {res.Usuarios[seed.Produtor2.Email], model.TipoProdutor},
		atorTec:   {res.Usuarios[seed.Tecnico.Email], model.TipoTecnico},
		atorVis:   {res.Usuarios[seed.Visualizadora.Email], model.TipoProdutor},
		atorAdmin: {res.Usuarios[seed.Admin.Email], model.TipoAdmin},
		atorTecX:  {tx.ID, model.TipoTecnico},
	}
	for ator, u := range ids {
		tok, err := srv.Tokens.IssueAccess(u.id, u.tipo)
		require.NoError(t, err)
		e.tokens[ator] = tok
	}
	return e
}

type resp struct {
	Code int
	Body []byte
}

func (r resp) json(t *testing.T) map[string]interface{} {
	t.Helper()
	var m map[string]interface{}
	require.NoError(t, json.Unmarshal(r.Body, &m), string(r.Body))
	return m
}

func (r resp) data(t *testing.T) map[string]interface{} {
	t.Helper()
	d, _ := r.json(t)["data"].(map[string]interface{})
	return d
}

func (r resp) errCode(t *testing.T) string {
	t.Helper()
	e, _ := r.json(t)["error"].(map[string]interface{})
	code, _ := e["code"].(string)
	return code
}

// do executa a requisicao com o token do ator ("" = sem token).
func (e *env) do(method, path, ator string, body interface{}) resp {
	e.t.Helper()
	var rdr io.Reader
	if body != nil {
		switch b := body.(type) {
		case string:
			rdr = bytes.NewBufferString(b)
		default:
			raw, err := json.Marshal(b)
			require.NoError(e.t, err)
			rdr = bytes.NewReader(raw)
		}
	}
	req := httptest.NewRequest(method, path, rdr)
	req.RemoteAddr = "192.0.2.10:4000"
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if ator != "" {
		req.Header.Set("Authorization", "Bearer "+e.tokens[ator])
	}
	w := httptest.NewRecorder()
	e.srv.Router.ServeHTTP(w, req)
	return resp{Code: w.Code, Body: w.Body.Bytes()}
}

// doBearer executa com um Bearer arbitrario.
func (e *env) doBearer(method, path, bearer string, body interface{}) resp {
	e.t.Helper()
	e.tokens["__tmp"] = bearer
	return e.do(method, path, "__tmp", body)
}

func s(id uuid.UUID) string { return id.String() }
