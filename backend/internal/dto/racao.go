package dto

import (
	"time"

	"github.com/google/uuid"
)

// CreateFeedReceiptRequest e o movimento de racao (D111, D112): POST
// /lotes/:id/feed_receipts e o payload do sync (recebimento_racao).
// movimento: recebimento_fabrica (padrao), sobra_lote_anterior,
// recebido_criador ou transferido_criador. A sobra_final so nasce no
// fechamento do lote. Tipo de racao obrigatorio em recebimento_fabrica e
// recebido_criador; contraparte (nome do parceiro) obrigatoria entre criadores.
type CreateFeedReceiptRequest struct {
	Movimento         string     `json:"movimento,omitempty" validate:"omitempty,oneof=recebimento_fabrica sobra_lote_anterior recebido_criador transferido_criador sobra_final"`
	TipoRacaoID       *uuid.UUID `json:"tipo_racao_id,omitempty"`
	TipoRacaoNome     *string    `json:"tipo_racao_nome,omitempty" validate:"omitempty,max=100"`
	QuantidadeKg      float64    `json:"quantidade_kg" validate:"required,gt=0"`
	DataRecebimento   string     `json:"data_recebimento" validate:"required"` // formato: YYYY-MM-DD
	Fornecedor        *string    `json:"fornecedor,omitempty" validate:"omitempty,max=200"`
	LoteRacao         *string    `json:"lote_racao,omitempty" validate:"omitempty,max=100"`
	NFNumero          *string    `json:"nf_numero,omitempty" validate:"omitempty,max=20"`
	NFSerie           *string    `json:"nf_serie,omitempty" validate:"omitempty,max=5"`
	ContraparteNome   *string    `json:"contraparte_nome,omitempty" validate:"omitempty,max=120"`
	ContraparteCodigo *string    `json:"contraparte_codigo,omitempty" validate:"omitempty,max=40"`
	Observacao        *string    `json:"observacao,omitempty" validate:"omitempty,max=2000"`
}

// FeedReceiptResponse representa a resposta de um recebimento de racao.
type FeedReceiptResponse struct {
	ID              uuid.UUID  `json:"id"`
	LoteID          uuid.UUID  `json:"lote_id"`
	TipoRacaoID     *uuid.UUID `json:"tipo_racao_id,omitempty"`
	TipoRacaoNome   string     `json:"tipo_racao_nome,omitempty"`
	QuantidadeKg    float64    `json:"quantidade_kg"`
	DataRecebimento time.Time  `json:"data_recebimento"`
	Fornecedor      *string    `json:"fornecedor,omitempty"`
	LoteRacao       *string    `json:"lote_racao,omitempty"`
	Movimento       string     `json:"movimento"`
	NFNumero        *string    `json:"nf_numero,omitempty"`
	NFSerie         *string    `json:"nf_serie,omitempty"`
	ContraparteNome *string    `json:"contraparte_nome,omitempty"`
	ContraparteCod  *string    `json:"contraparte_codigo,omitempty"`
	Observacao      *string    `json:"observacao,omitempty"`
	DocumentoFiscal *uuid.UUID `json:"documento_fiscal_id,omitempty"`
	CreatedAt       time.Time  `json:"created_at"`
}

// CreateFeedConsumptionRequest representa o payload de registro de consumo de racao.
type CreateFeedConsumptionRequest struct {
	Data         string     `json:"data" validate:"required"` // formato: YYYY-MM-DD
	QuantidadeKg float64    `json:"quantidade_kg" validate:"required,gt=0"`
	TipoRacaoID  *uuid.UUID `json:"tipo_racao_id,omitempty"` // racao consumida (opcional, D112)
}

// FeedConsumptionResponse representa a resposta de um consumo de racao.
type FeedConsumptionResponse struct {
	ID           uuid.UUID  `json:"id"`
	LoteID       uuid.UUID  `json:"lote_id"`
	Data         time.Time  `json:"data"`
	QuantidadeKg float64    `json:"quantidade_kg"`
	TipoRacaoID  *uuid.UUID `json:"tipo_racao_id,omitempty"`
	CreatedAt    time.Time  `json:"created_at"`
}

// SaldoRacaoResponse representa o saldo atual de racao de um lote.
type SaldoRacaoResponse struct {
	RecebidoTotalKg     float64  `json:"recebido_total_kg"`
	ConsumoTotalKg      float64  `json:"consumo_total_kg"`
	SaldoKg             float64  `json:"saldo_kg"`
	DiasEstoqueRestante *float64 `json:"dias_estoque_restante,omitempty"`
}
