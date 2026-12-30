package model

import (
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Metodos de pesagem (D24).
const (
	PesagemAveAAve = "ave_a_ave" // itens individuais (quantidade 1): permite CV e uniformidade
	PesagemGrupo   = "grupo"     // quantidade e peso total por amostra: sem CV
)

// Pesagem representa uma sessao de pesagem de um lote. Pesos em gramas
// (DOM-018).
type Pesagem struct {
	ID              uuid.UUID      `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	LoteID          uuid.UUID      `gorm:"type:uuid;not null;index:idx_pesagens_lote_data" json:"lote_id" validate:"required"`
	Data            time.Time      `gorm:"type:date;not null;index:idx_pesagens_lote_data" json:"data" validate:"required"`
	QuantidadeTotal int            `gorm:"type:integer;not null" json:"quantidade_total" validate:"required,gt=0"`
	PesoTotal       float64        `gorm:"column:peso_total_g;type:bigint;not null" json:"peso_total_g" validate:"required,gt=0"`
	PesoMedio       float64        `gorm:"column:peso_medio_g;type:numeric(10,2);not null" json:"peso_medio_g"`
	Metodo          string         `gorm:"type:varchar(10);not null;default:grupo" json:"metodo"`
	CVPct           *float64       `gorm:"column:cv_pct;type:numeric(6,2)" json:"cv_pct,omitempty"`
	UniformidadePct *float64       `gorm:"column:uniformidade_pct;type:numeric(6,2)" json:"uniformidade_pct,omitempty"`
	IdadeProgramada *int           `gorm:"type:smallint" json:"idade_programada,omitempty"` // idade da ficha (D115)
	CreatedAt       time.Time      `gorm:"not null;default:now()" json:"created_at"`
	UpdatedAt       time.Time      `gorm:"not null;default:now()" json:"updated_at"`
	DeletedAt       gorm.DeletedAt `gorm:"column:deleted_at" json:"-"` // tombstone do sync (D30)

	// Relacionamentos
	Lote  Lote          `gorm:"foreignKey:LoteID" json:"-"`
	Items []PesagemItem `gorm:"foreignKey:PesagemID" json:"items,omitempty"`
}

func (Pesagem) TableName() string {
	return "pesagens"
}

func (p *Pesagem) BeforeCreate(tx *gorm.DB) error {
	if p.ID == uuid.Nil {
		p.ID = uuid.New()
	}
	if p.Metodo == "" {
		p.Metodo = PesagemGrupo
	}
	return nil
}

// CalculaPesoMedio calcula o peso medio a partir do peso total e quantidade.
func (p *Pesagem) CalculaPesoMedio() {
	if p.QuantidadeTotal > 0 {
		p.PesoMedio = p.PesoTotal / float64(p.QuantidadeTotal)
	}
}
