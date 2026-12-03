package dto

import (
	"time"

	"github.com/google/uuid"
)

// LogoutRequest encerra a sessao do refresh token (ou todas, com todas=true).
type LogoutRequest struct {
	RefreshToken string `json:"refresh_token"`
	Todas        bool   `json:"todas"`
}

// ResetPasswordRequest redefine a senha com o token recebido por e-mail.
type ResetPasswordRequest struct {
	Token     string `json:"token" validate:"required,max=200"`
	NovaSenha string `json:"nova_senha" validate:"required,min=8,max=72"`
}

// CreateTecnicoRequest e o cadastro de tecnico pelo admin (D10).
type CreateTecnicoRequest struct {
	Nome     string `json:"nome" validate:"required,min=2,max=200"`
	Email    string `json:"email" validate:"required,email,max=200"`
	Telefone string `json:"telefone" validate:"omitempty,min=8,max=20"`
	Senha    string `json:"senha" validate:"required,min=8,max=72"`
}

// UpdateTecnicoRequest altera dados do tecnico (campos omitidos ficam iguais).
type UpdateTecnicoRequest struct {
	Nome     *string `json:"nome" validate:"omitempty,min=2,max=200"`
	Telefone *string `json:"telefone" validate:"omitempty,min=8,max=20"`
	Ativo    *bool   `json:"ativo"`
}

// VincularProdutorRequest vincula um produtor ao tecnico.
type VincularProdutorRequest struct {
	ProdutorID uuid.UUID `json:"produtor_id" validate:"required"`
}

// UsuarioAdminResponse e a visao de um usuario na administracao.
type UsuarioAdminResponse struct {
	ID        uuid.UUID `json:"id"`
	Nome      string    `json:"nome"`
	Email     string    `json:"email"`
	Telefone  string    `json:"telefone"`
	Tipo      string    `json:"tipo"`
	Ativo     bool      `json:"ativo"`
	CreatedAt time.Time `json:"created_at"`
}
