package mapa

import (
	"context"
	"fmt"
	"log/slog"
	"math"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Notificador entrega o alerta aos usuarios da granja (notificacao.Service).
type Notificador interface {
	EnviarParaGranja(ctx context.Context, granjaID uuid.UUID, m notificacao.Mensagem) error
}

// JanelaDedupChuva agrupa alertas de chuva da mesma granja (um push por janela).
const JanelaDedupChuva = 3 * time.Hour

// AlertaJob avalia a aproximacao de chuva e o calor de cada granja com
// coordenadas e notifica uma unica vez por evento (dedup_key).
type AlertaJob struct {
	DB     *gorm.DB
	Fonte  FonteAproximacao
	Notif  Notificador
	Cfg    ConfigAproximacao
	Logger *slog.Logger
	Now    func() time.Time
}

// GranjaCoord e uma granja com a coordenada usada pelo mapa.
type GranjaCoord struct {
	ID       uuid.UUID
	Nome     string
	Timezone string
	Lat      float64
	Lon      float64
}

// granjasComCoordenada usa a coordenada da granja ou a do 1o galpao com GPS.
func granjasComCoordenada(ctx context.Context, db *gorm.DB) ([]GranjaCoord, error) {
	var out []GranjaCoord
	err := db.WithContext(ctx).Raw(`
		SELECT id, nome, timezone, lat, lon FROM (
		  SELECT g.id, g.nome, g.timezone,
		         COALESCE(g.latitude,  gp.latitude)  AS lat,
		         COALESCE(g.longitude, gp.longitude) AS lon
		    FROM granjas g
		    LEFT JOIN LATERAL (SELECT latitude, longitude FROM galpaos
		                        WHERE granja_id = g.id AND latitude IS NOT NULL AND longitude IS NOT NULL
		                        ORDER BY created_at LIMIT 1) gp ON true
		) x WHERE lat IS NOT NULL AND lon IS NOT NULL ORDER BY id`).Scan(&out).Error
	return out, err
}

// Run executa o job para todas as granjas.
func (j *AlertaJob) Run(ctx context.Context) error {
	granjas, err := granjasComCoordenada(ctx, j.DB)
	if err != nil {
		return err
	}
	var falhas int
	for _, g := range granjas {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if err := j.Avaliar(ctx, g); err != nil {
			falhas++
			if j.Logger != nil {
				j.Logger.Warn("alerta de aproximacao nao avaliado", slog.String("granja_id", g.ID.String()), slog.Any("error", err))
			}
		}
	}
	if falhas > 0 && j.Logger != nil {
		j.Logger.Warn("alerta de aproximacao: granjas sem dados", slog.Int("falhas", falhas))
	}
	return nil
}

// Avaliar busca os dados de uma granja, avalia e grava/notifica.
func (j *AlertaJob) Avaliar(ctx context.Context, g GranjaCoord) error {
	now := time.Now().UTC()
	if j.Now != nil {
		now = j.Now().UTC()
	}
	d, err := j.Fonte.DadosAproximacao(ctx, g.Lat, g.Lon, j.Cfg.RaioKm)
	if err != nil {
		return err // sem dado real, sem alerta (nunca inventa)
	}
	loc := model.LocationOrDefault(g.Timezone)
	if ch := AvaliarChuva(d.Tempos, d.Amostras, now, j.Cfg); ch != nil {
		r := RegistroAlerta{
			Tipo: "chuva", Severidade: "media", Mensagem: TextoChuva(ch, now, loc),
			DedupKey:    fmt.Sprintf("%s|chuva|%d", g.ID, now.Unix()/int64(JanelaDedupChuva.Seconds())),
			DistanciaKm: &ch.DistKm,
			EtaMin:      ptrInt(int(math.Round(ch.ETA.Minutes()))),
			Intensidade: &ch.IntensidadeMMh,
			Inicio:      ptrTime(now.Add(ch.ETA)),
			Expira:      now.Add(ch.ETA + time.Hour),
		}
		if !ch.JaChovendo {
			r.Direcao = ptrInt(int(ch.Azimute))
		}
		if ch.Forte {
			r.Severidade = "alta"
		}
		j.gravarENotificar(ctx, g, r)
	}
	if ca := AvaliarCalor(d.Horas, now, j.Cfg); ca != nil {
		r := RegistroAlerta{
			Tipo: "calor", Severidade: "media", Mensagem: TextoCalor(ca, now, loc),
			// Um alerta por granja por dia civil do inicio do calor.
			DedupKey:    fmt.Sprintf("%s|calor|%s", g.ID, ca.Inicio.In(loc).Format("2006-01-02")),
			Intensidade: &ca.ITUMax,
			Inicio:      ptrTime(ca.Inicio),
			Expira:      ca.Fim,
		}
		if ca.Critico {
			r.Severidade = "alta"
		}
		j.gravarENotificar(ctx, g, r)
	}
	return nil
}

// RegistroAlerta e a linha de clima_alertas_aproximacao.
type RegistroAlerta struct {
	Tipo, Severidade, Mensagem, DedupKey string
	DistanciaKm, Intensidade             *float64
	Direcao, EtaMin                      *int
	Inicio                               *time.Time
	Expira                               time.Time
}

// gravarENotificar faz upsert pela dedup_key; notifica so a primeira vez
// (ou de novo se o envio anterior falhou).
func (j *AlertaJob) gravarENotificar(ctx context.Context, g GranjaCoord, r RegistroAlerta) {
	var row struct {
		ID           uuid.UUID
		NotificadoEm *time.Time
	}
	err := j.DB.WithContext(ctx).Raw(`
		INSERT INTO clima_alertas_aproximacao
		       (granja_id, tipo, severidade, dedup_key, mensagem, distancia_km, direcao_graus, eta_min,
		        intensidade, inicio_previsto, expira_em)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
		ON CONFLICT (dedup_key) DO UPDATE SET
		       severidade = CASE WHEN EXCLUDED.severidade = 'alta' THEN 'alta' ELSE clima_alertas_aproximacao.severidade END,
		       mensagem = EXCLUDED.mensagem, distancia_km = EXCLUDED.distancia_km,
		       direcao_graus = EXCLUDED.direcao_graus, eta_min = EXCLUDED.eta_min,
		       intensidade = EXCLUDED.intensidade, inicio_previsto = EXCLUDED.inicio_previsto,
		       expira_em = GREATEST(clima_alertas_aproximacao.expira_em, EXCLUDED.expira_em),
		       atualizado_em = now()
		RETURNING id, notificado_em`,
		g.ID, r.Tipo, r.Severidade, r.DedupKey, r.Mensagem, r.DistanciaKm, r.Direcao, r.EtaMin,
		r.Intensidade, r.Inicio, r.Expira).Scan(&row).Error
	if err != nil {
		if j.Logger != nil {
			j.Logger.Error("falha ao gravar alerta de aproximacao", slog.Any("error", err))
		}
		return
	}
	if row.NotificadoEm != nil || j.Notif == nil {
		return
	}
	prior := notificacao.PrioridadeAlta
	if r.Severidade == "alta" {
		prior = notificacao.PrioridadeCritica
	}
	titulo := "Chuva se aproximando - " + g.Nome
	if r.Tipo == "calor" {
		titulo = "Calor previsto - " + g.Nome
	}
	err = j.Notif.EnviarParaGranja(ctx, g.ID, notificacao.Mensagem{
		Tipo: notificacao.TipoAlertaClima, Titulo: titulo, Corpo: r.Mensagem, Prioridade: prior,
		Dados: map[string]interface{}{"granja_id": g.ID.String(), "tipo_alerta": "aproximacao_" + r.Tipo,
			"alerta_id": row.ID.String(), "rota": "/clima/mapa?granjaId=" + g.ID.String()},
	})
	if err == nil {
		j.DB.WithContext(ctx).Exec(`UPDATE clima_alertas_aproximacao SET notificado_em = now() WHERE id = ?`, row.ID)
	}
}

// TextoChuva monta a mensagem pt-BR do alerta de chuva.
func TextoChuva(a *AlertaChuva, now time.Time, loc *time.Location) string {
	intens := "Chuva"
	if a.Forte {
		intens = "Chuva forte"
	}
	if a.JaChovendo {
		return fmt.Sprintf("%s prevista sobre a granja agora (%s mm/h). Verifique cortinas e calhas.", intens, decimalBR(a.IntensidadeMMh))
	}
	chegada := now.Add(a.ETA).In(loc).Format("15:04")
	if a.DistKm == 0 {
		return fmt.Sprintf("%s prevista sobre a granja em ~%d min (por volta das %s). Verifique cortinas e calhas.",
			intens, int(math.Round(a.ETA.Minutes())), chegada)
	}
	return fmt.Sprintf("%s a ~%d km a %s, chegada estimada em ~%d min (por volta das %s). Verifique cortinas e calhas.",
		intens, int(math.Round(a.DistKm)), Cardinal(a.Azimute), int(math.Round(a.ETA.Minutes())), chegada)
}

// TextoCalor monta a mensagem pt-BR do alerta de calor.
func TextoCalor(a *AlertaCalor, now time.Time, loc *time.Location) string {
	nivel := "Calor"
	if a.Critico {
		nivel = "Calor critico"
	}
	quando := a.Inicio.In(loc).Format("15:04")
	if a.Inicio.In(loc).YearDay() != now.In(loc).YearDay() {
		quando = "amanha as " + quando
	} else {
		quando = "hoje a partir das " + quando
	}
	return fmt.Sprintf("%s previsto %s: ITU ate %s e temperatura ate %s °C. Prepare ventilacao, nebulizacao e agua fresca.",
		nivel, quando, decimalBR(a.ITUMax), decimalBR(a.TempMax))
}

func decimalBR(v float64) string {
	s := fmt.Sprintf("%.1f", v)
	out := []byte(s)
	for i := range out {
		if out[i] == '.' {
			out[i] = ','
		}
	}
	return string(out)
}

func ptrInt(v int) *int              { return &v }
func ptrTime(t time.Time) *time.Time { return &t }

// AlertaAtivo e um alerta de aproximacao vigente (GET .../aproximacao).
type AlertaAtivo struct {
	ID             uuid.UUID  `json:"id"`
	Tipo           string     `json:"tipo"`
	Severidade     string     `json:"severidade"`
	Mensagem       string     `json:"mensagem"`
	DistanciaKm    *float64   `json:"distancia_km,omitempty"`
	DirecaoGraus   *int       `json:"direcao_graus,omitempty"`
	EtaMin         *int       `json:"eta_min,omitempty"`
	Intensidade    *float64   `json:"intensidade,omitempty"`
	InicioPrevisto *time.Time `json:"inicio_previsto,omitempty"`
	ExpiraEm       time.Time  `json:"expira_em"`
	DetectadoEm    time.Time  `json:"detectado_em"`
	AtualizadoEm   time.Time  `json:"atualizado_em"`
}

// AlertasAtivos lista os alertas nao expirados da granja.
func AlertasAtivos(ctx context.Context, db *gorm.DB, granjaID uuid.UUID, now time.Time) ([]AlertaAtivo, error) {
	out := []AlertaAtivo{}
	err := db.WithContext(ctx).Raw(`
		SELECT id, tipo, severidade, mensagem, distancia_km::float8 AS distancia_km, direcao_graus, eta_min,
		       intensidade::float8 AS intensidade, inicio_previsto, expira_em, detectado_em, atualizado_em
		  FROM clima_alertas_aproximacao
		 WHERE granja_id = ? AND expira_em > ?
		 ORDER BY CASE severidade WHEN 'alta' THEN 0 ELSE 1 END, expira_em`, granjaID, now).Scan(&out).Error
	return out, err
}
