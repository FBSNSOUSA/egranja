package model

import (
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// PesagemItem representa uma amostra dentro de uma pesagem: uma ave
// (quantidade 1) na pesagem ave a ave, ou um grupo de aves pesadas juntas.
// Peso em gramas (DOM-018).
type PesagemItem struct {
	ID         uuid.UUID `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	PesagemID  uuid.UUID `gorm:"type:uuid;not null;index:idx_pesagem_items_pesagem" json:"pesagem_id" validate:"required"`
	Quantidade int       `gorm:"type:integer;not null" json:"quantidade" validate:"required,gt=0"`
	Peso       float64   `gorm:"column:peso_g;type:integer;not null" json:"peso_g" validate:"required,gt=0"`
	PesoMedio  float64   `gorm:"column:peso_medio_g;type:numeric(10,2);not null" json:"peso_medio_g"`
	CreatedAt  time.Time `gorm:"not null;default:now()" json:"created_at"`

	// Relacionamentos
	Pesagem Pesagem `gorm:"foreignKey:PesagemID" json:"-"`
}

func (PesagemItem) TableName() string {
	return "pesagem_items"
}

func (pi *PesagemItem) BeforeCreate(tx *gorm.DB) error {
	if pi.ID == uuid.Nil {
		pi.ID = uuid.New()
	}
	if pi.Quantidade > 0 {
		pi.PesoMedio = pi.Peso / float64(pi.Quantidade)
	}
	return nil
}
