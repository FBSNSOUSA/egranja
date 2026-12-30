package dto

import (
	"time"

	"github.com/google/uuid"
)

// PesagemItemRequest e uma amostra: uma ave (quantidade 1) ou um grupo de
// aves pesadas juntas. Peso em GRAMAS, inteiro (DOM-018).
type PesagemItemRequest struct {
	Quantidade int `json:"quantidade" validate:"required,gt=0,lte=10000"`
	PesoG      int `json:"peso_g" validate:"required,gt=0"`
}

// CreatePesagemRequest representa o payload de criacao de uma pesagem (D24).
//
//   - Ave a ave: envie pesos_g com o peso de cada ave (g). Calcula CV e
//     uniformidade (+-10% da media).
//   - Em grupo: envie items com quantidade e peso total (g) de cada amostra.
//     Sem CV. Se todos os itens tiverem quantidade 1, a pesagem e tratada como
//     ave a ave, a menos que metodo = "grupo".
type CreatePesagemRequest struct {
	Data   string               `json:"data" validate:"required"` // formato: YYYY-MM-DD
	Metodo string               `json:"metodo,omitempty" validate:"omitempty,oneof=ave_a_ave grupo"`
	PesosG []int                `json:"pesos_g,omitempty" validate:"omitempty,max=2000,dive,gt=0"`
	Items  []PesagemItemRequest `json:"items,omitempty" validate:"omitempty,max=500,dive"`
	// IdadeProgramada e a idade da ficha a que a pesagem corresponde (D115).
	IdadeProgramada *int `json:"idade_programada,omitempty" validate:"omitempty,gte=1,lte=70"`
}

// PesagemItemResponse representa um item na resposta de pesagem.
type PesagemItemResponse struct {
	ID         uuid.UUID `json:"id"`
	Quantidade int       `json:"quantidade"`
	PesoG      float64   `json:"peso_g"`
	PesoMedioG float64   `json:"peso_medio_g"`
}

// PesagemResponse representa a resposta de uma pesagem (pesos em gramas).
type PesagemResponse struct {
	ID              uuid.UUID             `json:"id"`
	LoteID          uuid.UUID             `json:"lote_id"`
	Data            time.Time             `json:"data"`
	IdadeDias       int                   `json:"idade_dias"`
	Metodo          string                `json:"metodo"`
	QuantidadeTotal int                   `json:"quantidade_total"`
	PesoTotalG      float64               `json:"peso_total_g"`
	PesoMedioG      float64               `json:"peso_medio_g"`
	CVPct           *float64              `json:"cv_pct,omitempty"`
	UniformidadePct *float64              `json:"uniformidade_pct,omitempty"`
	IdadeProgramada *int                  `json:"idade_programada,omitempty"`
	PesoPadraoG     *float64              `json:"peso_padrao_g,omitempty"`
	DesvioPct       *float64              `json:"desvio_pct,omitempty"`
	Items           []PesagemItemResponse `json:"items,omitempty"`
	CreatedAt       time.Time             `json:"created_at"`
}
