// Package server monta o backend (repositorios, servicos, handlers e rotas).
// cmd/server so le a configuracao, abre o banco e roda o Server; os testes de
// integracao usam exatamente o mesmo roteador.
package server

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	climaProvedor "github.com/FBSNSOUSA/egranja/backend/internal/clima"
	"github.com/FBSNSOUSA/egranja/backend/internal/cobranca"
	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/consentimento"
	"github.com/FBSNSOUSA/egranja/backend/internal/contas"
	"github.com/FBSNSOUSA/egranja/backend/internal/database"
	"github.com/FBSNSOUSA/egranja/backend/internal/iacampo"
	"github.com/FBSNSOUSA/egranja/backend/internal/mapa"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/FBSNSOUSA/egranja/backend/internal/operacional"
	"github.com/FBSNSOUSA/egranja/backend/internal/periodic"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/FBSNSOUSA/egranja/backend/internal/storage"
	ws "github.com/FBSNSOUSA/egranja/backend/internal/websocket"
	"github.com/gin-gonic/gin"
	"gorm.io/gorm"
)

// Server agrupa o roteador e os componentes com ciclo de vida.
type Server struct {
	Router *gin.Engine
	Hub    *ws.Hub
	Tokens *auth.TokenManager
	// Notificacoes e o service de notificacao exposto aos outros pacotes (D42).
	Notificacoes *notificacao.Service
	Midias       *service.MidiaService
	IoT          *service.IoTService

	cfg      *config.Config
	db       *gorm.DB
	logger   *slog.Logger
	limiters []*middleware.RateLimiter
	deps     deps

	repos     repos
	clima     *service.ClimaService
	climaProv climaProvedor.Provedor // provedor unico (previsao e mapa): cota e quarentena compartilhadas
	ia        *service.IAService
	aiRouter  *ai.Router
	aiAdmin   *ai.Admin
	wa        *service.WhatsappService
	scheduler *service.SchedulerService
	alertas   *service.AlertaService // P2-A, notificado pelo job da integracao
	mqtt      *service.MQTTService

	// P2-E: LGPD e sanidade
	sanidade      *sanidade.Service
	consentimento *consentimento.Service
	retencao      *privacidade.Retencao
	jobs          []*periodic.Job
	mapa          *mapa.Modulo     // P3-A (mapa.go)
	p3d           *operacional.API // P3-D (p3d.go)

	// P3-B: IA de campo (iacampo.go)
	iaCampo    *iacampo.Service
	iaCampoCfg iacampo.Config
	iaCampoJob *periodic.Job

	// Contas, cooperados, organizacoes e cobranca (contas.go)
	cobranca *cobranca.Service
	contas   *contas.Service
}

// deps sao as integracoes externas (substituiveis nos testes).
type deps struct {
	store     storage.ObjectStorage
	storeSet  bool
	pusher    notificacao.Pusher
	assinante notificacao.Assinante
	mailer    notificacao.Mailer
	notifSet  bool
	notifSync bool
	infer     iacampo.Inferencia // P3-B
	inferSet  bool
	gateway   cobranca.Gateway // contas e cobranca (contas.go)
}

// Option altera as dependencias externas do servidor.
type Option func(*deps)

// WithStorage usa o storage informado (testes usam storage.NewMemory()).
func WithStorage(s storage.ObjectStorage) Option {
	return func(d *deps) { d.store, d.storeSet = s, true }
}

// WithNotificacaoDeps usa push, assinante e e-mail informados (testes); sync
// faz a entrega no mesmo goroutine.
func WithNotificacaoDeps(p notificacao.Pusher, a notificacao.Assinante, m notificacao.Mailer, sync bool) Option {
	return func(d *deps) { d.pusher, d.assinante, d.mailer, d.notifSet, d.notifSync = p, a, m, true, sync }
}

type repos struct {
	usuario     *repository.UsuarioRepository
	refresh     *repository.RefreshTokenRepository
	lote        *repository.LoteRepository
	granja      *repository.GranjaRepository
	galpao      *repository.GalpaoRepository
	pesagem     *repository.PesagemRepository
	mortalidade *repository.MortalidadeRepository
	feed        *repository.FeedRepository
	water       *repository.WaterRepository
	ambiencia   *repository.AmbienciaRepository
	checklist   *repository.ChecklistRepository
	mensagem    *repository.MensagemRepository
	whatsapp    *repository.WhatsappRepository
	vacinacao   *repository.VacinacaoRepository
	medicamento *repository.MedicamentoRepository
	visitante   *repository.VisitanteRepository
	custo       *repository.CustoRepository
	remuneracao *repository.RemuneracaoRepository
	tipoRacao   *repository.TipoRacaoRepository
	ia          *repository.IARepository
	iot         *repository.IoTRepository
	clima       *repository.ClimaRepository
	colaborador *repository.GranjaColaboradorRepository
}

