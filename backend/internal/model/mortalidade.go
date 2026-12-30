package model

import (
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Mortalidade representa um registro de mortalidade de aves em um lote.
type Mortalidade struct {
	ID         uuid.UUID      `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	LoteID     uuid.UUID      `gorm:"type:uuid;not null;index:idx_mortalidades_lote_data" json:"lote_id" validate:"required"`
	Data       time.Time      `gorm:"type:date;not null;index:idx_mortalidades_lote_data" json:"data" validate:"required"`
	Quantidade int            `gorm:"type:integer;not null" json:"quantidade" validate:"required,gt=0"`
	Causa      string         `gorm:"type:varchar(50);default:'Indefinida'" json:"causa"`
	TipoBaixa  string         `gorm:"type:varchar(10);not null;default:natural" json:"tipo_baixa"` // natural | eliminado (D110)
	Observacao *string        `gorm:"type:text" json:"observacao,omitempty"`
	FotoURL    *string        `gorm:"type:text;column:foto_url" json:"foto_url,omitempty"`
	CreatedAt  time.Time      `gorm:"not null;default:now()" json:"created_at"`
	UpdatedAt  time.Time      `gorm:"not null;default:now()" json:"updated_at"`
	DeletedAt  gorm.DeletedAt `gorm:"column:deleted_at" json:"-"` // tombstone do sync (D30)

	// Relacionamentos
	Lote Lote `gorm:"foreignKey:LoteID" json:"-"`
}

func (Mortalidade) TableName() string {
	return "mortalidades"
}

func (m *Mortalidade) BeforeCreate(tx *gorm.DB) error {
	if m.ID == uuid.Nil {
		m.ID = uuid.New()
	}
	if m.Causa == "" {
		m.Causa = CausaIndefinida
	}
	if m.TipoBaixa == "" {
		m.TipoBaixa = TipoBaixaNatural
	}
	return nil
}

// D25: a causa e o codigo da tabela causas_mortalidade (P2-E, FK
// fk_mortalidades_causa). D110: o tipo de baixa (natural ou eliminado) e do
// registro; a eliminacao entra na mortalidade total e na viabilidade. O grupo
// da ficha da integradora vem da causa (grupo_ficha).
const (
	CausaIndefinida  = "Indefinida"
	TipoBaixaNatural = "natural"
	TipoBaixaElimin  = "eliminado"
	GrupoNatural     = "natural"
	GrupoLocomotor   = "locomotor"
	GrupoRefugo      = "refugo_caquetico"
	GrupoOutros      = "outros"
)
