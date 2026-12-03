package model

import (
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// RefreshToken e um refresh token opaco persistido como hash (D12).
// Tokens da mesma sessao compartilham FamiliaID; a rotacao revoga o anterior
// e aponta ReplacedBy para o novo. Reapresentar um token revogado revoga a
// familia inteira (deteccao de reuso).
type RefreshToken struct {
	ID         uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()"`
	UsuarioID  uuid.UUID  `gorm:"type:uuid;not null"`
	TokenHash  string     `gorm:"type:varchar(64);not null;uniqueIndex"`
	FamiliaID  uuid.UUID  `gorm:"type:uuid;not null"`
	ExpiresAt  time.Time  `gorm:"type:timestamptz;not null"`
	RevokedAt  *time.Time `gorm:"type:timestamptz"`
	ReplacedBy *uuid.UUID `gorm:"type:uuid"`
	UserAgent  string     `gorm:"type:varchar(300)"`
	CreatedAt  time.Time  `gorm:"type:timestamptz;not null;default:now()"`
}

// TableName define o nome da tabela.
func (RefreshToken) TableName() string { return "refresh_tokens" }

// BeforeCreate gera o UUID.
func (t *RefreshToken) BeforeCreate(*gorm.DB) error {
	if t.ID == uuid.Nil {
		t.ID = uuid.New()
	}
	return nil
}
