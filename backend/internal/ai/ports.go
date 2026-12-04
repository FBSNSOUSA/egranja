package ai

import (
	"context"
	"log/slog"

	"github.com/google/uuid"
)

// FinalidadeIAExterna e a finalidade de consentimento (D60) exigida para
// enviar dados a provedores de IA externos.
const FinalidadeIAExterna = "ia_externa"

// Consentimentos e a porta para o modulo de consentimentos do P2-E (D60).
// Contrato combinado: consentimento.Tem(usuarioID, "ia_externa").
type Consentimentos interface {
	Tem(ctx context.Context, usuarioID uuid.UUID, finalidade string) (bool, error)
}

// ConsultaConsentimento adapta o consentimento.Service do P2-E (D60), que
// responde so bool e falha fechado (erro de banco = sem consentimento).
type ConsultaConsentimento struct {
	C interface {
		Tem(ctx context.Context, usuarioID uuid.UUID, tipo string) bool
	}
}

// Tem consulta o consentimento real.
func (c ConsultaConsentimento) Tem(ctx context.Context, usuarioID uuid.UUID, finalidade string) (bool, error) {
	return c.C.Tem(ctx, usuarioID, finalidade), nil
}

// ConsentimentoPresumido so serve a testes de unidade do roteador (o
// servidor sempre injeta ConsultaConsentimento com o service do P2-E).
type ConsentimentoPresumido struct{ Logger *slog.Logger }

// Tem sempre devolve true.
func (c ConsentimentoPresumido) Tem(_ context.Context, usuarioID uuid.UUID, finalidade string) (bool, error) {
	if c.Logger != nil {
		c.Logger.Debug("consentimento presumido (fake ate o P2-E)", slog.String("finalidade", finalidade))
	}
	return true, nil
}

// Notifier envia alertas operacionais aos administradores (custo estourado,
// circuito aberto, chave invalida).
type Notifier interface {
	NotificarAdmins(ctx context.Context, titulo, mensagem string)
}

// LogNotifier so registra em log (testes). Em producao o servidor usa a
// central de notificacoes (server/integracao.go, D42).
type LogNotifier struct{ Logger *slog.Logger }

// NotificarAdmins registra o alerta em log (nivel warn).
func (n LogNotifier) NotificarAdmins(_ context.Context, titulo, mensagem string) {
	if n.Logger != nil {
		n.Logger.Warn("alerta para administradores", slog.String("titulo", titulo), slog.String("mensagem", mensagem))
	}
}
