package service

import (
	"context"
	"database/sql"
	"fmt"
	"hash/fnv"
	"log/slog"
	"sync"
	"time"
	_ "time/tzdata" // fuso America/Sao_Paulo mesmo em imagem sem tzdata

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/google/uuid"
	"github.com/robfig/cron/v3"
	"gorm.io/gorm"
)

// Job e uma tarefa agendada. Outros pacotes registram os seus com Registrar
// (ex.: alertas zootecnicos do P2-A, expurgo LGPD do P2-E).
type Job struct {
	Nome    string
	Spec    string // cron de 5 campos, no fuso America/Sao_Paulo
	Timeout time.Duration
	Run     func(ctx context.Context) error
}

// SchedulerService roda os jobs com lock de lider no Postgres
// (pg_try_advisory_lock): com mais de uma replica, so uma executa cada job
// (ARQ-008, INT-008). O backend roda com 1 replica (D46), mas o lock e barato.
type SchedulerService struct {
	cron   *cron.Cron
	sqlDB  *sql.DB
	logger *slog.Logger
	jobs   []Job

	mu      sync.Mutex
	running map[string]bool
	ctx     context.Context
	cancel  context.CancelFunc
}

// LocalBR e o fuso dos agendamentos.
func LocalBR() *time.Location {
	if loc, err := time.LoadLocation("America/Sao_Paulo"); err == nil {
		return loc
	}
	return time.FixedZone("BRT", -3*60*60)
}

// NewSchedulerService cria o scheduler.
func NewSchedulerService(sqlDB *sql.DB, logger *slog.Logger) *SchedulerService {
	ctx, cancel := context.WithCancel(context.Background())
	return &SchedulerService{
		cron:    cron.New(cron.WithLocation(LocalBR())),
		sqlDB:   sqlDB,
		logger:  logger,
		running: map[string]bool{},
		ctx:     ctx,
		cancel:  cancel,
	}
}

// Registrar adiciona um job (antes ou depois de Start).
func (s *SchedulerService) Registrar(j Job) error {
	if j.Timeout <= 0 {
		j.Timeout = 5 * time.Minute
	}
	if _, err := s.cron.AddFunc(j.Spec, func() { s.Executar(j) }); err != nil {
		return fmt.Errorf("agendar %s: %w", j.Nome, err)
	}
	s.jobs = append(s.jobs, j)
	return nil
}

// Start inicia o cron.
func (s *SchedulerService) Start() {
	s.cron.Start()
	s.logger.Info("scheduler iniciado", slog.Int("jobs", len(s.jobs)))
}

// Stop para o cron e espera os jobs em andamento.
func (s *SchedulerService) Stop() {
	s.cancel()
	<-s.cron.Stop().Done()
	s.logger.Info("scheduler encerrado")
}

func lockKey(nome string) int64 {
	h := fnv.New64a()
	_, _ = h.Write([]byte("egranja-job:" + nome))
	return int64(h.Sum64() & 0x7fffffffffffffff)
}

// Executar roda o job agora (com lock de lider e sem sobreposicao).
func (s *SchedulerService) Executar(j Job) {
	s.mu.Lock()
	if s.running[j.Nome] {
		s.mu.Unlock()
		return
	}
	s.running[j.Nome] = true
	s.mu.Unlock()
	defer func() {
		s.mu.Lock()
		delete(s.running, j.Nome)
		s.mu.Unlock()
	}()

	ctx, cancel := context.WithTimeout(s.ctx, j.Timeout)
	defer cancel()
	if s.sqlDB != nil {
		conn, err := s.sqlDB.Conn(ctx)
		if err != nil {
			s.logger.Error("job sem conexao para o lock", slog.String("job", j.Nome), slog.Any("error", err))
			return
		}
		defer conn.Close()
		var ok bool
		k := lockKey(j.Nome)
		if err := conn.QueryRowContext(ctx, "SELECT pg_try_advisory_lock($1)", k).Scan(&ok); err != nil || !ok {
			return // outra replica esta rodando
		}
		defer func() { _, _ = conn.ExecContext(context.Background(), "SELECT pg_advisory_unlock($1)", k) }()
	}
	inicio := time.Now()
	defer func() {
		if r := recover(); r != nil {
			s.logger.Error("job entrou em panico", slog.String("job", j.Nome), slog.Any("panic", r))
		}
	}()
	if err := j.Run(ctx); err != nil {
		s.logger.Error("job falhou", slog.String("job", j.Nome), slog.Any("error", err))
		return
	}
	s.logger.Debug("job concluido", slog.String("job", j.Nome), slog.Duration("duracao", time.Since(inicio)))
}

// ── Job de clima (MET-004, REQ-009) ────────────────────────────────────

