package server

import (
	"context"
	"log/slog"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
	"github.com/FBSNSOUSA/egranja/backend/internal/ai/adapters"
	"github.com/FBSNSOUSA/egranja/backend/internal/handler"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"gorm.io/gorm"
)

// registrarRetencaoIA anonimiza o log de chamadas de IA (LGPD): passado o
// prazo do historico de IA, some o vinculo com usuario, lote e granja; as
// metricas de uso e custo ficam.
func (s *Server) registrarRetencaoIA() {
	if s.retencao == nil {
		return
	}
	s.retencao.Registrar(privacidade.Expurgador{
		Nome: "ai_call_log",
		Dias: func(p privacidade.Politica) int { return p.IAInteracoesDias },
		Expurgar: func(ctx context.Context, db *gorm.DB, corte time.Time) (int64, error) {
			res := db.WithContext(ctx).Exec(`UPDATE ai_call_log SET usuario_id = NULL, lote_id = NULL, granja_id = NULL
				WHERE created_at < ? AND (usuario_id IS NOT NULL OR lote_id IS NOT NULL OR granja_id IS NOT NULL)`, corte)
			return res.RowsAffected, res.Error
		},
	})
}

// buildIA monta o Registro de Provedores de IA (D40) e o assistente.
func (s *Server) buildIA(ind service.IndicadoresCalc) {
	cfg, log := s.cfg, s.logger
	box := ai.NewDevSecretBox()
	if cfg.AIMasterKey != "" {
		b, err := ai.NewSecretBox(cfg.AIMasterKey)
		if err != nil {
			log.Error("AI_MASTER_KEY invalida; usando a chave de desenvolvimento", slog.Any("error", err))
		} else {
			box = b
		}
	} else if !cfg.IsDevelopment() {
		log.Warn("AI_MASTER_KEY ausente fora de development: chaves de IA cifradas com a chave de desenvolvimento")
	}
	guard := ai.NewNetGuard(cfg.AIAllowedPrivateHosts)
	notifier := notificadorAdmins{db: s.db, notif: s.Notificacoes, tipo: notificacao.TipoIA, logger: log} // D42: custo, circuito, chave invalida
	s.aiRouter = ai.NewRouter(ai.NewStore(s.db), ai.RouterOptions{
		Registry:           adapters.Default(cfg.IsDevelopment()),
		Box:                box,
		Guard:              guard,
		Notifier:           notifier,
		Consent:            ai.ConsultaConsentimento{C: s.consentimento}, // D60: consentimento.IAExterna, falha fechado
		Logger:             log,
		LimiteDiarioPadrao: cfg.AIMaxCallsPerUserDay,
	})
	s.aiAdmin = ai.NewAdmin(s.aiRouter, guard)

	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	if err := ai.Bootstrap(ctx, s.aiRouter, ai.BootstrapOptions{
		Dev: cfg.IsDevelopment(), GeminiAPIKey: cfg.GeminiAPIKey, GeminiModel: cfg.GeminiModel,
	}, log); err != nil {
		log.Error("falha no bootstrap do registro de IA", slog.Any("error", err))
	}
	s.registrarRetencaoIA()
	s.ia = service.NewIAService(s.aiRouter, s.aiRouter.Store(), ind, s.repos.ia, log)
}

// iaRoutes registra as rotas do assistente (lote) e da administracao.
func (s *Server) iaRoutes(l, adm *gin.RouterGroup, loteR, loteC gin.HandlerFunc) {
	iaH := handler.NewIAHandler(s.ia, s.repos.ia, s.logger)
	l.POST("/ia/consultar", loteC, iaH.Consultar)
	l.POST("/ia/analisar", loteC, iaH.Analisar)
	l.GET("/ia/historico", loteR, iaH.Historico)
	l.GET("/ia/status", loteR, iaH.Status)

	h := handler.NewIAAdminHandler(s.aiAdmin, s.logger)
	g := adm.Group("/ai")
	g.GET("/adaptadores", h.Adaptadores)
	g.GET("/provedores", h.List)
	g.POST("/provedores", h.Create)
	g.POST("/provedores/testar", h.TestDraft)
	g.GET("/provedores/:id", h.Get)
	g.PUT("/provedores/:id", h.Update)
	g.PATCH("/provedores/:id/ativo", h.SetAtivo)
	g.DELETE("/provedores/:id", h.Delete)
	g.POST("/provedores/:id/testar", h.Test)
	g.POST("/provedores/:id/breaker/reset", h.ResetBreaker)
	g.GET("/ordem", h.GetOrdem)
	g.PUT("/ordem", h.SetOrdem)
	g.GET("/uso", h.Uso)
	g.GET("/auditoria", h.Auditoria)
	g.GET("/config", h.GetConfig)
	g.PUT("/config", h.SetConfig)
}
