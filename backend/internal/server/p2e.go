package server

import (
	"context"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/consentimento"
	"github.com/FBSNSOUSA/egranja/backend/internal/periodic"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
)

// politicaRetencao monta a politica de retencao (D62, D63) a partir da config.
func politicaRetencao(cfg *config.Config) privacidade.Politica {
	return privacidade.Politica{
		IoTDias:               cfg.RetencaoIoTDias,
		MidiaChatDias:         cfg.RetencaoMidiaChatDias,
		AudioIADias:           cfg.RetencaoAudioIADias,
		VisitantesDias:        cfg.RetencaoVisitantesDias,
		IAInteracoesDias:      cfg.RetencaoIAInteracoesDias,
		WhatsAppHistoricoDias: cfg.RetencaoWhatsAppHistoricoDias,
		SyncDias:              cfg.RetencaoSyncDias,
	}
}

// Retencao devolve o executor de retencao. Outros pacotes registram passos
// extras (por exemplo, o P3-B para os audios da IA de campo).
func (s *Server) Retencao() *privacidade.Retencao { return s.retencao }

// Sanidade devolve o service de sanidade. O P2-A usa LoteEmCarencia na finalizacao.
func (s *Server) Sanidade() *sanidade.Service { return s.sanidade }

// Consentimentos devolve o service de consentimentos (Tem).
func (s *Server) Consentimentos() *consentimento.Service { return s.consentimento }

// startP2E inicia os jobs de retencao (LGPD) e de lembretes de vacina.
func (s *Server) startP2E() {
	intervalo := s.cfg.RetencaoIntervalo
	if intervalo <= 0 {
		intervalo = 24 * time.Hour
	}
	s.jobs = append(s.jobs,
		periodic.Start("retencao-lgpd", time.Minute, intervalo, s.logger, func(ctx context.Context) {
			s.retencao.Executar(ctx, time.Now())
		}),
		periodic.Start("lembretes-vacina", 2*time.Minute, time.Hour, s.logger, func(ctx context.Context) {
			if n, err := s.sanidade.EnviarLembretesVacina(ctx, time.Now()); err != nil {
				s.logger.Error("falha nos lembretes de vacina", "error", err)
			} else if n > 0 {
				s.logger.Info("lembretes de vacina enviados", "total", n)
			}
		}),
	)
}

// stopP2E para os jobs.
func (s *Server) stopP2E() {
	for _, j := range s.jobs {
		j.Stop()
	}
}
