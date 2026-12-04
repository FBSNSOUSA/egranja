package iacampo

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
)

// MaxTentativas de um job antes de virar erro definitivo.
const MaxTentativas = 3

// jobReivindicado e o job pego pelo worker.
type jobReivindicado struct {
	ID         uuid.UUID
	CapturaID  uuid.UUID
	Tentativas int
}

// reivindicar pega o proximo job da fila (FOR UPDATE SKIP LOCKED): varios
// workers (replicas do backend) nunca pegam o mesmo job. Jobs "rodando" ha
// mais de 10 min (worker que caiu) voltam a ser elegiveis.
func (s *Service) reivindicar(ctx context.Context) (*jobReivindicado, error) {
	var j jobReivindicado
	res := s.db.WithContext(ctx).Raw(`
		UPDATE ia_campo_jobs SET status = 'rodando', locked_at = now(), tentativas = tentativas + 1, updated_at = now()
		 WHERE id = (
			SELECT id FROM ia_campo_jobs
			 WHERE (status = 'pendente' AND proximo_em <= now())
			    OR (status = 'rodando' AND locked_at < now() - interval '10 minutes')
			 ORDER BY proximo_em
			 FOR UPDATE SKIP LOCKED
			 LIMIT 1)
		RETURNING id, captura_id, tentativas`).Scan(&j)
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 || j.ID == uuid.Nil {
		return nil, nil
	}
	return &j, nil
}

// ExecutarFila processa ate maxPorRun jobs (chamado pelo worker periodico).
func (s *Service) ExecutarFila(ctx context.Context) int {
	n := 0
	for n < s.maxPorRun && ctx.Err() == nil {
		ok, err := s.ProcessarProximo(ctx)
		if err != nil {
			s.logger.Warn("ia de campo: falha na fila", slog.Any("error", err))
		}
		if !ok {
			break
		}
		n++
	}
	return n
}

// ProcessarProximo processa um job. Devolve false quando a fila esta vazia,
// o servico de inferencia esta desligado ou fora do ar.
func (s *Service) ProcessarProximo(ctx context.Context) (bool, error) {
	if s.infer == nil {
		return false, nil
	}
	j, err := s.reivindicar(ctx)
	if err != nil || j == nil {
		return false, err
	}
	var c Captura
	if err := s.db.WithContext(ctx).First(&c, "id = ?", j.CapturaID).Error; err != nil {
		return true, s.falhar(ctx, j, nil, "captura nao encontrada", true)
	}
	s.marcarCaptura(ctx, c.ID, StatusProcessando, nil)

	resp, err := s.analisar(ctx, &c)
	switch {
	case errors.Is(err, ErrIndisponivel):
		// Servico fora do ar: volta para a fila sem gastar tentativa e para a rodada.
		s.db.WithContext(ctx).Exec(`UPDATE ia_campo_jobs SET status = 'pendente', tentativas = GREATEST(tentativas - 1, 0),
			proximo_em = now() + interval '1 minute', locked_at = NULL, erro = ?, updated_at = now() WHERE id = ?`, err.Error(), j.ID)
		msg := "Aguardando o servico de analise."
		s.marcarCaptura(ctx, c.ID, StatusPendente, &msg)
		return false, nil
	case errors.Is(err, ErrEntradaInvalida), errors.Is(err, errMidiaAusente):
		return true, s.falhar(ctx, j, &c, err.Error(), true)
	case err != nil:
		return true, s.falhar(ctx, j, &c, err.Error(), j.Tentativas >= MaxTentativas)
	}

	if !resp.Qualidade.OK {
		msg := "Captura recusada: " + strings.Join(resp.Qualidade.Motivos, "; ")
		s.marcarCaptura(ctx, c.ID, StatusRejeitada, &msg)
	} else {
		if err := s.gravarResultado(ctx, &c, resp); err != nil {
			return true, s.falhar(ctx, j, &c, err.Error(), j.Tentativas >= MaxTentativas)
		}
		s.marcarCaptura(ctx, c.ID, StatusProcessada, nil)
		s.avaliarAlertas(ctx, &c)
	}
	if c.Tipo == TipoSom && resp.FalaDescartada {
		s.descartarAudioComFala(ctx, &c)
	}
	return true, s.db.WithContext(ctx).Exec(`UPDATE ia_campo_jobs SET status = 'ok', erro = NULL, locked_at = NULL, updated_at = now() WHERE id = ?`, j.ID).Error
}

var errMidiaAusente = errors.New("arquivo da captura nao existe mais (expurgado ou excluido)")

