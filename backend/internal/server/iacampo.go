package server

import (
	"context"
	"log/slog"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/handler"
	"github.com/FBSNSOUSA/egranja/backend/internal/iacampo"
	"github.com/FBSNSOUSA/egranja/backend/internal/periodic"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/gin-gonic/gin"
	"gorm.io/gorm"
)

// IA de campo (P3-B, D51): servico, worker da fila, retencao e rotas.

// WithInferencia troca o cliente do servico de inferencia (testes).
func WithInferencia(i iacampo.Inferencia) Option {
	return func(d *deps) { d.infer, d.inferSet = i, true }
}

// buildIACampo monta o servico. Sem INFERENCE_URL o backend funciona igual:
// as capturas ficam na fila e a API avisa.
func (s *Server) buildIACampo() {
	cfg := iacampo.LoadConfig()
	var infer iacampo.Inferencia
	if s.deps.inferSet {
		infer = s.deps.infer
	} else if c := iacampo.NewHTTPClient(cfg); c != nil {
		infer = c
	} else {
		s.logger.Warn("INFERENCE_URL nao configurada: IA de campo guarda as capturas, mas nao analisa (perfil inference do compose)")
	}
	s.iaCampo = iacampo.NewService(s.db, s.Midias, s.consentimento, s.Notificacoes, infer, cfg, s.logger)
	s.iaCampoCfg = cfg
	if s.ia != nil {
		s.ia.WithCampo(s.iaCampo) // resumo das medicoes estimadas no contexto do assistente
	}
	if s.retencao != nil {
		// D63: as midias (audio/foto) ja expiram pelo prazo de audio de IA
		// (expurgadorMidiasIA); aqui sai o vinculo com o usuario da captura.
		s.retencao.Registrar(privacidade.Expurgador{
			Nome: "ia_campo_capturas",
			Dias: func(p privacidade.Politica) int { return p.AudioIADias },
			Expurgar: func(ctx context.Context, db *gorm.DB, corte time.Time) (int64, error) {
				res := db.WithContext(ctx).Exec(`UPDATE ia_campo_capturas SET usuario_id = NULL
					WHERE created_at < ? AND usuario_id IS NOT NULL`, corte)
				return res.RowsAffected, res.Error
			},
		})
	}
}

// IACampo expoe o servico (testes e outros pacotes).
func (s *Server) IACampo() *iacampo.Service { return s.iaCampo }

// startIACampo inicia o worker da fila de jobs.
func (s *Server) startIACampo() {
	if s.iaCampo == nil {
		return
	}
	s.iaCampoJob = periodic.Start("ia-campo-fila", 20*time.Second, s.iaCampoCfg.Intervalo, s.logger, func(ctx context.Context) {
		if n := s.iaCampo.ExecutarFila(ctx); n > 0 {
			s.logger.Info("ia de campo: capturas analisadas", slog.Int("total", n))
		}
	})
}

func (s *Server) stopIACampo() {
	if s.iaCampoJob != nil {
		s.iaCampoJob.Stop()
	}
}

// iaCampoRoutes registra as rotas (authz por granja, galpao e lote).
func (s *Server) iaCampoRoutes(p, l *gin.RouterGroup, az *authz.Authorizer) {
	h := handler.NewIACampoHandler(s.iaCampo, s.logger)
	log := s.logger
	p.GET("/ia-campo/status", h.Status)
	p.GET("/granjas/:id/ia-campo/config", az.GranjaParam(authz.Read, log), h.GetConfig)
	p.PUT("/granjas/:id/ia-campo/config", az.GranjaParam(authz.Manage, log), h.PutConfig)
	p.GET("/galpoes/:id/ia-campo/som/tendencia", az.GalpaoParam(authz.Read, log), h.TendenciaSom)

	loteR, loteC := az.LoteParam(authz.Read, log), az.LoteParam(authz.Chat, log)
	l.GET("/ia-campo", loteR, h.Resumo)
	l.GET("/ia-campo/capturas", loteR, h.ListarCapturas)
	l.POST("/ia-campo/capturas", loteC, h.CriarCaptura)
	l.GET("/ia-campo/capturas/:cid", loteR, h.GetCaptura)
	l.POST("/ia-campo/capturas/:cid/rotulos", loteC, h.Rotular)
	l.GET("/ia-campo/rotulagem", loteC, h.FilaRotulagem)
	l.GET("/ia-campo/desempenho", loteR, h.Desempenho)
	l.GET("/ia-campo/alertas", loteR, h.Alertas)
	l.PATCH("/ia-campo/alertas/:aid", loteC, h.FeedbackAlerta)
}
