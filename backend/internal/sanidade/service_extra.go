package sanidade

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
)

// RegistrarBiosseguranca valida as respostas, calcula o score e grava o checklist.
func (s *Service) RegistrarBiosseguranca(ctx context.Context, granjaID, userID uuid.UUID, data time.Time, respostas []RespostaBiosseguranca, obs *string) (*ChecklistBiosseguranca, error) {
	conformes, total, score, err := CalcularScore(respostas)
	if err != nil {
		return nil, err
	}
	itens, err := json.Marshal(respostas)
	if err != nil {
		return nil, err
	}
	c := &ChecklistBiosseguranca{
		GranjaID: granjaID, Data: dia(data), Itens: itens, Conformes: conformes,
		Total: total, Score: score, ResponsavelID: userID, Observacao: obs,
	}
	if err := s.db.WithContext(ctx).Create(c).Error; err != nil {
		return nil, err
	}
	return c, nil
}

// ListarBiosseguranca devolve os checklists da granja, do mais recente ao mais antigo.
func (s *Service) ListarBiosseguranca(ctx context.Context, granjaID uuid.UUID, page, pageSize int) ([]ChecklistBiosseguranca, int64, error) {
	var out []ChecklistBiosseguranca
	var total int64
	q := s.db.WithContext(ctx).Model(&ChecklistBiosseguranca{}).Where("granja_id = ?", granjaID)
	if err := q.Count(&total).Error; err != nil {
		return nil, 0, err
	}
	err := q.Order("data DESC, created_at DESC").Offset((page - 1) * pageSize).Limit(pageSize).Find(&out).Error
	return out, total, err
}

// ── Vacinas programadas e lembretes ──────────────────────────────────────

// VacinaProgramada e uma vacina prevista no calendario do lote.
type VacinaProgramada struct {
	ID                uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	LoteID            uuid.UUID  `gorm:"type:uuid" json:"lote_id"`
	Vacina            string     `json:"vacina"`
	DataPrevista      time.Time  `gorm:"type:date" json:"data_prevista"`
	Status            string     `json:"status"`
	VacinacaoID       *uuid.UUID `gorm:"type:uuid" json:"vacinacao_id,omitempty"`
	LembreteEnviadoEm *time.Time `json:"lembrete_enviado_em,omitempty"`
	CreatedAt         time.Time  `json:"created_at"`
	// Atrasada e calculada na listagem: pendente com data anterior a hoje.
	Atrasada bool `gorm:"-" json:"atrasada"`
}

// TableName da vacina programada.
func (VacinaProgramada) TableName() string { return "vacinas_programadas" }

// ProgramarVacina agenda uma vacina para o lote.
func (s *Service) ProgramarVacina(ctx context.Context, loteID uuid.UUID, vacina string, data time.Time) (*VacinaProgramada, error) {
	v := &VacinaProgramada{LoteID: loteID, Vacina: strings.TrimSpace(vacina), DataPrevista: dia(data), Status: "pendente"}
	if err := s.db.WithContext(ctx).Create(v).Error; err != nil {
		return nil, err
	}
	return v, nil
}

// ListarProgramadas devolve o calendario de vacinas do lote por data.
func (s *Service) ListarProgramadas(ctx context.Context, loteID uuid.UUID) ([]VacinaProgramada, error) {
	var out []VacinaProgramada
	if err := s.db.WithContext(ctx).Where("lote_id = ?", loteID).Order("data_prevista, created_at").Find(&out).Error; err != nil {
		return nil, err
	}
	hoje := Hoje(s.now())
	for i := range out {
		out[i].Atrasada = out[i].Status == "pendente" && out[i].DataPrevista.Before(hoje)
	}
	return out, nil
}

// CancelarProgramada cancela uma vacina pendente do lote.
func (s *Service) CancelarProgramada(ctx context.Context, loteID, id uuid.UUID) error {
	res := s.db.WithContext(ctx).Exec(
		`UPDATE vacinas_programadas SET status = 'cancelada' WHERE id = ? AND lote_id = ? AND status = 'pendente'`, id, loteID)
	if res.Error != nil {
		return res.Error
	}
	if res.RowsAffected == 0 {
		return ErrNaoEncontrado
	}
	return nil
}

