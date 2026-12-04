package model

import (
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// WhatsappRecipient e um destinatario salvo do lote (tecnico, integradora).
// Numero e o E.164 canonico so com digitos (WA-008). O consentimento vem
// sempre do titular do numero (§4.6); sem ele, a Cloud API nao envia.
type WhatsappRecipient struct {
	ID                  uuid.UUID      `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	LoteID              uuid.UUID      `gorm:"type:uuid;not null" json:"lote_id"`
	Numero              string         `gorm:"type:varchar(20);not null" json:"numero"`
	Nome                *string        `gorm:"type:varchar(200)" json:"nome,omitempty"`
	WaID                *string        `gorm:"type:varchar(20)" json:"wa_id,omitempty"`
	UsuarioID           *uuid.UUID     `gorm:"type:uuid" json:"usuario_id,omitempty"`
	CriadoPor           *uuid.UUID     `gorm:"type:uuid" json:"criado_por,omitempty"`
	ConsentimentoEm     *time.Time     `json:"consentimento_em,omitempty"`
	ConsentimentoOrigem *string        `gorm:"type:varchar(20)" json:"consentimento_origem,omitempty"`
	OptOutEm            *time.Time     `json:"opt_out_em,omitempty"`
	LastInboundAt       *time.Time     `json:"last_inbound_at,omitempty"`
	NaoEntregavelEm     *time.Time     `json:"nao_entregavel_em,omitempty"`
	CreatedAt           time.Time      `gorm:"not null;default:now()" json:"created_at"`
	DeletedAt           gorm.DeletedAt `json:"-"`

	// Relacionamentos
	Lote          Lote                  `gorm:"foreignKey:LoteID" json:"-"`
	SendHistories []WhatsappSendHistory `gorm:"foreignKey:WhatsappRecipientID" json:"-"`
}

func (WhatsappRecipient) TableName() string {
	return "whatsapp_recipients"
}

func (w *WhatsappRecipient) BeforeCreate(tx *gorm.DB) error {
	if w.ID == uuid.Nil {
		w.ID = uuid.New()
	}
	return nil
}

// PodeReceberCloud informa se a Cloud API pode enviar ao destinatario.
func (w *WhatsappRecipient) PodeReceberCloud() bool {
	return w.ConsentimentoEm != nil && w.OptOutEm == nil && w.NaoEntregavelEm == nil
}
