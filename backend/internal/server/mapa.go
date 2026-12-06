package server

import (
	"log/slog"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/mapa"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
)

// mapaRoutes registra o mapa de tempo (D50, P3-A).
//
//   - /api/v1/granjas/:id/clima/mapa/{manifest,grade,aproximacao}: authz da granja (Read);
//   - /api/v1/clima/mapa/{tiles,nuvens}/...: proxy de tiles autenticado por JWT,
//     com limitador proprio (um frame tem dezenas de tiles) em vez do geral.
func (s *Server) mapaRoutes(router *gin.Engine, p *gin.RouterGroup, granjaR gin.HandlerFunc) {
	m, err := mapa.Novo(s.cfg.Mapa, s.climaProv, s.cfg.ClimaGradeTTL, s.db, s.logger)
	if err != nil {
		s.logger.Error("mapa de tempo desligado: cache invalido", slog.Any("error", err))
		return
	}
	s.mapa = m

	p.GET("/granjas/:id/clima/mapa/manifest", granjaR, m.Manifest)
	p.GET("/granjas/:id/clima/mapa/grade", granjaR, m.Grade)
	p.GET("/granjas/:id/clima/mapa/aproximacao", granjaR, m.Aproximacao)

	limite := s.cfg.Mapa.RateLimitPerMin
	if limite <= 0 {
		limite = 1200
	}
	t := router.Group("/api/v1/clima/mapa", s.limiter(limite).Middleware(), middleware.AuthMiddleware(s.Tokens, s.logger))
	t.GET("/tiles/base/:z/:x/:y", m.TileBase)
	t.GET("/nuvens/:camada/:t/:z/:x/:y", m.TileNuvens)
}

// jobsMapa devolve o job do alerta de aproximacao (chuva no raio e calor).
func (s *Server) jobsMapa() []service.Job {
	if s.mapa == nil {
		return nil
	}
	job := &mapa.AlertaJob{DB: s.db, Fonte: s.mapa.OM, Notif: s.Notificacoes, Cfg: s.mapa.ConfigAlerta(), Logger: s.logger}
	spec := s.cfg.Mapa.AlertaCron
	if spec == "" {
		spec = "*/15 * * * *"
	}
	return []service.Job{{Nome: "clima-alerta-aproximacao", Spec: spec, Timeout: 10 * time.Minute, Run: job.Run}}
}
