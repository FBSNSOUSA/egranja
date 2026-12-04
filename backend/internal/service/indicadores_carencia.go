package service

import (
	"context"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/trilha"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Carencia de medicamentos (D26, DOM-013).
//
// A regra e do P2-E (sanidade.CalcularCarencia / Service.LoteEmCarencia):
// liberacao = data_fim + carencia; em tratamento com carencia conta como
// carencia; medicamento sem carencia nunca bloqueia. O dominio so consome.

// WithCarencia injeta o verificador de carencia do modulo de sanidade.
func (s *IndicadoresService) WithCarencia(c sanidade.CarenciaChecker) *IndicadoresService {
	s.carencia = c
	return s
}

// WithTrilha injeta a trilha de auditoria (eventos gravados na transacao).
func (s *IndicadoresService) WithTrilha(t *trilha.Service) *IndicadoresService {
	s.trilha = t
	return s
}

// medicamentosDoLote le os tratamentos do lote (somente leitura).
func medicamentosDoLote(db *gorm.DB, loteID uuid.UUID) ([]model.Medicamento, error) {
	var meds []model.Medicamento
	err := db.Where("lote_id = ?", loteID).Order("data_inicio").Find(&meds).Error
	return meds, err
}

// loteEmCarencia usa o verificador do P2-E (falha fechado: o erro e
// propagado). Sem verificador injetado (ex.: seed), aplica a mesma regra pura.
func (s *IndicadoresService) loteEmCarencia(ctx context.Context, db *gorm.DB, loteID uuid.UUID, data time.Time) (bool, []sanidade.Medicamento, error) {
	if s.carencia != nil {
		return s.carencia.LoteEmCarencia(ctx, loteID, data)
	}
	meds, err := medicamentosDoLote(db, loteID)
	if err != nil {
		return false, nil, err
	}
	em, lista := sanidade.CalcularCarencia(meds, data)
	return em, lista, nil
}