// destinatarios devolve o dono da granja e os tecnicos ativos vinculados a ele.
func (s *Service) destinatarios(ctx context.Context, granjaID uuid.UUID) ([]uuid.UUID, error) {
	var rows []struct{ ID uuid.UUID }
	err := s.db.WithContext(ctx).Raw(`
		SELECT g.usuario_id AS id FROM granjas g WHERE g.id = @g
		UNION
		SELECT tp.tecnico_id AS id FROM granjas g
		  JOIN tecnico_produtores tp ON tp.produtor_id = g.usuario_id
		  JOIN usuarios t ON t.id = tp.tecnico_id AND t.ativo
		 WHERE g.id = @g`, map[string]interface{}{"g": granjaID}).Scan(&rows).Error
	ids := make([]uuid.UUID, 0, len(rows))
	for _, r := range rows {
		ids = append(ids, r.ID)
	}
	return ids, err
}

// EnviarLembretesVacina avisa o dono e os tecnicos das vacinas pendentes que
// vencem hoje ou amanha (ou ja venceram) em lotes ativos, uma vez por vacina.
// So marca como enviado quando a notificacao foi aceita. Devolve quantos
// lembretes saíram.
func (s *Service) EnviarLembretesVacina(ctx context.Context, agora time.Time) (int, error) {
	limite := Hoje(agora).AddDate(0, 0, 1)
	var linhas []struct {
		ID           uuid.UUID
		Vacina       string
		DataPrevista time.Time
		LoteID       uuid.UUID
		GranjaID     uuid.UUID
	}
	err := s.db.WithContext(ctx).Raw(`
		SELECT vp.id, vp.vacina, vp.data_prevista, vp.lote_id, g.id AS granja_id
		  FROM vacinas_programadas vp
		  JOIN lotes l ON l.id = vp.lote_id AND l.status = 'ativo'
		  JOIN galpaos ga ON ga.id = l.galpao_id
		  JOIN granjas g ON g.id = ga.granja_id
		 WHERE vp.status = 'pendente' AND vp.lembrete_enviado_em IS NULL AND vp.data_prevista <= ?
		 ORDER BY vp.data_prevista`, limite).Scan(&linhas).Error
	if err != nil {
		return 0, err
	}
	enviados := 0
	hoje := Hoje(agora)
	for _, l := range linhas {
		dest, err := s.destinatarios(ctx, l.GranjaID)
		if err != nil {
			return enviados, err
		}
		quando := "amanha"
		switch {
		case l.DataPrevista.Before(hoje):
			quando = "atrasada desde " + l.DataPrevista.Format("02/01")
		case l.DataPrevista.Equal(hoje):
			quando = "hoje"
		}
		granja, lote := l.GranjaID, l.LoteID
		n := Notificacao{
			UsuarioIDs: dest, Tipo: NotifLembreteVacina,
			Titulo:   "Lembrete de vacina",
			Mensagem: fmt.Sprintf("Vacina %s: %s.", l.Vacina, quando),
			GranjaID: &granja, LoteID: &lote,
		}
		if err := s.notif.Notificar(ctx, n); err != nil {
			s.logger.Error("falha ao enviar lembrete de vacina", "error", err)
			continue
		}
		if err := s.db.WithContext(ctx).Exec(`UPDATE vacinas_programadas SET lembrete_enviado_em = ? WHERE id = ?`, agora.UTC(), l.ID).Error; err != nil {
			return enviados, err
		}
		enviados++
	}
	return enviados, nil
}

// NotificarVisitante48h avisa o dono e os tecnicos de que um visitante entrou
// com menos de 48 h de intervalo desde o contato com outras aves. Nao inclui
// nome nem documento do visitante na mensagem.
func (s *Service) NotificarVisitante48h(ctx context.Context, granjaID uuid.UUID, horas float64) error {
	dest, err := s.destinatarios(ctx, granjaID)
	if err != nil {
		return err
	}
	g := granjaID
	return s.notif.Notificar(ctx, Notificacao{
		UsuarioIDs: dest, Tipo: NotifVisitante48h,
		Titulo:   "Visitante sem vazio sanitario",
		Mensagem: fmt.Sprintf("Um visitante entrou com cerca de %.0f h desde o contato com outras aves (minimo: %d h).", horas, JanelaVazioSanitario),
		GranjaID: &g,
	})
}
