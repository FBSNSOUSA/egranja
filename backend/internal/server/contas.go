package server

import (
	"context"
	"log/slog"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/cobranca"
	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/contas"
	"github.com/FBSNSOUSA/egranja/backend/internal/handler"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// TokenWebhookDev e o token do webhook do gateway fake quando
// ASAAS_WEBHOOK_TOKEN nao foi definido (so desenvolvimento e testes).
const TokenWebhookDev = "dev-webhook-token-granjex"

// WithGateway injeta o gateway de pagamento (testes usam cobranca.NewFake).
func WithGateway(g cobranca.Gateway) Option {
	return func(d *deps) { d.gateway = g }
}

// notificadorCobranca liga a cobranca a central de notificacoes (D42).
type notificadorCobranca struct{ n *notificacao.Service }

func (a notificadorCobranca) Notificar(ctx context.Context, ids []uuid.UUID, titulo, corpo, rota string) {
	if a.n == nil {
		return
	}
	_ = a.n.EnviarParaUsuarios(ctx, ids, notificacao.Mensagem{Tipo: notificacao.TipoSistema, Titulo: titulo, Corpo: corpo,
		Dados: map[string]interface{}{"rota": rota}})
}

// montarGateway escolhe Asaas (com chave) ou o fake (D85).
func (s *Server) montarGateway() cobranca.Gateway {
	if s.deps.gateway != nil {
		return s.deps.gateway
	}
	cc := s.cfg.Cobranca
	token := cc.WebhookToken
	if cc.AsaasAPIKey == "" {
		if token == "" && s.cfg.AppEnv != config.EnvProduction {
			token = TokenWebhookDev
		}
		if s.cfg.AppEnv == config.EnvProduction {
			s.logger.Warn("ASAAS_API_KEY vazio em producao: cobranca usa o gateway fake (nenhum pagamento real)")
		}
		return cobranca.NewFake(token)
	}
	if cobranca.EhURLProducaoAsaas(cc.AsaasURL) && s.cfg.AppEnv != config.EnvProduction {
		s.logger.Error("ASAAS_API_URL de producao recusada fora de APP_ENV=production; usando o sandbox")
		cc.AsaasURL = cobranca.AsaasSandboxURL
	}
	if token == "" {
		s.logger.Warn("ASAAS_WEBHOOK_TOKEN vazio: os webhooks do Asaas serao recusados")
	}
	return cobranca.NewAsaas(cobranca.AsaasConfig{BaseURL: cc.AsaasURL, APIKey: cc.AsaasAPIKey, WebhookToken: token, NFSeServico: cc.NFSeServico})
}

// buildCobranca cria o service de cobranca e o liga ao authz (D88).
func (s *Server) buildCobranca(az *authz.Authorizer) {
	s.cobranca = cobranca.New(s.db, cobranca.Options{
		Gateway: s.montarGateway(), Logger: s.logger, Notif: notificadorCobranca{s.Notificacoes},
		NFSe: s.cfg.Cobranca.NFSeAtiva, NFSeDescricao: s.cfg.Cobranca.NFSeDescricao,
	})
	az.ComCobranca(s.cobranca)
}

// escritaPropria bloqueia a criacao de recursos da propria conta (ex.: granja)
// quando a assinatura do usuario esta bloqueada para escrita.
func escritaPropria(az *authz.Authorizer, log *slog.Logger) gin.HandlerFunc {
	return func(c *gin.Context) {
		uid, _ := middleware.GetUserIDFromContext(c)
		if tipo, _ := middleware.GetUserTipoFromContext(c); tipo == middleware.TipoProdutor {
			if err := az.VerificarEscritaConta(c.Request.Context(), uid); err != nil {
				authz.Respond(c, err, log)
				return
			}
		}
		c.Next()
	}
}

// contasRoutes registra contas, cooperados, organizacoes e cobranca.
func (s *Server) contasRoutes(api, p, adm *gin.RouterGroup, authH *handler.AuthHandler, authSvc *service.AuthService) {
	mailer := s.deps.mailer
	if !s.deps.notifSet {
		if m := notificacao.NewSMTPMailer(notificacao.SMTPConfig{Host: s.cfg.SMTPHost, Port: s.cfg.SMTPPort,
			User: s.cfg.SMTPUser, Pass: s.cfg.SMTPPass, From: s.cfg.SMTPFrom}); m != nil {
			mailer = m
		}
	}
	opt := contas.Options{Cobranca: s.cobranca, Logger: s.logger, AppURL: s.cfg.AppPublicURL, BcryptCost: s.cfg.BcryptCost, EmailSync: s.deps.notifSync}
	if mailer != nil {
		opt.Mailer = mailer
	}
	s.contas = contas.New(s.db, opt)
	ca := &contas.API{S: s.contas, Auth: authSvc, Log: s.logger, Contato: s.cfg.PrivacyContactEmail}
	authH.WithContas(ca.PosCadastro, ca.PerfilExtra)
	ca.RotasPublicas(api, s.limiter(s.cfg.RateLimitLogin).Middleware())
	ca.Rotas(p, adm)

	cb := &cobranca.API{S: s.cobranca, Log: s.logger, OrgGestor: ca.OrgGestor,
		Dev: s.cfg.IsDevelopment() && s.cobranca.Gateway().Nome() == "fake"}
	cb.RotasPublicas(api)
	cb.Rotas(p, adm)
}

// jobsCobranca devolve o job diario do ciclo de faturas (D87).
func (s *Server) jobsCobranca() []service.Job {
	if s.cobranca == nil {
		return nil
	}
	spec := s.cfg.Cobranca.CicloCron
	if spec == "" {
		spec = "20 6 * * *"
	}
	return []service.Job{{Nome: "cobranca-ciclo", Spec: spec, Timeout: 20 * time.Minute, Run: func(ctx context.Context) error {
		n, err := s.cobranca.Ciclo(ctx)
		if n > 0 {
			s.logger.Info("faturas do ciclo geradas", slog.Int("faturas", n))
		}
		return err
	}}}
}