// ClimaNotificador entrega os alertas de clima.
type ClimaNotificador interface {
	EnviarParaGranja(ctx context.Context, granjaID uuid.UUID, m notificacao.Mensagem) error
}

// ClimaJob busca a previsao das granjas com coordenadas, guarda o historico,
// grava os alertas da especificacao e notifica cada alerta uma unica vez.
type ClimaJob struct {
	DB     *gorm.DB
	Clima  *ClimaService
	Notif  ClimaNotificador
	Logger *slog.Logger
	// DiasAlerta: quantos dias a frente geram notificacao (padrao 2: hoje e amanha).
	DiasAlerta int
	Now        func() time.Time
}

// Run executa o job.
func (j *ClimaJob) Run(ctx context.Context) error {
	if j.DiasAlerta <= 0 {
		j.DiasAlerta = 2
	}
	now := time.Now
	if j.Now != nil {
		now = j.Now
	}
	type granjaCoord struct {
		ID   uuid.UUID
		Nome string
		Lat  float64
		Lon  float64
	}
	var granjas []granjaCoord
	// Coordenada da granja; sem ela, a do primeiro galpao com GPS.
	if err := j.DB.WithContext(ctx).Raw(`
		SELECT g.id, g.nome,
		       COALESCE(g.latitude,  (SELECT gp.latitude  FROM galpaos gp WHERE gp.granja_id = g.id AND gp.latitude IS NOT NULL ORDER BY gp.created_at LIMIT 1)) AS lat,
		       COALESCE(g.longitude, (SELECT gp.longitude FROM galpaos gp WHERE gp.granja_id = g.id AND gp.longitude IS NOT NULL ORDER BY gp.created_at LIMIT 1)) AS lon
		  FROM granjas g
		 WHERE COALESCE(g.latitude, (SELECT gp.latitude FROM galpaos gp WHERE gp.granja_id = g.id AND gp.latitude IS NOT NULL LIMIT 1)) IS NOT NULL`).
		Scan(&granjas).Error; err != nil {
		return err
	}
	limite := now().In(LocalBR()).AddDate(0, 0, j.DiasAlerta).Format("2006-01-02")
	hoje := now().In(LocalBR()).Format("2006-01-02")
	var falhas int
	for _, g := range granjas {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		pc, err := j.Clima.Previsao(ctx, g.Lat, g.Lon)
		if err != nil || pc.Stale {
			falhas++ // nunca gera alerta a partir de dado velho
			continue
		}
		_ = j.Clima.SalvarPrevisao(g.ID, pc.Previsao)
		for _, a := range j.Clima.VerificarAlertasClima(pc.Previsao) {
			if a.Data < hoje || a.Data >= limite {
				continue
			}
			j.gravarENotificar(ctx, g.ID, g.Nome, a)
		}
	}
	if falhas > 0 {
		j.Logger.Warn("previsao indisponivel para algumas granjas", slog.Int("granjas", falhas))
	}
	return nil
}

func (j *ClimaJob) gravarENotificar(ctx context.Context, granjaID uuid.UUID, nome string, a AlertaClima) {
	data, err := time.Parse("2006-01-02", a.Data)
	if err != nil {
		return
	}
	valor, limite := a.Valor, a.Limite
	row := model.ClimaAlerta{ID: uuid.New(), GranjaID: granjaID, Tipo: a.Tipo, Data: data, Severidade: a.Severidade,
		Mensagem: a.Mensagem, Valor: &valor, Limite: &limite, CreatedAt: time.Now().UTC()}
	res := j.DB.WithContext(ctx).Exec(`
		INSERT INTO clima_alertas (id, granja_id, tipo, data, severidade, mensagem, valor, limite, created_at)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT (granja_id, tipo, data) DO NOTHING`,
		row.ID, row.GranjaID, row.Tipo, row.Data, row.Severidade, row.Mensagem, row.Valor, row.Limite, row.CreatedAt)
	if res.Error != nil || res.RowsAffected == 0 {
		return // ja notificado
	}
	if j.Notif == nil {
		return
	}
	prior := notificacao.PrioridadeAlta
	if a.Severidade == "alta" {
		prior = notificacao.PrioridadeCritica
	}
	err = j.Notif.EnviarParaGranja(ctx, granjaID, notificacao.Mensagem{
		Tipo: notificacao.TipoAlertaClima, Titulo: "Alerta de clima - " + nome, Corpo: a.Mensagem, Prioridade: prior,
		Dados: map[string]interface{}{"granja_id": granjaID.String(), "tipo_alerta": a.Tipo, "data": a.Data, "rota": "/clima"},
	})
	if err == nil {
		j.DB.WithContext(ctx).Model(&model.ClimaAlerta{}).Where("id = ?", row.ID).Update("notificado_em", time.Now().UTC())
	}
}
