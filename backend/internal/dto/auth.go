package dto

import "github.com/google/uuid"

// LoginRequest representa o payload de login.
type LoginRequest struct {
	Login string `json:"login" validate:"required,min=3,max=200" example:"jose@exemplo.com"`
	Senha string `json:"senha" validate:"required,max=128" example:"senha123"`
}

// LoginResponse representa a resposta de login com tokens JWT.
type LoginResponse struct {
	AccessToken  string      `json:"access_token"`
	RefreshToken string      `json:"refresh_token"`
	TokenType    string      `json:"token_type"`
	ExpiresIn    int64       `json:"expires_in"` // segundos ate expirar o access token
	Usuario      UsuarioInfo `json:"usuario"`
}

// UsuarioInfo representa informacoes basicas do usuario na resposta de login.
type UsuarioInfo struct {
	ID   uuid.UUID `json:"id"`
	Nome string    `json:"nome"`
	Tipo string    `json:"tipo"`
}

// RefreshRequest representa o payload de refresh de token.
type RefreshRequest struct {
	RefreshToken string `json:"refresh_token" validate:"required"`
}

// RefreshResponse representa a resposta do refresh de token.
type RefreshResponse struct {
	AccessToken  string `json:"access_token"`
	RefreshToken string `json:"refresh_token"`
	TokenType    string `json:"token_type"`
	ExpiresIn    int64  `json:"expires_in"`
}

// RegisterRequest e o cadastro publico de produtor ou tecnico (D80). Admin
// nunca nasce aqui; o campo "tipo" e ignorado se enviado.
type RegisterRequest struct {
	Nome     string `json:"nome" validate:"required,min=2,max=200" example:"Jose da Silva"`
	Email    string `json:"email" validate:"required,email,max=200" example:"jose@exemplo.com"`
	Telefone string `json:"telefone" validate:"required,min=8,max=20" example:"(11) 99999-9999"`
	Senha    string `json:"senha" validate:"required,min=8,max=72" example:"senha-forte-123"`
	// AceitePrivacidadeVersao e a versao do aviso de privacidade lida e aceita
	// (GET /privacidade/aviso). Obrigatoria e igual a versao vigente (D60).
	AceitePrivacidadeVersao string `json:"aceite_privacidade_versao" validate:"required,max=30" example:"2026-12-03"`
	// AceiteTermoUsoVersao e a versao do termo de uso aceita (GET /termos/uso, D83).
	AceiteTermoUsoVersao string `json:"aceite_termo_uso_versao" validate:"required,max=30" example:"2026-12-06"`
	// Perfil escolhido no cadastro: "produtor" (padrao) ou "tecnico".
	Perfil string `json:"perfil" validate:"omitempty,oneof=produtor tecnico" example:"produtor"`
	// PlanoID opcional: faixa do periodo de teste do produtor.
	PlanoID *uuid.UUID `json:"plano_id,omitempty"`
}

// RegisterResponse representa a resposta de registro com dados do usuario criado.
type RegisterResponse struct {
	Usuario UsuarioInfo `json:"usuario"`
	Message string      `json:"message"`
}

// ForgotPasswordRequest representa o payload para solicitar reset de senha.
type ForgotPasswordRequest struct {
	Email string `json:"email" validate:"required,email" example:"jose@exemplo.com"`
}

// ForgotPasswordResponse representa a resposta do pedido de reset de senha.
type ForgotPasswordResponse struct {
	Message string `json:"message"`
}

// UpdateProfileRequest representa o payload de atualizacao de perfil.
type UpdateProfileRequest struct {
	Nome     string `json:"nome" validate:"omitempty,min=2,max=200"`
	Email    string `json:"email" validate:"omitempty,email,max=200"`
	Telefone string `json:"telefone" validate:"omitempty,min=8,max=20"`
}

// ProfileResponse representa os dados do perfil do usuario.
type ProfileResponse struct {
	ID       uuid.UUID `json:"id"`
	Nome     string    `json:"nome"`
	Email    string    `json:"email"`
	Telefone string    `json:"telefone"`
	// FotoMidiaID e a foto de perfil (GET /midias/:id da a URL pre-assinada).
	FotoMidiaID *uuid.UUID `json:"foto_midia_id,omitempty"`
	Tipo        string     `json:"tipo"`
	Login       string     `json:"login"`
	// Situacao: "ativo" ou "convidado" (D81).
	Situacao string `json:"situacao"`
	// Organizacoes de que o usuario e membro (D84).
	Organizacoes []OrganizacaoResumo `json:"organizacoes"`
}

// OrganizacaoResumo e a organizacao no perfil do usuario (D84).
type OrganizacaoResumo struct {
	ID    uuid.UUID `json:"id"`
	Nome  string    `json:"nome"`
	Tipo  string    `json:"tipo"`
	Papel string    `json:"papel"`
}
