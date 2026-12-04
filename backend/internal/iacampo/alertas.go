package iacampo

import (
	"context"
	"fmt"
	"log/slog"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/google/uuid"
)

// Textos ao produtor (regra 16-C): sinal de risco, nunca diagnostico.
const (
	TextoAlertaSom  = "Sinal de atenção no som do galpão (Beta). Não é diagnóstico. Observe as aves (respiração, olhos, consumo de água) e acione seu técnico."
	TextoAlertaCama = "Cama úmida em duas ou mais regiões do galpão (Beta). Confira bebedouros, ventilação e vazamentos e considere manejar ou repor a cama."
)

// Tipos de alerta da IA de campo.
const (
	AlertaSomRespiratorio = "som_respiratorio"
	AlertaCamaUmida       = "cama_umida"
)

// JanelaDedup e a janela em que um mesmo alerta nao se repete.
const JanelaDedup = 12 * time.Hour

func chaveDedup(tipo string, galpao uuid.UUID, em time.Time) string {
	return fmt.Sprintf("%s:%s:%d", tipo, galpao, em.UTC().Unix()/int64(JanelaDedup.Seconds()))
}

// avaliarAlertas roda depois de cada resultado gravado.
func (s *Service) avaliarAlertas(ctx context.Context, c *Captura) {
	var err error
	switch c.Tipo {
	case TipoSom:
		err = s.alertaSom(ctx, c)
	case TipoCama:
		err = s.alertaCama(ctx, c)
	}
	if err != nil {
		s.logger.Warn("ia de campo: falha ao avaliar alerta", slog.String("tipo", c.Tipo), slog.Any("error", err))
	}
}

func (s *Service) alertaSom(ctx context.Context, c *Captura) error {
	t, err := s.TendenciaSom(ctx, c.GalpaoID, 21)
	if err != nil || t.Estado != EstadoAtencao {
		return err
	}
	limite := *t.LinhaBase + ZAlerta**t.Desvio
	return s.criarAlerta(ctx, Alerta{LoteID: c.LoteID, GalpaoID: c.GalpaoID, Tipo: AlertaSomRespiratorio, Prioridade: "MEDIA",
		Mensagem: TextoAlertaSom, Valor: t.Ultimo, Limite: &limite}, "Som do galpão (Beta): sinal de atenção")
}

// alertaCama: >= 2 regioes com escore >= 3 nas ultimas 24 h (o rotulo humano
// vale mais que a estimativa).
func (s *Service) alertaCama(ctx context.Context, c *Captura) error {
	var linhas []struct {
		CapturaID uuid.UUID
		Regiao    *string
		Valor     float64
	}
	desde := c.CapturadoEm.Add(-24 * time.Hour)
	if err := s.db.WithContext(ctx).Raw(`SELECT r.captura_id, c.regiao, r.valor FROM ia_campo_resultados r
		JOIN ia_campo_capturas c ON c.id = r.captura_id
		WHERE r.lote_id = ? AND r.tipo = 'cama' AND r.valor IS NOT NULL AND r.medido_em BETWEEN ? AND ?`,
		c.LoteID, desde, c.CapturadoEm.Add(time.Minute)).Scan(&linhas).Error; err != nil {
		return err
	}
	ids := make([]uuid.UUID, len(linhas))
	for i, l := range linhas {
		ids[i] = l.CapturaID
	}
	rots, err := s.melhoresRotulos(ctx, ids)
	if err != nil {
		return err
	}
	regioes := map[string]bool{}
	for _, l := range linhas {
		v := l.Valor
		if r, ok := rots[l.CapturaID]; ok {
			v = r
		}
		if v >= 3 {
			reg := l.CapturaID.String() // sem regiao: cada foto conta como uma regiao
			if l.Regiao != nil && *l.Regiao != "" {
				reg = *l.Regiao
			}
			regioes[reg] = true
		}
	}
	if len(regioes) < 2 {
		return nil
	}
	n, lim := float64(len(regioes)), 2.0
	return s.criarAlerta(ctx, Alerta{LoteID: c.LoteID, GalpaoID: c.GalpaoID, Tipo: AlertaCamaUmida, Prioridade: "MEDIA",
		Mensagem: TextoAlertaCama, Valor: &n, Limite: &lim}, "Cama úmida (Beta)")
}

// criarAlerta grava com deduplicacao por janela e notifica quem acompanha o
// lote (inclusive tecnicos) uma unica vez.
func (s *Service) criarAlerta(ctx context.Context, a Alerta, titulo string) error {
	a.Estado = "aberto"
	a.ChaveDedup = chaveDedup(a.Tipo, a.GalpaoID, s.now())
	a.CreatedAt = s.now().UTC()
	res := s.db.WithContext(ctx).Exec(`INSERT INTO ia_campo_alertas (lote_id, galpao_id, tipo, prioridade, mensagem, valor, limite, estado, chave_dedup, created_at)
		VALUES (?, ?, ?, ?, ?, ?, ?, 'aberto', ?, ?) ON CONFLICT (chave_dedup) DO NOTHING`,
		a.LoteID, a.GalpaoID, a.Tipo, a.Prioridade, a.Mensagem, a.Valor, a.Limite, a.ChaveDedup, a.CreatedAt)
	if res.Error != nil || res.RowsAffected == 0 || s.notif == nil {
		return res.Error
	}
	ids, err := s.notif.DestinatariosLote(ctx, a.LoteID, true)
	if err != nil {
		return err
	}
	return s.notif.EnviarParaUsuarios(ctx, ids, notificacao.Mensagem{
		Tipo: notificacao.TipoAlertaZootecnico, Titulo: titulo, Corpo: a.Mensagem, Prioridade: notificacao.PrioridadeNormal,
		Dados: map[string]interface{}{"rota": "/lotes/" + a.LoteID.String() + "/ia-campo", "origem": "ia_campo", "tipo_alerta": a.Tipo},
	})
}
