package server

import (
	"github.com/FBSNSOUSA/egranja/backend/internal/handler"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
)

// painelRoutes registra o dashboard e o comparativo (REQ-005) e a predicao de
// peso e as anomalias do lote (REQ-007). O escopo das listagens vem de
// FindAcessiveis; as rotas do lote passam pelo authz (loteR).
func (s *Server) painelRoutes(p, l *gin.RouterGroup, ind *service.IndicadoresService, loteR gin.HandlerFunc) {
	var router service.IARouter
	if s.aiRouter != nil {
		router = s.aiRouter
	}
	painel := service.NewPainelService(s.db, s.repos.granja, ind, s.logger)
	analise := service.NewAnaliseService(ind, router, s.logger)
	h := handler.NewPainelHandler(painel, analise, s.logger)
	p.GET("/granjas/dashboard", h.Dashboard)
	p.GET("/granjas/comparativo", h.Comparativo)
	l.GET("/predicao-peso", loteR, h.PredicaoPeso)
	l.GET("/anomalias", loteR, h.Anomalias)
}
