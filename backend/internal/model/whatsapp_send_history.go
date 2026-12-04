package model

import (
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// WhatsappSendHistory registra um compartilhamento manual pelo deep link
// (status 'compartilhado', WA-001). Envios da Cloud API ficam no outbox.
type WhatsappSendHistory struct {
	ID                  uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	WhatsappRecipientID uuid.UUID  `gorm:"type:uuid;not null;index:idx_wsh_recipient" json:"whatsapp_recipient_id"`
	LoteID              *uuid.UUID `gorm:"type:uuid" json:"lote_id,omitempty"`
	UsuarioID           *uuid.UUID `gorm:"type:uuid" json:"usuario_id,omitempty"`
	Numero              *string    `gorm:"type:varchar(20)" json:"numero,omitempty"`
	PesagemID           *uuid.UUID `gorm:"type:uuid" json:"pesagem_id,omitempty"`
	MortalidadeID       *uuid.UUID `gorm:"type:uuid" json:"mortalidade_id,omitempty"`
	Mensagem            string     `gorm:"type:text;not null" json:"mensagem"`
	Status              string     `gorm:"type:varchar(20);not null" json:"status"`
	TipoEnvio           string     `gorm:"type:varchar(30);not null" json:"tipo_envio"`
	CreatedAt           time.Time  `gorm:"not null;default:now()" json:"created_at"`

	// Relacionamentos
	WhatsappRecipient WhatsappRecipient `gorm:"foreignKey:WhatsappRecipientID" json:"-"`
	Pesagem           *Pesagem          `gorm:"foreignKey:PesagemID" json:"-"`
	Mortalidade       *Mortalidade      `gorm:"foreignKey:MortalidadeID" json:"-"`
}

func (WhatsappSendHistory) TableName() string {
	return "whatsapp_send_histories"
}

func (w *WhatsappSendHistory) BeforeCreate(tx *gorm.DB) error {
	if w.ID == uuid.Nil {
		w.ID = uuid.New()
	}
	return nil
}
