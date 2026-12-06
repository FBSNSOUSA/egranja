package model

import (
	"time"

	"github.com/google/uuid"
	"golang.org/x/crypto/bcrypt"
	"gorm.io/gorm"
)

// Usuario representa um usuario do sistema (admin, produtor ou tecnico; D10).
type Usuario struct {
	ID             uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	Login          string     `gorm:"type:varchar(200);not null" json:"login" validate:"required,min=3,max=200"`
	PasswordDigest string     `gorm:"type:varchar(255);not null;column:password_digest" json:"-"`
	Nome           string     `gorm:"type:varchar(200)" json:"nome" validate:"max=200"`
	Email          string     `gorm:"type:varchar(200)" json:"email"`
	Telefone       string     `gorm:"type:varchar(20)" json:"telefone"`
	FotoURL        string     `gorm:"type:varchar(500)" json:"foto_url"`
	FotoMidiaID    *uuid.UUID `gorm:"type:uuid" json:"foto_midia_id,omitempty"` // foto de perfil (midia contexto perfil)
	Tipo           string     `gorm:"type:varchar(20);not null;default:'produtor'" json:"tipo" validate:"required,oneof=admin produtor tecnico"`
	Ativo          bool       `gorm:"not null;default:true" json:"ativo"`
	// Situacao (D81): "ativo" ou "convidado" (cooperado criado pelo tecnico que
	// ainda nao aceitou o convite; nao faz login).
	Situacao       string     `gorm:"type:varchar(12);not null;default:ativo" json:"situacao"`
	CpfCnpj        *string    `gorm:"type:varchar(14)" json:"-"`
	CriadoPor      *uuid.UUID `gorm:"type:uuid" json:"-"`
	ResetTokenHash string     `gorm:"type:varchar(64);column:reset_token_hash" json:"-"`
	ResetTokenExp  *time.Time `gorm:"type:timestamptz" json:"-"`
	// LGPD (D60, D61): versao do aviso aceito e data da anonimizacao.
	TermosVersao    *string    `gorm:"type:varchar(30)" json:"-"`
	TermosAceitosEm *time.Time `gorm:"type:timestamptz" json:"-"`
	AnonimizadoEm   *time.Time `gorm:"type:timestamptz" json:"-"`
	CreatedAt       time.Time  `gorm:"not null;default:now()" json:"created_at"`
	UpdatedAt       time.Time  `gorm:"not null;default:now()" json:"updated_at"`

	// Relacionamentos
	Granjas []Granja `gorm:"foreignKey:UsuarioID" json:"granjas,omitempty"`
	Galpaos []Galpao `gorm:"foreignKey:UsuarioID" json:"galpaos,omitempty"`
	Lotes   []Lote   `gorm:"foreignKey:UsuarioID" json:"lotes,omitempty"`
}

// Tipos de usuario (D10).
const (
	TipoAdmin    = "admin"
	TipoProdutor = "produtor"
	TipoTecnico  = "tecnico"
)

// Situacoes da conta (D81).
const (
	SituacaoAtivo     = "ativo"
	SituacaoConvidado = "convidado"
)

func (Usuario) TableName() string {
	return "usuarios"
}

// BeforeCreate gera UUID se nao estiver definido.
func (u *Usuario) BeforeCreate(tx *gorm.DB) error {
	if u.ID == uuid.Nil {
		u.ID = uuid.New()
	}
	return nil
}

// SetPassword hasheia a senha com bcrypt.
func (u *Usuario) SetPassword(password string, cost int) error {
	hash, err := bcrypt.GenerateFromPassword([]byte(password), cost)
	if err != nil {
		return err
	}
	u.PasswordDigest = string(hash)
	return nil
}

// CheckPassword verifica a senha contra o hash armazenado.
func (u *Usuario) CheckPassword(password string) bool {
	err := bcrypt.CompareHashAndPassword([]byte(u.PasswordDigest), []byte(password))
	return err == nil
}
