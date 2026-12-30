package model

import (
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Movimentos de racao do lote (D111): entradas, saidas entre criadores e a
// sobra final do fechamento. Espelham a "Racao recebida", a "Racao recebida /
// transferida entre criadores" e o "Balanco de racao" da ficha da integradora.
const (
	MovRecebimentoFabrica = "recebimento_fabrica" // NF da fabrica de racao
	MovSobraLoteAnterior  = "sobra_lote_anterior" // sobra do lote anterior do galpao
	MovRecebidoCriador    = "recebido_criador"    // racao recebida de outro criador
	MovTransferidoCriador = "transferido_criador" // racao transferida para outro criador (saida)
	MovSobraFinal         = "sobra_final"         // sobra deste lote, no fechamento (D22)
)

// FeedReceipt e um movimento de racao do lote (tabela feed_receipts).
type FeedReceipt struct {
	ID                uuid.UUID      `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	LoteID            uuid.UUID      `gorm:"type:uuid;index:idx_feed_receipts_lote" json:"lote_id" validate:"required"`
	TipoRacaoID       *uuid.UUID     `gorm:"type:uuid" json:"tipo_racao_id,omitempty"`
	QuantidadeKg      float64        `gorm:"type:numeric(12,3);not null" json:"quantidade_kg" validate:"required,gt=0"`
	DataRecebimento   time.Time      `gorm:"type:date;not null" json:"data_recebimento" validate:"required"`
	Fornecedor        *string        `gorm:"type:varchar(200)" json:"fornecedor,omitempty" validate:"omitempty,max=200"`
	LoteRacao         *string        `gorm:"type:varchar(100);column:lote_racao" json:"lote_racao,omitempty" validate:"omitempty,max=100"`
	Movimento         string         `gorm:"type:varchar(30);not null;default:'recebimento_fabrica'" json:"movimento"`
	NFNumero          *string        `gorm:"column:nf_numero;type:varchar(20)" json:"nf_numero,omitempty"`
	NFSerie           *string        `gorm:"column:nf_serie;type:varchar(5)" json:"nf_serie,omitempty"`
	DocumentoFiscalID *uuid.UUID     `gorm:"type:uuid" json:"documento_fiscal_id,omitempty"`
	ContraparteNome   *string        `gorm:"type:varchar(120)" json:"contraparte_nome,omitempty"`
	ContraparteCodigo *string        `gorm:"type:varchar(40)" json:"contraparte_codigo,omitempty"`
	Observacao        *string        `gorm:"type:text" json:"observacao,omitempty"`
	CreatedAt         time.Time      `gorm:"not null;default:now()" json:"created_at"`
	UpdatedAt         time.Time      `gorm:"not null;default:now()" json:"updated_at"`
	DeletedAt         gorm.DeletedAt `gorm:"column:deleted_at" json:"-"` // tombstone do sync (D30)

	// Relacionamentos
	Lote      Lote       `gorm:"foreignKey:LoteID" json:"-"`
	TipoRacao *TipoRacao `gorm:"foreignKey:TipoRacaoID" json:"tipo_racao,omitempty"`
}

func (FeedReceipt) TableName() string {
	return "feed_receipts"
}

func (f *FeedReceipt) BeforeCreate(tx *gorm.DB) error {
	if f.ID == uuid.Nil {
		f.ID = uuid.New()
	}
	if f.Movimento == "" {
		f.Movimento = MovRecebimentoFabrica
	}
	return nil
}
