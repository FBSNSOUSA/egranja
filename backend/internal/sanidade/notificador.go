package sanidade

import (
	"context"
	"log/slog"
	"sync"

	"github.com/google/uuid"
)

// Notificacao e o que a sanidade precisa enviar: alerta de visitante (48 h) e
// lembrete de vacina.
type Notificacao struct {
	UsuarioIDs []uuid.UUID
	Tipo       string // "visitante_48h" | "lembrete_vacina"
	Titulo     string
	Mensagem   string
	GranjaID   *uuid.UUID
	LoteID     *uuid.UUID
}

// Tipos de notificacao da sanidade.
const (
	NotifVisitante48h   = "visitante_48h"
	NotifLembreteVacina = "lembrete_vacina"
)

// Notificador e a interface local minima para enviar notificacoes.
//
// TODO(integracao P2-C): implementar com o service de notificacao (central
// in-app + ntfy) e trocar o NotificadorLog em server.StartBackground/routes.
type Notificador interface {
	Notificar(ctx context.Context, n Notificacao) error
}

// NotificadorLog so registra em log. E o padrao ate a ligacao com o P2-C.
type NotificadorLog struct{ Logger *slog.Logger }

// Notificar registra a notificacao sem dado pessoal alem de ids.
func (n NotificadorLog) Notificar(_ context.Context, nt Notificacao) error {
	if n.Logger != nil {
		n.Logger.Info("notificacao de sanidade (sem entrega: aguardando P2-C)",
			slog.String("tipo", nt.Tipo), slog.Int("destinatarios", len(nt.UsuarioIDs)))
	}
	return nil
}

// NotificadorFake guarda as notificacoes para os testes.
type NotificadorFake struct {
	mu     sync.Mutex
	Enviou []Notificacao
}

// Notificar guarda a notificacao.
func (f *NotificadorFake) Notificar(_ context.Context, n Notificacao) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.Enviou = append(f.Enviou, n)
	return nil
}

// Total devolve quantas notificacoes foram enviadas.
func (f *NotificadorFake) Total() int {
	f.mu.Lock()
	defer f.mu.Unlock()
	return len(f.Enviou)
}