func (s *Service) analisar(ctx context.Context, c *Captura) (*Resposta, error) {
	if c.MidiaID == nil {
		return nil, errMidiaAusente
	}
	m, err := s.midias.Buscar(ctx, *c.MidiaID)
	if err != nil {
		return nil, errMidiaAusente
	}
	dados, err := s.midias.Conteudo(ctx, m)
	if err != nil {
		return nil, fmt.Errorf("ler midia: %w", err)
	}
	campos := map[string]string{}
	var meta map[string]interface{}
	_ = json.Unmarshal(c.Metadados, &meta)
	switch c.Tipo {
	case TipoCama:
		if v, ok := meta["escore_manual"].(float64); ok {
			campos["escore_manual"] = strconv.FormatFloat(v, 'f', -1, 64)
		}
	case TipoPeso:
		lado := s.cfg.LadoMarcadorCM
		if v, ok := meta["lado_marcador_cm"].(float64); ok {
			lado = v
		}
		campos["lado_marcador_cm"] = strconv.FormatFloat(lado, 'f', -1, 64)
	}
	cctx, cancel := context.WithTimeout(ctx, s.cfg.Timeout+5*time.Second)
	defer cancel()
	return s.infer.Analisar(cctx, c.Tipo, dados, "captura", m.ContentType, campos)
}

func (s *Service) falhar(ctx context.Context, j *jobReivindicado, c *Captura, msg string, definitivo bool) error {
	if len(msg) > 500 {
		msg = msg[:500]
	}
	if definitivo {
		if c != nil {
			m := "Nao foi possivel analisar: " + msg
			s.marcarCaptura(ctx, c.ID, StatusErro, &m)
		}
		return s.db.WithContext(ctx).Exec(`UPDATE ia_campo_jobs SET status = 'erro', erro = ?, locked_at = NULL, updated_at = now() WHERE id = ?`, msg, j.ID).Error
	}
	espera := time.Duration(math.Pow(2, float64(j.Tentativas))) * time.Minute
	if c != nil {
		m := "Nova tentativa em breve."
		s.marcarCaptura(ctx, c.ID, StatusPendente, &m)
	}
	return s.db.WithContext(ctx).Exec(`UPDATE ia_campo_jobs SET status = 'pendente', erro = ?, locked_at = NULL,
		proximo_em = now() + make_interval(secs => ?), updated_at = now() WHERE id = ?`, msg, espera.Seconds(), j.ID).Error
}

func (s *Service) marcarCaptura(ctx context.Context, id uuid.UUID, status string, msg *string) {
	if err := s.db.WithContext(ctx).Model(&Captura{}).Where("id = ?", id).
		Updates(map[string]interface{}{"status": status, "mensagem": msg, "updated_at": s.now().UTC()}).Error; err != nil {
		s.logger.Warn("ia de campo: status da captura", slog.Any("error", err))
	}
}

func ptr(v float64) *float64 { return &v }

func escala(v *float64, f float64) *float64 {
	if v == nil {
		return nil
	}
	return ptr(arred(*v*f, 1))
}

// gravarResultado grava a estimativa. No peso aplica o fator do lote
// calibrado pelas pesagens e rotulos anteriores (nunca grava em pesagens).
func (s *Service) gravarResultado(ctx context.Context, c *Captura, r *Resposta) error {
	detalhes := r.Bruto
	if detalhes == nil {
		detalhes = map[string]interface{}{}
	}
	res := Resultado{CapturaID: c.ID, LoteID: c.LoteID, GalpaoID: c.GalpaoID, Tipo: c.Tipo, Confianca: r.Confianca,
		Modelo: r.Modelo, MedidoEm: c.CapturadoEm}
	switch c.Tipo {
	case TipoCama:
		res.Valor = r.Escore
	case TipoPeso:
		if r.PesoMedioG == nil {
			return errors.New("resposta de peso sem peso_medio_g")
		}
		pares, err := s.paresPeso(ctx, c.LoteID)
		if err != nil {
			return err
		}
		cal := Calibrar(pares)
		res.ValorBruto = r.PesoMedioG
		res.Valor = escala(r.PesoMedioG, cal.Fator)
		res.IntervaloInf, res.IntervaloSup = escala(r.IntervaloInfG, cal.Fator), escala(r.IntervaloSupG, cal.Fator)
		res.ValorSecundario = r.CVPct
		detalhes["calibracao"] = cal
	case TipoSom:
		res.Valor, res.ValorSecundario = r.IndiceRespiratorio, r.IndiceEstresse
	}
	raw, err := json.Marshal(detalhes)
	if err != nil {
		return err
	}
	res.Detalhes = raw
	return s.db.WithContext(ctx).Where("captura_id = ?", c.ID).Delete(&Resultado{}).Create(&res).Error
}

// descartarAudioComFala apaga o audio original quando o VAD achou voz
// humana: as features ja foram extraidas sem a fala (LGPD, D51).
func (s *Service) descartarAudioComFala(ctx context.Context, c *Captura) {
	if c.MidiaID == nil {
		return
	}
	if err := s.midias.Apagar(ctx, *c.MidiaID); err != nil {
		s.logger.Warn("ia de campo: falha ao apagar audio com voz", slog.Any("error", err))
		return
	}
	s.db.WithContext(ctx).Exec(`UPDATE ia_campo_capturas SET midia_id = NULL,
		metadados = metadados || '{"audio_removido_por_voz": true}'::jsonb WHERE id = ?`, c.ID)
}

