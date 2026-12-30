package dto

import (
	"time"

	"github.com/google/uuid"
)

// CreateMortalidadeRequest representa o payload de criacao de um registro de mortalidade.
// causa: codigo da tabela causas_mortalidade (GET /causas-mortalidade, D25).
// Causa fora da lista: 422 CAUSA_MORTALIDADE_INVALIDA (FK fk_mortalidades_causa).
// tipo_baixa (D110): natural ou eliminado; vazio vem da causa. A eliminacao
// entra na mortalidade total. Tipo que a causa nao aceita: 422 TIPO_BAIXA_INVALIDO.
type CreateMortalidadeRequest struct {
	Data       string  `json:"data" validate:"required"` // formato: YYYY-MM-DD
	Quantidade int     `json:"quantidade" validate:"required,gt=0"`
	Causa      string  `json:"causa,omitempty" validate:"omitempty,max=60"`
	TipoBaixa  string  `json:"tipo_baixa,omitempty" validate:"omitempty,oneof=natural eliminado"`
	Observacao *string `json:"observacao,omitempty"`
	FotoURL    *string `json:"foto_url,omitempty"`
}

// MortalidadeResponse representa a resposta de um registro de mortalidade.
type MortalidadeResponse struct {
	ID         uuid.UUID `json:"id"`
	LoteID     uuid.UUID `json:"lote_id"`
	Data       time.Time `json:"data"`
	Quantidade int       `json:"quantidade"`
	TipoBaixa  string    `json:"tipo_baixa"`            // natural | eliminado (D110)
	Grupo      string    `json:"grupo_ficha,omitempty"` // linha da ficha (D111)
	Causa      string    `json:"causa"`
	Observacao *string   `json:"observacao,omitempty"`
	FotoURL    *string   `json:"foto_url,omitempty"`
	CreatedAt  time.Time `json:"created_at"`
	// So no POST: baixas do dia sobre as vivas no inicio do dia e se passou de
	// 0,5% (§4.8: o app exibe o alerta depois de salvar).
	PercentualDia *float64 `json:"percentual_dia,omitempty"`
	AlertaDia     bool     `json:"alerta_dia,omitempty"`
}

// MortalidadeResumoResponse representa o resumo de mortalidade de um lote.
type MortalidadeResumoResponse struct {
	MortesHoje         int     `json:"mortes_hoje"`
	MortesUltimos7Dias int     `json:"mortes_ultimos_7_dias"`
	MortalidadeTotal   int     `json:"mortalidade_total"`
	PercentualTotal    float64 `json:"percentual_total"`
}
