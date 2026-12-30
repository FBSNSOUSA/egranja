package dto

import (
	"time"

	"github.com/google/uuid"
)

// WaterConsumptionResponse representa a resposta de um consumo de agua. O
// corpo do POST e o service.ConsumoAguaInput (litros ou leitura do
// hidrometro, D118).
type WaterConsumptionResponse struct {
	ID                  uuid.UUID  `json:"id"`
	LoteID              uuid.UUID  `json:"lote_id"`
	Data                time.Time  `json:"data"`
	QuantidadeLitros    *float64   `json:"quantidade_litros"`
	LeituraHidrometroM3 *float64   `json:"leitura_hidrometro_m3,omitempty"`
	LidoEm              *time.Time `json:"lido_em,omitempty"`
	TrocaHidrometro     bool       `json:"troca_hidrometro"`
	CreatedAt           time.Time  `json:"created_at"`
}
