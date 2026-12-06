package authz

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"
)

// Cobranca decide se a conta do dono da granja pode escrever e criar galpoes
// (D88, D89). E implementada pelo pacote internal/cobranca e injetada com
// ComCobranca; sem ela (testes antigos, cobranca desligada) nada muda.
type Cobranca interface {
	// VerificarEscrita devolve *EscritaBloqueadaError quando a assinatura do
	// dono esta bloqueada para escrita.
	VerificarEscrita(ctx context.Context, donoID uuid.UUID) error
	// VerificarNovoGalpao devolve *LimiteGalpoesError quando o dono ja usa
	// toda a faixa de galpoes do plano.
	VerificarNovoGalpao(ctx context.Context, donoID uuid.UUID) error
}

// ErrEscritaBloqueada e o sentinela de errors.Is para o bloqueio de escrita.
var ErrEscritaBloqueada = errors.New("escrita bloqueada pela cobranca")

// ErrLimiteGalpoes e o sentinela de errors.Is para o limite do plano.
var ErrLimiteGalpoes = errors.New("limite de galpoes do plano atingido")

// EscritaBloqueadaError descreve o bloqueio (402 ESCRITA_BLOQUEADA).
type EscritaBloqueadaError struct {
	Situacao string
	Mensagem string
}

func (e *EscritaBloqueadaError) Error() string { return "escrita bloqueada: " + e.Situacao }

// Is permite errors.Is(err, ErrEscritaBloqueada).
func (e *EscritaBloqueadaError) Is(target error) bool { return target == ErrEscritaBloqueada }

// LimiteGalpoesError descreve a recusa por faixa (402 LIMITE_GALPOES).
type LimiteGalpoesError struct {
	Limite     int
	EmUso      int
	PlanoAtual string
	// Sugerido e o proximo plano que comporta mais um galpao (pode ser nil).
	Sugerido interface{}
	Mensagem string
}

func (e *LimiteGalpoesError) Error() string {
	return fmt.Sprintf("limite de galpoes: %d de %d", e.EmUso, e.Limite)
}

// Is permite errors.Is(err, ErrLimiteGalpoes).
func (e *LimiteGalpoesError) Is(target error) bool { return target == ErrLimiteGalpoes }

// ComCobranca liga a verificacao de cobranca ao autorizador.
func (a *Authorizer) ComCobranca(c Cobranca) *Authorizer {
	a.cob = c
	return a
}

type leituraKey struct{}

// SomenteLeitura marca o contexto de uma requisicao de leitura (GET/HEAD):
// rotas antigas que pedem Write num GET (ex.: listar terminais) nunca sao
// bloqueadas pela cobranca, pois leitura e exportacao sao sempre livres (D88).
func SomenteLeitura(ctx context.Context) context.Context {
	return context.WithValue(ctx, leituraKey{}, true)
}

func ehLeitura(ctx context.Context) bool {
	v, _ := ctx.Value(leituraKey{}).(bool)
	return v
}

// verificarEscrita aplica a cobranca do dono as acoes de escrita de dados.
// Chat e Manage ficam livres: conversar com o tecnico e retirar acessos
// (protecao de dados) nunca dependem de pagamento.
func (a *Authorizer) verificarEscrita(ctx context.Context, d Decision, act Action) error {
	if a.cob == nil || (act != Write && act != Registro) || ehLeitura(ctx) {
		return nil
	}
	return a.cob.VerificarEscrita(ctx, d.OwnerID)
}

// VerificarNovoGalpao aplica o limite de galpoes do plano do dono (D89) e o
// bloqueio de escrita. Sem cobranca configurada, libera.
func (a *Authorizer) VerificarNovoGalpao(ctx context.Context, donoID uuid.UUID) error {
	if a.cob == nil {
		return nil
	}
	if err := a.cob.VerificarEscrita(ctx, donoID); err != nil {
		return err
	}
	return a.cob.VerificarNovoGalpao(ctx, donoID)
}

// VerificarEscritaConta aplica o bloqueio de escrita a conta do proprio
// usuario (criar granja, por exemplo).
func (a *Authorizer) VerificarEscritaConta(ctx context.Context, donoID uuid.UUID) error {
	if a.cob == nil {
		return nil
	}
	return a.cob.VerificarEscrita(ctx, donoID)
}
