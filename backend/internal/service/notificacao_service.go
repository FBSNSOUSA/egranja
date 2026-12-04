package service

import (
	"context"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/google/uuid"
)

// Notificador e a interface que os services consomem para notificar usuarios
// (D42). A implementacao e *notificacao.Service: grava na central in-app,
// empurra pelo WebSocket e envia push (ntfy) ou e-mail conforme as
// preferencias. O FCM foi removido (D42). Ver docs/notificacoes.md.
type Notificador interface {
	Enviar(ctx context.Context, usuarioID uuid.UUID, tipo notificacao.Tipo, titulo, corpo string, dados map[string]interface{}) (*model.Notificacao, error)
	EnviarMensagem(ctx context.Context, usuarioID uuid.UUID, m notificacao.Mensagem) (*model.Notificacao, error)
	EnviarParaGranja(ctx context.Context, granjaID uuid.UUID, m notificacao.Mensagem) error
	EnviarParaLote(ctx context.Context, loteID uuid.UUID, exceto uuid.UUID, m notificacao.Mensagem) error
}

var _ Notificador = (*notificacao.Service)(nil)
