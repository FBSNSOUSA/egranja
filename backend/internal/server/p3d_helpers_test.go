package server

import (
	"net/http"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"
	"golang.org/x/crypto/bcrypt"
)

const atorOperador = "operadorA" // colaborador "operador" da granja A (P3-D)

// addOperador cria um usuario operador da granja A e o token dele.
func (e *env) addOperador() uuid.UUID {
	e.t.Helper()
	u := model.Usuario{Login: "operador.a@granjex.dev", Email: "operador.a@granjex.dev", Nome: "Operador A", Tipo: model.TipoProdutor, Ativo: true}
	require.NoError(e.t, u.SetPassword("Operador@Dev2026", bcrypt.MinCost))
	require.NoError(e.t, e.db.Create(&u).Error)
	require.NoError(e.t, e.db.Create(&model.GranjaColaborador{GranjaID: e.seed.GranjaA, UsuarioID: u.ID,
		Permissao: "operador", ConvidadoPor: e.seed.Usuarios[seed.Produtor1.Email]}).Error)
	tok, err := e.srv.Tokens.IssueAccess(u.ID, model.TipoProdutor)
	require.NoError(e.t, err)
	e.tokens[atorOperador] = tok
	return u.ID
}

// hoje devolve a data de ontem (AAAA-MM-DD).
func (e *env) hoje() string { return time.Now().AddDate(0, 0, -1).Format("2006-01-02") }

// expect confere o status e devolve a resposta.
func expect(t *testing.T, r resp, code int) resp {
	t.Helper()
	require.Equal(t, code, r.Code, string(r.Body))
	return r
}

func created(t *testing.T, r resp) map[string]interface{} {
	t.Helper()
	return expect(t, r, http.StatusCreated).data(t)
}
