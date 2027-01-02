package repository

import (
	"errors"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// IARepository gerencia o historico de interacoes com a IA. A cota diaria e
// o custo ficam no registro de provedores (internal/ai).
type IARepository struct {
	db *gorm.DB
}

// NewIARepository cria uma nova instancia de IARepository.
func NewIARepository(db *gorm.DB) *IARepository {
	return &IARepository{db: db}
}

// Create cria uma nova interacao com IA.
func (r *IARepository) Create(interacao *model.IAInteracao) error {
	return r.db.Create(interacao).Error
}

// FindByLoteID busca interacoes de IA de um lote com paginacao.
func (r *IARepository) FindByLoteID(loteID uuid.UUID, page, perPage int) ([]model.IAInteracao, int64, error) {
	var interacoes []model.IAInteracao
	var total int64

	query := r.db.Model(&model.IAInteracao{}).Where("lote_id = ?", loteID)
	if err := query.Count(&total).Error; err != nil {
		return nil, 0, err
	}
	offset := (page - 1) * perPage
	result := query.Order("created_at DESC").Offset(offset).Limit(perPage).Find(&interacoes)
	if result.Error != nil {
		return nil, 0, result.Error
	}
	return interacoes, total, nil
}

// UltimaDoTipo devolve a interacao mais recente do tipo no lote (nil se nao houver).
func (r *IARepository) UltimaDoTipo(loteID uuid.UUID, tipo string) (*model.IAInteracao, error) {
	var i model.IAInteracao
	err := r.db.Where("lote_id = ? AND tipo = ?", loteID, tipo).Order("created_at DESC").First(&i).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &i, nil
}

// UltimasDoUsuario devolve as n interacoes mais recentes do usuario no lote,
// do tipo informado, da mais antiga para a mais recente (memoria da conversa
// do assistente, D141).
func (r *IARepository) UltimasDoUsuario(loteID, usuarioID uuid.UUID, tipo string, n int) ([]model.IAInteracao, error) {
	var out []model.IAInteracao
	err := r.db.Where("lote_id = ? AND usuario_id = ? AND tipo = ?", loteID, usuarioID, tipo).
		Order("created_at DESC").Limit(n).Find(&out).Error
	if err != nil {
		return nil, err
	}
	for i, j := 0, len(out)-1; i < j; i, j = i+1, j-1 {
		out[i], out[j] = out[j], out[i]
	}
	return out, nil
}

// UltimoRegistroEm devolve o momento do ultimo registro zootecnico do lote
// (invalida o cache da analise proativa).
func (r *IARepository) UltimoRegistroEm(loteID uuid.UUID) (time.Time, error) {
	var ts []time.Time
	err := r.db.Raw(`SELECT GREATEST(
		COALESCE((SELECT MAX(updated_at) FROM pesagens WHERE lote_id = ?), 'epoch'),
		COALESCE((SELECT MAX(updated_at) FROM mortalidades WHERE lote_id = ?), 'epoch'),
		COALESCE((SELECT MAX(created_at) FROM feed_consumptions WHERE lote_id = ?), 'epoch'),
		COALESCE((SELECT MAX(created_at) FROM water_consumptions WHERE lote_id = ?), 'epoch'))`,
		loteID, loteID, loteID, loteID).Scan(&ts).Error
	if err != nil || len(ts) == 0 {
		return time.Time{}, err
	}
	return ts[0], nil
}

// GranjaIDDoLote devolve a granja do lote (escopo do roteador de IA).
func (r *IARepository) GranjaIDDoLote(loteID uuid.UUID) (*uuid.UUID, error) {
	var ids []uuid.UUID
	err := r.db.Raw(`SELECT g.granja_id FROM lotes l JOIN galpaos g ON g.id = l.galpao_id WHERE l.id = ?`, loteID).Scan(&ids).Error
	if err != nil || len(ids) == 0 {
		return nil, err
	}
	return &ids[0], nil
}
