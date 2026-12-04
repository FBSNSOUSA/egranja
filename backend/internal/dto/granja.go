package dto

import (
	"time"

	"github.com/google/uuid"
)

// CreateGranjaRequest representa o payload de criacao de uma granja.
type CreateGranjaRequest struct {
	Nome      string   `json:"nome" validate:"required,max=200"`
	Endereco  *string  `json:"endereco,omitempty"`
	Cidade    *string  `json:"cidade,omitempty" validate:"omitempty,max=100"`
	Estado    *string  `json:"estado,omitempty" validate:"omitempty,max=2"`
	Latitude  *float64 `json:"latitude,omitempty"`
	Longitude *float64 `json:"longitude,omitempty"`
	// Timezone e o fuso IANA da granja (D27); padrao America/Sao_Paulo.
	Timezone *string `json:"timezone,omitempty" validate:"omitempty,max=64"`
}

// GranjaResponse representa a resposta de uma granja.
type GranjaResponse struct {
	ID          uuid.UUID       `json:"id"`
	UsuarioID   uuid.UUID       `json:"usuario_id"`
	Nome        string          `json:"nome"`
	Endereco    string          `json:"endereco,omitempty"`
	Cidade      string          `json:"cidade,omitempty"`
	Estado      string          `json:"estado,omitempty"`
	Latitude    *float64        `json:"latitude,omitempty"`
	Longitude   *float64        `json:"longitude,omitempty"`
	Timezone    string          `json:"timezone"` // D27
	FotoMidiaID *uuid.UUID      `json:"foto_midia_id,omitempty"` // GET /midias/:id da a URL
	TotalGalpaos int            `json:"total_galpaos"`
	TotalLotesAtivos int        `json:"total_lotes_ativos"`
	Permissao   string          `json:"permissao,omitempty"`
	CreatedAt   time.Time       `json:"created_at"`
	UpdatedAt   time.Time       `json:"updated_at"`
}
