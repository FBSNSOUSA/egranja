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

// ConsentimentoPresumido e o fake ate a integracao com o P2-E: considera o
// consentimento dado e registra em log. TODO(P2-E): trocar pelo service de
// consentimentos (D60) na integracao; nada mais muda no roteador.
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

// LogNotifier so registra em log. TODO(P2-C): ligar ao service de
// notificacoes (central in-app + ntfy, D42) na integracao.
type LogNotifier struct{ Logger *slog.Logger }

// NotificarAdmins registra o alerta em log (nivel warn).
func (n LogNotifier) NotificarAdmins(_ context.Context, titulo, mensagem string) {
	if n.Logger != nil {
		n.Logger.Warn("alerta para administradores", slog.String("titulo", titulo), slog.String("mensagem", mensagem))
	}
}
