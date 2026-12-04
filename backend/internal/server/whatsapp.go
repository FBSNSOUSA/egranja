package server

import (
	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
	"github.com/FBSNSOUSA/egranja/backend/internal/handler"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/FBSNSOUSA/egranja/backend/internal/whatsapp"
	"github.com/gin-gonic/gin"
)

// buildWhatsapp monta o WhatsApp (D43). A Cloud API so liga com
// WHATSAPP_ENABLED=true e todas as credenciais; faltando algo, loga e segue
// so com o deep link (nunca derruba o servidor).
func (s *Server) buildWhatsapp(ind service.IndicadoresCalc) {
	cfg, log := s.cfg, s.logger
	var sender service.WhatsAppSender
	if cfg.WhatsAppEnabled {
		faltando := []string{}
		for nome, v := range map[string]string{
			"WHATSAPP_PHONE_NUMBER_ID": cfg.WhatsAppPhoneNumberID, "WHATSAPP_ACCESS_TOKEN": cfg.WhatsAppAccessToken,
			"WHATSAPP_APP_SECRET": cfg.WhatsAppAppSecret, "WHATSAPP_VERIFY_TOKEN": cfg.WhatsAppVerifyToken,
		} {
			if v == "" {
				faltando = append(faltando, nome)
			}
		}
		if len(faltando) > 0 {
			log.Error("WHATSAPP_ENABLED=true sem configuracao completa; Cloud API desligada", "faltando", faltando)
		} else {
			sender = whatsapp.NewClient(whatsapp.Config{
				BaseURL: cfg.WhatsAppGraphBaseURL, Version: cfg.WhatsAppGraphVersion,
				PhoneNumberID: cfg.WhatsAppPhoneNumberID, AccessToken: cfg.WhatsAppAccessToken,
			}, nil)
			log.Info("WhatsApp Cloud API ligada", "graph_version", cfg.WhatsAppGraphVersion)
		}
	}
	s.wa = service.NewWhatsappService(s.repos.whatsapp, s.repos.usuario, ind, sender,
		nil,                         // TODO(P2-A): PDF do fechamento (REQ-004) para o template com documento
		ai.LogNotifier{Logger: log}, // TODO(P2-C): service de notificacoes (D42)
		service.WhatsAppConfig{
			Enabled: sender != nil, Lang: cfg.WhatsAppDefaultLang, MaxMPS: cfg.WhatsAppMaxMPS,
			AppDeepLink: cfg.WhatsAppAppDeepLink, AppSecret: cfg.WhatsAppAppSecret, VerifyToken: cfg.WhatsAppVerifyToken,
		}, log)
}

// whatsappRoutes registra as rotas do WhatsApp.
func (s *Server) whatsappRoutes(router *gin.Engine, p, adm, l *gin.RouterGroup, loteR, loteW gin.HandlerFunc) {
	h := handler.NewWhatsappHandler(s.wa, s.repos.whatsapp, s.logger)

	// Webhook publico: fora do JWT e do rate limit por IP; autenticado pelo
	// HMAC X-Hub-Signature-256 e pelo hub.verify_token.
	router.GET("/api/v1/webhooks/whatsapp", h.WebhookVerify)
	router.POST("/api/v1/webhooks/whatsapp", h.WebhookReceive)

	p.GET("/whatsapp/status", h.Status)
	adm.GET("/whatsapp/templates", h.Templates)

	l.GET("/whatsapp_recipients", loteR, h.ListRecipients)
	l.POST("/whatsapp_recipients", loteW, h.CreateRecipient)
	l.DELETE("/whatsapp_recipients/:rid", loteW, h.DeleteRecipient)
	l.POST("/whatsapp_recipients/:rid/convite", loteW, h.Convidar)
	l.GET("/whatsapp/previa", loteR, h.Previa)
	l.POST("/whatsapp/compartilhamentos", loteW, h.Compartilhar)
	l.POST("/whatsapp/envios", loteW, h.Enviar)
	l.GET("/whatsapp/historico", loteR, h.Historico)
}
