package model

import (
	"database/sql/driver"
	"encoding/json"
	"fmt"
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Status do outbox da Cloud API (maquina de estados monotonica:
// sent_api < delivered < read; failed e cancelled sao terminais).
const (
	WAStatusQueued    = "queued"
	WAStatusRetry     = "retry"
	WAStatusSentAPI   = "sent_api"
	WAStatusDelivered = "delivered"
	WAStatusRead      = "read"
	WAStatusFailed    = "failed"
	WAStatusCancelled = "cancelled"
)

// StringMap e um objeto JSONB de strings (parametros do template).
type StringMap map[string]string

// Value implementa driver.Valuer.
func (m StringMap) Value() (driver.Value, error) {
	if m == nil {
		m = StringMap{}
	}
	b, err := json.Marshal(map[string]string(m))
	return string(b), err
}

// Scan implementa sql.Scanner.
func (m *StringMap) Scan(src interface{}) error {
	switch v := src.(type) {
	case nil:
		return nil
	case []byte:
		return json.Unmarshal(v, m)
	case string:
		return json.Unmarshal([]byte(v), m)
	}
	return fmt.Errorf("tipo inesperado para JSONB: %T", src)
}

// WhatsappOutbox e uma mensagem da Cloud API na fila de envio.
type WhatsappOutbox struct {
	ID              uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	IdempotencyKey  string     `gorm:"type:varchar(200);not null" json:"-"`
	RecipientID     uuid.UUID  `gorm:"type:uuid;not null" json:"recipient_id"`
	LoteID          *uuid.UUID `gorm:"type:uuid" json:"lote_id,omitempty"`
	UsuarioID       *uuid.UUID `gorm:"type:uuid" json:"usuario_id,omitempty"`
	Numero          string     `gorm:"type:varchar(20);not null" json:"numero"`
	Tipo            string     `gorm:"type:varchar(20);not null" json:"tipo"`
	TipoEnvio       string     `gorm:"type:varchar(30);not null" json:"tipo_envio"`
	TemplateName    *string    `gorm:"type:varchar(100)" json:"template_name,omitempty"`
	TemplateLang    *string    `gorm:"type:varchar(10)" json:"template_lang,omitempty"`
	Params          StringMap  `gorm:"type:jsonb;not null" json:"params"`
	Texto           *string    `gorm:"type:text" json:"texto,omitempty"`
	MediaID         *string    `gorm:"type:varchar(100)" json:"-"`
	Status          string     `gorm:"type:varchar(20);not null" json:"status"`
	WAMID           *string    `gorm:"column:wamid;type:varchar(128)" json:"-"`
	Attempts        int        `gorm:"not null" json:"attempts"`
	NextAttemptAt   time.Time  `gorm:"not null" json:"next_attempt_at"`
	LastErrorCode   *int       `json:"last_error_code,omitempty"`
	LastErrorTitle  *string    `json:"last_error_title,omitempty"`
	PricingCategory *string    `gorm:"type:varchar(30)" json:"pricing_category,omitempty"`
	CreatedAt       time.Time  `gorm:"not null" json:"created_at"`
	UpdatedAt       time.Time  `gorm:"not null" json:"updated_at"`
}

func (WhatsappOutbox) TableName() string { return "whatsapp_outbox" }

func (w *WhatsappOutbox) BeforeCreate(tx *gorm.DB) error {
	if w.ID == uuid.Nil {
		w.ID = uuid.New()
	}
	if w.Status == "" {
		w.Status = WAStatusQueued
	}
	if w.NextAttemptAt.IsZero() {
		w.NextAttemptAt = time.Now()
	}
	return nil
}
