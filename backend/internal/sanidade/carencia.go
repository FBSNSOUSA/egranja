// Package sanidade reune as regras de sanidade do eGranja: carencia de
// medicamentos (D26, DOM-013), GTA, biosseguridade, visitantes e lembretes de
// vacina (REQ-006).
package sanidade

import (
	"context"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
)

// Medicamento e um medicamento que impede o abate na data consultada.
type Medicamento struct {
	ID           uuid.UUID  `json:"id"`
	Nome         string     `json:"medicamento"`
	DataInicio   time.Time  `json:"data_inicio"`
	DataFim      *time.Time `json:"data_fim,omitempty"`
	CarenciaDias int        `json:"periodo_carencia_dias"`
	// LiberacaoEm e data_fim + carencia. Nulo quando o tratamento nao terminou.
	LiberacaoEm *time.Time `json:"liberacao_em,omitempty"`
	// EmTratamento: sem data_fim, a liberacao e desconhecida e conta como carencia.
	EmTratamento bool `json:"em_tratamento"`
}

func dia(t time.Time) time.Time {
	y, m, d := t.Date()
	return time.Date(y, m, d, 0, 0, 0, 0, time.UTC)
}

// CalcularCarencia aplica a regra D26: para cada medicamento com carencia, a
// liberacao e data_fim + dias. O lote esta em carencia na data de abate se
// algum medicamento so for liberado depois dela (liberacao > data de abate) ou
// se ainda estiver em tratamento (sem data_fim). Medicamento sem carencia
// (0 dias) nunca bloqueia. Comparacao por data, sem hora.
func CalcularCarencia(meds []model.Medicamento, dataAbate time.Time) (bool, []Medicamento) {
	abate := dia(dataAbate)
	var out []Medicamento
	for _, m := range meds {
		if m.PeriodoCarenciaDias == nil || *m.PeriodoCarenciaDias <= 0 {
			continue
		}
		dias := *m.PeriodoCarenciaDias
		item := Medicamento{ID: m.ID, Nome: m.Medicamento, DataInicio: m.DataInicio, DataFim: m.DataFim, CarenciaDias: dias}
		if m.DataFim == nil {
			item.EmTratamento = true
			out = append(out, item)
			continue
		}
		lib := dia(*m.DataFim).AddDate(0, 0, dias)
		item.LiberacaoEm = &lib
		if lib.After(abate) {
			out = append(out, item)
		}
	}
	return len(out) > 0, out
}

// LoteEmCarencia informa se o lote estaria em carencia de medicamento na data
// de abate informada (D26: a referencia e a data prevista de abate) e quais
// medicamentos impedem. E a funcao que o P2-A usa na finalizacao do lote.
// Erro de banco e devolvido: quem chama deve tratar como "nao confirmado" e
// nao como "liberado".
func (s *Service) LoteEmCarencia(ctx context.Context, loteID uuid.UUID, dataAbate time.Time) (bool, []Medicamento, error) {
	var meds []model.Medicamento
	err := s.db.WithContext(ctx).
		Where("lote_id = ? AND periodo_carencia_dias > 0", loteID).
		Order("data_inicio").Find(&meds).Error
	if err != nil {
		return false, nil, err
	}
	em, lista := CalcularCarencia(meds, dataAbate)
	return em, lista, nil
}

// CarenciaChecker e a interface que o P2-A consome; o Service a implementa e
// os testes do P2-A podem usar um fake.
type CarenciaChecker interface {
	LoteEmCarencia(ctx context.Context, loteID uuid.UUID, dataAbate time.Time) (bool, []Medicamento, error)
}

var _ CarenciaChecker = (*Service)(nil)
