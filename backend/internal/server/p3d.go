package server

import (
	"context"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/FBSNSOUSA/egranja/backend/internal/operacional"
	"github.com/FBSNSOUSA/egranja/backend/internal/periodic"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// notificadorOperacional liga o operacional.Notificador a central de
// notificacoes (D42): dono, colaboradores e tecnicos da granja.
type notificadorOperacional struct{ n *notificacao.Service }

func (a notificadorOperacional) NotificarGranja(ctx context.Context, granjaID uuid.UUID, titulo, corpo, rota string) {
	dest, err := a.n.DestinatariosGranja(ctx, granjaID)
	if err != nil || len(dest) == 0 {
		return
	}
	_ = a.n.EnviarParaUsuarios(ctx, dest, notificacao.Mensagem{
		Tipo: notificacao.TipoSistema, Titulo: titulo, Corpo: corpo,
		Dados: map[string]interface{}{"granja_id": granjaID.String(), "rota": rota},
	})
}

// p3dRoutes liga o pacote P3-D (lacunas do benchmark): rotas e entidades de sync.
func (s *Server) p3dRoutes(pub, p *gin.RouterGroup, az *authz.Authorizer, sync *service.SyncService, ind *service.IndicadoresService, chat operacional.PublicadorChat) {
	api := operacional.New(s.db, az, s.logger)
	api.Tokens = s.Tokens
	api.Consent = s.consentimento
	if s.aiRouter != nil {
		api.IA = s.aiRouter
	}
	if s.Midias != nil {
		api.Midias = s.Midias
	}
	api.RotasTerminal(pub, p, s.limiter(s.cfg.RateLimitLogin).Middleware())
	api.Notif = notificadorOperacional{s.Notificacoes}
	api.Indicadores = ind
	s.p3d = api
	api.Chat = chat // D128: card da visita tecnica no chat
	operacional.RegistrarSync(sync.Register)
	api.RegistrarSyncAssistencia(sync.Register) // Onda C1: visitas e orientacoes
	api.Rotas(p, s.logger)
}

// startP3D inicia os jobs do P3-D (lembretes de pragas).
func (s *Server) startP3D() {
	if s.p3d == nil {
		return
	}
	s.jobs = append(s.jobs,
		periodic.Start("lembretes-tarefas", 4*time.Minute, 15*time.Minute, s.logger, func(ctx context.Context) {
			if _, err := s.p3d.LembretesTarefas(ctx); err != nil {
				s.logger.Error("falha nos lembretes de tarefas", "error", err)
			}
		}),
		periodic.Start("lembretes-pragas", 3*time.Minute, 6*time.Hour, s.logger, func(ctx context.Context) {
			if n, err := s.p3d.LembretesPragas(ctx); err != nil {
				s.logger.Error("falha nos lembretes de pragas", "error", err)
			} else if n > 0 {
				s.logger.Info("lembretes de pragas enviados", "galpoes", n)
			}
		}),
	)
}