// New monta o servidor. Nao inicia tarefas de fundo (veja StartBackground).
func New(cfg *config.Config, db *gorm.DB, logger *slog.Logger, opts ...Option) (*Server, error) {
	s := &Server{cfg: cfg, db: db, logger: logger}
	for _, o := range opts {
		o(&s.deps)
	}
	s.repos = repos{
		usuario:     repository.NewUsuarioRepository(db),
		refresh:     repository.NewRefreshTokenRepository(db),
		lote:        repository.NewLoteRepository(db),
		granja:      repository.NewGranjaRepository(db),
		galpao:      repository.NewGalpaoRepository(db),
		pesagem:     repository.NewPesagemRepository(db),
		mortalidade: repository.NewMortalidadeRepository(db),
		feed:        repository.NewFeedRepository(db),
		water:       repository.NewWaterRepository(db),
		ambiencia:   repository.NewAmbienciaRepository(db),
		checklist:   repository.NewChecklistRepository(db),
		mensagem:    repository.NewMensagemRepository(db),
		whatsapp:    repository.NewWhatsappRepository(db),
		vacinacao:   repository.NewVacinacaoRepository(db),
		medicamento: repository.NewMedicamentoRepository(db),
		visitante:   repository.NewVisitanteRepository(db),
		custo:       repository.NewCustoRepository(db),
		remuneracao: repository.NewRemuneracaoRepository(db),
		tipoRacao:   repository.NewTipoRacaoRepository(db),
		ia:          repository.NewIARepository(db),
		iot:         repository.NewIoTRepository(db),
		clima:       repository.NewClimaRepository(db),
		colaborador: repository.NewGranjaColaboradorRepository(db),
	}

	s.Tokens = auth.NewTokenManager(cfg.JWTSecret, cfg.JWTIssuer, cfg.JWTAudience, cfg.JWTAccessExpiry)
	s.Hub = ws.NewHub(logger)
	go s.Hub.Run()

	s.montarIntegracoes()

	expected, err := database.ExpectedVersion()
	if err != nil {
		return nil, err
	}
	sqlDB, err := db.DB()
	if err != nil {
		return nil, err
	}

	s.Router = s.routes(sqlDB, expected)
	return s, nil
}

// montarIntegracoes cria storage, notificacoes e IoT (P2-C).
func (s *Server) montarIntegracoes() {
	cfg, log := s.cfg, s.logger

	// Storage S3 (D41). Sem configuracao, o upload responde 501 (nunca finge sucesso).
	store := s.deps.store
	if !s.deps.storeSet {
		st, err := storage.NewS3(storage.Config{
			Endpoint: cfg.StorageEndpoint, AccessKey: cfg.StorageAccessKey, SecretKey: cfg.StorageSecretKey,
			Bucket: cfg.StorageBucket, UseSSL: cfg.StorageUseSSL, PublicURL: cfg.StoragePublicURL,
		})
		switch {
		case err == nil:
			store = st
		case errors.Is(err, storage.ErrDisabled):
			log.Warn("storage S3 nao configurado (STORAGE_*): envio de midia desligado")
		default:
			log.Error("storage S3 invalido; envio de midia desligado", slog.Any("error", err))
		}
	}
	s.Midias = service.NewMidiaService(s.db, store, log)

	// Notificacoes (D42): in-app sempre; ntfy e SMTP se configurados.
	opt := notificacao.Options{Realtime: s.Hub, Logger: log, AppURL: cfg.AppPublicURL, Sync: s.deps.notifSync}
	if s.deps.notifSet {
		opt.Pusher, opt.Mailer = s.deps.pusher, s.deps.mailer
	} else {
		if cfg.NtfyURL != "" && cfg.NtfyUser != "" {
			nt := notificacao.NewNtfyClient(cfg.NtfyURL, cfg.NtfyUser, cfg.NtfyPassword)
			opt.Pusher, s.deps.assinante = nt, nt
		} else {
			log.Warn("ntfy nao configurado (NTFY_*): push desligado; a central in-app continua")
		}
		if m := notificacao.NewSMTPMailer(notificacao.SMTPConfig{Host: cfg.SMTPHost, Port: cfg.SMTPPort,
			User: cfg.SMTPUser, Pass: cfg.SMTPPass, From: cfg.SMTPFrom}); m != nil {
			opt.Mailer = m
		}
	}
	s.Notificacoes = notificacao.NewService(s.db, opt)

	s.IoT = service.NewIoTService(s.db, s.Hub, s.Notificacoes, nil, log)
}

