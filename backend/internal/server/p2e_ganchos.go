package server

import (
	"context"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"gorm.io/gorm"
)

// Ganchos do P2-E ligados as integracoes do P2-C.

// notificadorSanidade liga o sanidade.Notificador (alerta de visitante 48 h e
// lembretes de vacina) ao service de notificacao: central in-app, WebSocket,
// ntfy e e-mail conforme as preferencias do tipo "sanidade".
type notificadorSanidade struct{ n *notificacao.Service }

func (a notificadorSanidade) Notificar(ctx context.Context, nt sanidade.Notificacao) error {
	dados := map[string]interface{}{"evento": nt.Tipo}
	if nt.GranjaID != nil {
		dados["granja_id"] = nt.GranjaID.String()
		dados["rota"] = "/granjas/" + nt.GranjaID.String()
	}
	if nt.LoteID != nil {
		dados["lote_id"] = nt.LoteID.String()
		dados["rota"] = "/lotes/" + nt.LoteID.String()
	}
	return a.n.EnviarParaUsuarios(ctx, nt.UsuarioIDs, notificacao.Mensagem{
		Tipo: notificacao.TipoSanidade, Titulo: nt.Titulo, Corpo: nt.Mensagem, Dados: dados,
	})
}

var (
	_ sanidade.Notificador       = notificadorSanidade{}
	_ privacidade.MidiaRemover   = (*service.MidiaService)(nil)
	_ privacidade.MidiaDoTitular = (*service.MidiaService)(nil)
)

// expurgadorMidias registra na retencao (D63) o expurgo das midias do storage
// ligadas aos registros do lote (chat, mortalidade, checklist e foto de
// anotacao, D101), pelo prazo da midia do chat. A IA de campo (P3-B) usa o
// prazo dos audios.
func expurgadorMidias(m *service.MidiaService) privacidade.Expurgador {
	return privacidade.Expurgador{
		Nome: "midias_storage",
		Dias: func(p privacidade.Politica) int { return p.MidiaChatDias },
		Expurgar: func(ctx context.Context, _ *gorm.DB, corte time.Time) (int64, error) {
			return m.ExpurgarAntigas(ctx, []string{service.ContextoChat, service.ContextoMortalidade, service.ContextoChecklist, service.ContextoDocumento}, corte)
		},
	}
}

// expurgadorMidiasIA expurga as midias da IA de campo pelo prazo dos audios.
func expurgadorMidiasIA(m *service.MidiaService) privacidade.Expurgador {
	return privacidade.Expurgador{
		Nome: "midias_ia_campo",
		Dias: func(p privacidade.Politica) int { return p.AudioIADias },
		Expurgar: func(ctx context.Context, _ *gorm.DB, corte time.Time) (int64, error) {
			return m.ExpurgarAntigas(ctx, []string{service.ContextoIACampo}, corte)
		},
	}
}
