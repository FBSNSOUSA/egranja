// Package server monta o backend (repositorios, servicos, handlers e rotas).
// cmd/server so le a configuracao, abre o banco e roda o Server; os testes de
// integracao usam exatamente o mesmo roteador.
package server

import (
	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/consentimento"
	"github.com/FBSNSOUSA/egranja/backend/internal/database"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/periodic"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	ws "github.com/FBSNSOUSA/egranja/backend/internal/websocket"
	"github.com/gin-gonic/gin"
	"gorm.io/gorm"
)

// Server agrupa o roteador e os componentes com ciclo de vida.
type Server struct {
	Router *gin.Engine
	Hub    *ws.Hub
	Tokens *auth.TokenManager

	cfg      *config.Config
	db       *gorm.DB
	logger   *slog.Logger
	limiters []*middleware.RateLimiter

	repos     repos
	clima     *service.ClimaService
	ia        *service.IAService
	aiRouter  *ai.Router
	aiAdmin   *ai.Admin
	wa        *service.WhatsappService
	scheduler *service.SchedulerService
	mqtt      *service.MQTTService

	// P2-E: LGPD e sanidade
	sanidade      *sanidade.Service
	consentimento *consentimento.Service
	retencao      *privacidade.Retencao
	jobs          []*periodic.Job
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
func New(cfg *config.Config, db *gorm.DB, logger *slog.Logger) (*Server, error) {
	s := &Server{cfg: cfg, db: db, logger: logger}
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

// StartBackground inicia scheduler e MQTT (nao usados nos testes).
func (s *Server) StartBackground() {
	r := s.repos
	s.mqtt = service.NewMQTTService(s.cfg.MQTTBrokerURL, s.cfg.MQTTUsername, s.cfg.MQTTPassword, s.cfg.MQTTTopicPrefix, r.iot, s.logger)
	s.scheduler = service.NewSchedulerService(s.clima, s.ia, r.galpao, r.lote, r.granja, s.logger)
	s.scheduler.Start()
	s.startP2E()
	s.wa.Start() // P2-D: worker do outbox/webhook (so com a Cloud API ligada)
}

// StopBackground encerra, nesta ordem, o hub WS, o scheduler, o MQTT, a IA e
// os limitadores. Deve ser chamado depois de http.Server.Shutdown (GO-010).
func (s *Server) StopBackground() {
	s.stopP2E()
	s.Hub.Stop()
	if s.scheduler != nil {
		s.scheduler.Stop()
	}
	if s.mqtt != nil {
		s.mqtt.Close()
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