// resetMailer entrega o e-mail de redefinicao de senha (nil sem SMTP).
func (s *Server) resetMailer() func(email, token string) {
	m := s.deps.mailer
	if !s.deps.notifSet {
		if sm := notificacao.NewSMTPMailer(notificacao.SMTPConfig{Host: s.cfg.SMTPHost, Port: s.cfg.SMTPPort,
			User: s.cfg.SMTPUser, Pass: s.cfg.SMTPPass, From: s.cfg.SMTPFrom}); sm != nil {
			m = sm
		}
	}
	if m == nil {
		s.logger.Warn("SMTP nao configurado: e-mail de redefinicao de senha desligado")
		return nil
	}
	return func(email, token string) {
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		assunto, corpo := notificacao.TextoRedefinicaoSenha(s.cfg.AppPublicURL, token)
		if err := m.EnviarEmail(ctx, email, assunto, corpo); err != nil {
			s.logger.Warn("falha ao enviar e-mail de redefinicao de senha", slog.Any("error", err))
		}
	}
}

// StartBackground inicia scheduler e MQTT (nao usados nos testes).
func (s *Server) StartBackground() {
	cfg := s.cfg
	s.mqtt = service.NewMQTTService(service.MQTTConfig{
		BrokerURL: cfg.MQTTBrokerURL, Username: cfg.MQTTUsername, Password: cfg.MQTTPassword, TopicPrefix: cfg.MQTTTopicPrefix,
	}, s.IoT, s.logger)
	if cfg.MQTTBrokerURL != "" {
		s.IoT.SetProvisioner(s.mqtt)
	}

	sqlDB, _ := s.db.DB()
	s.scheduler = service.NewSchedulerService(sqlDB, s.logger)
	for _, j := range append(append(append(s.jobsP2C(), s.jobsIntegracao()...), s.jobsMapa()...), s.jobsCobranca()...) {
		if err := s.scheduler.Registrar(j); err != nil {
			s.logger.Error("job nao agendado", slog.Any("error", err))
		}
	}
	s.scheduler.Start()
	s.startP2E()
	s.startP3D()
	s.wa.Start()     // P2-D: worker do outbox/webhook (so com a Cloud API ligada)
	s.startIACampo() // P3-B: fila da IA de campo
}

// jobsP2C devolve os jobs do P2-C (ARQ-008, MET-004, REQ-009, IOT-011, D45).
func (s *Server) jobsP2C() []service.Job {
	climaJob := &service.ClimaJob{DB: s.db, Clima: s.clima, Notif: s.Notificacoes, Logger: s.logger}
	spec := s.cfg.WeatherCronSchedule
	if spec == "" {
		spec = "0 6,18 * * *"
	}
	return []service.Job{
		{Nome: "clima-previsao-alertas", Spec: spec, Timeout: 15 * time.Minute, Run: climaJob.Run},
		{Nome: "iot-sensores-offline", Spec: "* * * * *", Timeout: 50 * time.Second, Run: func(ctx context.Context) error {
			_, err := s.IoT.VerificarOffline(ctx)
			return err
		}},
		{Nome: "iot-agregados-hora", Spec: "5 * * * *", Run: func(ctx context.Context) error { return s.IoT.AgregarHoras(ctx, 2) }},
		{Nome: "iot-particoes-retencao", Spec: "30 3 * * *", Timeout: 30 * time.Minute, Run: func(ctx context.Context) error {
			if err := s.IoT.GarantirParticoes(ctx); err != nil {
				return err
			}
			_, err := s.IoT.ExpurgarLeituras(ctx, s.cfg.IoTRetencao)
			return err
		}},
		{Nome: "midias-pendentes", Spec: "15 * * * *", Run: func(ctx context.Context) error {
			ttl := s.cfg.MidiaPendenteTTL
			if ttl <= 0 {
				ttl = 24 * time.Hour
			}
			_, err := s.Midias.LimparPendentes(ctx, ttl)
			return err
		}},
	}
}

// Scheduler expoe o scheduler para outros pacotes registrarem jobs
// (nil antes de StartBackground).
func (s *Server) Scheduler() *service.SchedulerService { return s.scheduler }

// StopBackground encerra, nesta ordem, o hub WS, o scheduler, o MQTT, as
// notificacoes pendentes, a IA e os limitadores. Deve ser chamado depois de
// http.Server.Shutdown (GO-010).
func (s *Server) StopBackground() {
	s.stopP2E()
	s.stopIACampo()
	s.Hub.Stop()
	if s.scheduler != nil {
		s.scheduler.Stop()
	}
	if s.mqtt != nil {
		s.mqtt.Close()
	}
	if s.Notificacoes != nil {
		s.Notificacoes.Close()
	}
	if s.ia != nil {
		s.ia.Close()
	}
	if s.wa != nil {
		s.wa.Stop()
	}
	for _, l := range s.limiters {
		l.Stop()
	}
}

func (s *Server) limiter(perMin int) *middleware.RateLimiter {
	l := middleware.PerMinute(perMin)
	s.limiters = append(s.limiters, l)
	return l
}
