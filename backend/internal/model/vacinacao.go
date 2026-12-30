package model

import (
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Locais de aplicacao da vacina (D105).
const (
	VacinaLocalIncubatorio = "incubatorio"
	VacinaLocalCampo       = "campo"
)

// Vacinacao representa um registro de vacinacao de um lote: no incubatorio
// (antes do alojamento, por origem) ou no campo. E sincronizada (D105).
type Vacinacao struct {
	ID               uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	LoteID           uuid.UUID  `gorm:"type:uuid;not null;index:idx_vacinacoes_lote" json:"lote_id" validate:"required"`
	Data             time.Time  `gorm:"type:date;not null" json:"data" validate:"required"`
	Vacina           string     `gorm:"type:varchar(200);not null" json:"vacina" validate:"required,max=200"`
	LoteProduto      *string    `gorm:"type:varchar(100)" json:"lote_produto,omitempty" validate:"omitempty,max=100"`
	ViaAdministracao *string    `gorm:"type:varchar(50)" json:"via_administracao,omitempty" validate:"omitempty,max=50"`
	Responsavel      *string    `gorm:"type:varchar(200)" json:"responsavel,omitempty" validate:"omitempty,max=200"`
	Observacao       *string    `gorm:"type:text" json:"observacao,omitempty"`
	Local            string     `gorm:"type:varchar(12);not null;default:campo" json:"local"`
	LoteOrigemID     *uuid.UUID `gorm:"type:uuid" json:"lote_origem_id,omitempty"`
	Dose             *string    `gorm:"type:varchar(60)" json:"dose,omitempty"`
	Fabricante       *string    `gorm:"type:varchar(120)" json:"fabricante,omitempty"`
	TipoProduto      string     `gorm:"type:varchar(12);not null;default:vacina" json:"tipo_produto"`
	CreatedAt        time.Time  `gorm:"not null;default:now()" json:"created_at"`
	UpdatedAt        time.Time  `gorm:"not null;default:now()" json:"updated_at"`
	DeletedAt        gorm.DeletedAt `json:"-"`
	OpID             *uuid.UUID `gorm:"type:uuid" json:"-"`

	// Relacionamentos
	Lote Lote `gorm:"foreignKey:LoteID" json:"-"`
}

func (Vacinacao) TableName() string {
	return "vacinacoes"
}

func (v *Vacinacao) BeforeCreate(tx *gorm.DB) error {
	if v.ID == uuid.Nil {
		v.ID = uuid.New()
	}
	if v.Local == "" {
		v.Local = VacinaLocalCampo
	}
	if v.TipoProduto == "" {
		v.TipoProduto = "vacina"
	}
	return nil
}
