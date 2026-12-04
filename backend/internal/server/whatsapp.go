package server

import (
	"context"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/handler"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/FBSNSOUSA/egranja/backend/internal/whatsapp"
	"github.com/gin-gonic/gin"
	"gorm.io/gorm"
)

// registrarRetencaoWhatsapp expurga o que a Cloud API guarda (LGPD): no
// prazo do historico de WhatsApp, o texto e os parametros das mensagens
// encerradas, os eventos crus do webhook (telefones e textos) e o registro
// das mensagens recebidas.
func (s *Server) registrarRetencaoWhatsapp() {
	if s.retencao == nil {
		return
	}
	dias := func(p privacidade.Politica) int { return p.WhatsAppHistoricoDias }
	s.retencao.Registrar(privacidade.Expurgador{
		Nome: "whatsapp_outbox", Dias: dias,
		Expurgar: func(ctx context.Context, db *gorm.DB, corte time.Time) (int64, error) {
			res := db.WithContext(ctx).Exec(`UPDATE whatsapp_outbox SET texto = NULL, params = '{}'
				WHERE created_at < ? AND status NOT IN ('queued', 'retry') AND (texto IS NOT NULL OR params <> '{}')`, corte)
			return res.RowsAffected, res.Error
		},
	})
	s.retencao.Registrar(privacidade.Expurgador{
		Nome: "whatsapp_webhook", Dias: dias,
		Expurgar: func(ctx context.Context, db *gorm.DB, corte time.Time) (int64, error) {
			a := db.WithContext(ctx).Exec(`DELETE FROM whatsapp_webhook_events WHERE received_at < ? AND processed_at IS NOT NULL`, corte)
			if a.Error != nil {
				return 0, a.Error
			}
			b := db.WithContext(ctx).Exec(`DELETE FROM whatsapp_inbound_messages WHERE received_at < ?`, corte)
			return a.RowsAffected + b.RowsAffected, b.Error
		},
	})
}

// buildWhatsapp monta o WhatsApp (D43). A Cloud API so liga com
// WHATSAPP_ENABLED=true e todas as credenciais; faltando algo, loga e segue
// so com o deep link (nunca derruba o servidor).
func (s *Server) buildWhatsapp(ind service.IndicadoresCalc, pdf service.RelatorioPDF) {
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
	s.registrarRetencaoWhatsapp()
	s.wa = service.NewWhatsappService(s.repos.whatsapp, s.repos.usuario, ind, sender,
		pdf, // P2-A: PDF real do fechamento (REQ-004) no template com documento
		notificadorAdmins{db: s.db, notif: s.Notificacoes, tipo: notificacao.TipoWhatsApp, logger: log}, // D42
		service.WhatsAppConfig{
			Enabled: sender != nil, Lang: cfg.WhatsAppDefaultLang, MaxMPS: cfg.WhatsAppMaxMPS,
			AppDeepLink: cfg.WhatsAppAppDeepLink, AppSecret: cfg.WhatsAppAppSecret, VerifyToken: cfg.WhatsAppVerifyToken,
		}, log).WithConsentimento(s.consentimento). // D60: consentimento.WhatsApp
		WithAvisos(s.Notificacoes)                  // D42: aviso ao produtor no app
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
