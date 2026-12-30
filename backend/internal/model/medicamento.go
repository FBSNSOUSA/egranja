package model

import (
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Medicamento representa um registro de uso de medicamento terapeutico em um
// lote. Os campos da ficha da integradora (quantidade, partida, validade,
// veterinario, prescricao) e o sync entram na Onda B2 (D121).
type Medicamento struct {
	ID                  uuid.UUID      `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	LoteID              uuid.UUID      `gorm:"type:uuid;not null;index:idx_medicamentos_lote" json:"lote_id" validate:"required"`
	DataInicio          time.Time      `gorm:"type:date;not null" json:"data_inicio" validate:"required"`
	DataFim             *time.Time     `gorm:"type:date" json:"data_fim,omitempty"`
	Medicamento         string         `gorm:"type:varchar(200);not null;column:medicamento" json:"medicamento" validate:"required,max=200"`
	Dosagem             *string        `gorm:"type:varchar(100)" json:"dosagem,omitempty" validate:"omitempty,max=100"`
	Via                 *string        `gorm:"type:varchar(50)" json:"via,omitempty" validate:"omitempty,max=50"`
	PeriodoCarenciaDias *int           `gorm:"type:integer;default:0" json:"periodo_carencia_dias,omitempty" validate:"omitempty,gte=0"`
	Responsavel         *string        `gorm:"type:varchar(200)" json:"responsavel,omitempty" validate:"omitempty,max=200"`
	Observacao          *string        `gorm:"type:text" json:"observacao,omitempty"`
	Quantidade          *float64       `json:"quantidade,omitempty"`
	Unidade             *string        `json:"unidade,omitempty"`
	Partida             *string        `json:"partida,omitempty"`
	Validade            *time.Time     `gorm:"type:date" json:"validade,omitempty"`
	VeterinarioID       *uuid.UUID     `json:"veterinario_id,omitempty"`
	VeterinarioNome     *string        `json:"veterinario_nome,omitempty"`
	VeterinarioCRMV     *string        `gorm:"column:veterinario_crmv" json:"veterinario_crmv,omitempty"`
	Prescricao          *string        `json:"prescricao,omitempty"`
	ResponsavelID       *uuid.UUID     `json:"responsavel_id,omitempty"`
	CreatedAt           time.Time      `gorm:"not null;default:now()" json:"created_at"`
	UpdatedAt           time.Time      `json:"updated_at"`
	DeletedAt           gorm.DeletedAt `json:"-"` // tombstone do sync (D121)
	OpID                *uuid.UUID     `json:"-"`

	// Relacionamentos
	Lote Lote `gorm:"foreignKey:LoteID" json:"-"`
}

func (Medicamento) TableName() string {
	return "medicamentos"
}

func (m *Medicamento) BeforeCreate(tx *gorm.DB) error {
	if m.ID == uuid.Nil {
		m.ID = uuid.New()
	}
	return nil
}

// LiberacaoEm e a data de liberacao da carencia (D26): data de termino +
// periodo de carencia. Nulo sem carencia ou com tratamento em andamento.
func (m *Medicamento) LiberacaoEm() *time.Time {
	if m.DataFim == nil || m.PeriodoCarenciaDias == nil || *m.PeriodoCarenciaDias <= 0 {
		return nil
	}
	y, mo, d := m.DataFim.Date()
	l := time.Date(y, mo, d, 0, 0, 0, 0, time.UTC).AddDate(0, 0, *m.PeriodoCarenciaDias)
	return &l
}

// ValidadeVencida: o produto venceu antes do ultimo dia de administracao
// (data de termino, ou de inicio quando ainda nao terminou) (D121).
func (m *Medicamento) ValidadeVencida() bool {
	if m.Validade == nil {
		return false
	}
	ref := m.DataInicio
	if m.DataFim != nil {
		ref = *m.DataFim
	}
	return m.Validade.Before(time.Date(ref.Year(), ref.Month(), ref.Day(), 0, 0, 0, 0, time.UTC))
}
