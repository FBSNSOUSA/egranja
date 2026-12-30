package authz

import (
	"context"
	"testing"

	"github.com/google/uuid"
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
		// D82: tecnico gestor escreve; administra so antes do aceite do convite.
		{"tecnico gestor (dono ativo)", Decision{TecnicoAtivo: true, TecnicoGestao: true}, true, true, true, false, "tecnico_gestor"},
		{"tecnico gestor (dono convidado)", Decision{TecnicoAtivo: true, TecnicoGestao: true, DonoConvidado: true}, true, true, true, true, "tecnico_gestor"},
		{"tecnico leitura com dono convidado", Decision{TecnicoAtivo: true, DonoConvidado: true}, true, false, true, false, "tecnico"},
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

// Papel operador (P3-D, L3): le e registra, mas nao escreve configuracao nem le gestao.
func TestDecisionOperador(t *testing.T) {
	op := Decision{Colaborador: PermOperador}
	assert.True(t, op.Can(Read))
	assert.True(t, op.Can(Registro))
	assert.False(t, op.Can(Write))
	assert.False(t, op.Can(Chat))
	assert.False(t, op.Can(ReadGestao))
	assert.False(t, op.Can(Manage))
	assert.Equal(t, "operador", op.Papel())

	// Registro: dono e editor; visualizador e tecnico nao.
	assert.True(t, Decision{Owner: true}.Can(Registro))
	assert.True(t, Decision{Colaborador: PermEditor}.Can(Registro))
	assert.False(t, Decision{Colaborador: PermVisualizador}.Can(Registro))
	assert.False(t, Decision{TecnicoAtivo: true}.Can(Registro))
	// Gestao: tecnico e visualizador leem; operador e sem vinculo nao.
	assert.True(t, Decision{TecnicoAtivo: true}.Can(ReadGestao))
	assert.True(t, Decision{Colaborador: PermVisualizador}.Can(ReadGestao))
	assert.False(t, Decision{}.Can(ReadGestao))
	// Visita (D129): o tecnico vinculado registra mesmo com acesso "leitura";
	// editor, visualizador e operador nao.
	assert.True(t, Decision{TecnicoAtivo: true}.Can(Visita))
	assert.True(t, Decision{Owner: true}.Can(Visita))
	assert.False(t, Decision{Colaborador: PermEditor}.Can(Visita))
	assert.False(t, Decision{Colaborador: PermVisualizador}.Can(Visita))
	assert.False(t, op.Can(Visita))
}

type cobFake struct{ bloqueia bool }

func (c cobFake) VerificarEscrita(context.Context, uuid.UUID) error {
	if c.bloqueia {
		return &EscritaBloqueadaError{Situacao: "bloqueada", Mensagem: "x"}
	}
	return nil
}
func (cobFake) VerificarNovoGalpao(context.Context, uuid.UUID) error {
	return &LimiteGalpoesError{Limite: 2, EmUso: 2}
}

// D88: a cobranca bloqueia so Write e Registro, e nunca em requisicao de leitura.
func TestVerificarEscritaSoEscrita(t *testing.T) {
	a := (&Authorizer{}).ComCobranca(cobFake{bloqueia: true})
	ctx := context.Background()
	d := Decision{Owner: true}
	for _, act := range []Action{Read, ReadGestao, Chat, Manage} {
		assert.NoError(t, a.verificarEscrita(ctx, d, act), act.String())
	}
	assert.ErrorIs(t, a.verificarEscrita(ctx, d, Write), ErrEscritaBloqueada)
	assert.ErrorIs(t, a.verificarEscrita(ctx, d, Registro), ErrEscritaBloqueada)
	assert.NoError(t, a.verificarEscrita(SomenteLeitura(ctx), d, Write), "GET que pede Write continua liberado")
	assert.NoError(t, (&Authorizer{}).verificarEscrita(ctx, d, Write), "sem cobranca, libera")

	livre := (&Authorizer{}).ComCobranca(cobFake{})
	assert.ErrorIs(t, livre.VerificarNovoGalpao(ctx, uuid.New()), ErrLimiteGalpoes)
}

func TestEscopoGalpao(t *testing.T) {
	g1, g2 := uuid.New(), uuid.New()
	ctx := context.Background()
	assert.False(t, foraDoEscopo(ctx, g1), "sem escopo nada e bloqueado")
	esc := ComEscopoGalpao(ctx, g1)
	assert.False(t, foraDoEscopo(esc, g1))
	assert.True(t, foraDoEscopo(esc, g2))
}

func TestDecisionCheck_NotFoundVersusForbidden(t *testing.T) {
	assert.ErrorIs(t, Decision{}.check(Read), ErrNotFound, "sem leitura: 404, nao confirma existencia")
	assert.ErrorIs(t, Decision{Colaborador: PermVisualizador}.check(Write), ErrForbidden)
	assert.NoError(t, Decision{Owner: true}.check(Manage))
}
