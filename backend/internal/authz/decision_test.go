package authz

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

// Matriz de papeis x acoes (D11). Os testes BOLA com banco estao em internal/server.
func TestDecisionCan(t *testing.T) {
	cases := []struct {
		nome  string
		d     Decision
		read  bool
		write bool
		chat  bool
		mgmt  bool
		papel string
	}{
		{"dono", Decision{Owner: true}, true, true, true, true, "proprietario"},
		{"editor", Decision{Colaborador: PermEditor}, true, true, true, false, "editor"},
		{"visualizador", Decision{Colaborador: PermVisualizador}, true, false, false, false, "visualizador"},
		{"tecnico vinculado", Decision{TecnicoAtivo: true}, true, false, true, false, "tecnico"},
		{"tecnico e visualizador", Decision{TecnicoAtivo: true, Colaborador: PermVisualizador}, true, false, true, false, "tecnico"},
		{"tecnico e editor", Decision{TecnicoAtivo: true, Colaborador: PermEditor}, true, true, true, false, "editor"},
		{"sem vinculo", Decision{}, false, false, false, false, ""},
	}
	for _, c := range cases {
		t.Run(c.nome, func(t *testing.T) {
			assert.Equal(t, c.read, c.d.Can(Read), "read")
			assert.Equal(t, c.write, c.d.Can(Write), "write")
			assert.Equal(t, c.chat, c.d.Can(Chat), "chat")
			assert.Equal(t, c.mgmt, c.d.Can(Manage), "manage")
			assert.Equal(t, c.papel, c.d.Papel())
		})
	}
}

func TestDecisionCheck_NotFoundVersusForbidden(t *testing.T) {
	assert.ErrorIs(t, Decision{}.check(Read), ErrNotFound, "sem leitura: 404, nao confirma existencia")
	assert.ErrorIs(t, Decision{Colaborador: PermVisualizador}.check(Write), ErrForbidden)
	assert.NoError(t, Decision{Owner: true}.check(Manage))
}
