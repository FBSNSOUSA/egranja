package dto

import "github.com/google/uuid"

// PainelLoteDTO resume um lote no dashboard e no comparativo (REQ-005).
// Os indicadores vem de IndicadoresService.Calcular (D20-D22); pesos em gramas.
type PainelLoteDTO struct {
	LoteID           uuid.UUID `json:"lote_id"`
	GranjaID         uuid.UUID `json:"granja_id"`
	GranjaNome       string    `json:"granja_nome"`
	GalpaoID         uuid.UUID `json:"galpao_id"`
	GalpaoNome       string    `json:"galpao_nome"`
	Status           string    `json:"status"`
	DiasDeVida       int       `json:"dias_de_vida"`
	AvesAlojadas     int       `json:"aves_alojadas"`
	AvesVivas        int       `json:"aves_vivas"`
	MortalidadePct   float64   `json:"mortalidade_pct"`
	Viabilidade      float64   `json:"viabilidade"`
	ICA              *float64  `json:"ica,omitempty"`
	IEP              *float64  `json:"iep,omitempty"`
	ClassificacaoIEP *string   `json:"classificacao_iep,omitempty"`
	GPD              *float64  `json:"gpd,omitempty"`
	PesoMedioG       *float64  `json:"peso_medio_g,omitempty"`
	PesoPadraoG      *float64  `json:"peso_padrao_g,omitempty"`
	DesvioPesoPct    *float64  `json:"desvio_peso_pct,omitempty"`
	RankingIEP       *int      `json:"ranking_iep,omitempty"` // 1 = melhor IEP entre os lotes comparados
}

// GranjaPainelDTO agrega os lotes de uma granja (medias dos lotes que tem o indicador).
type GranjaPainelDTO struct {
	ID                 uuid.UUID       `json:"id"`
	Nome               string          `json:"nome"`
	Latitude           *float64        `json:"latitude,omitempty"`
	Longitude          *float64        `json:"longitude,omitempty"`
	TotalGalpaos       int             `json:"total_galpaos"`
	TotalLotes         int             `json:"total_lotes"`
	TotalLotesAtivos   int             `json:"total_lotes_ativos"`
	TotalAves          int             `json:"total_aves"`
	TotalAvesVivas     int             `json:"total_aves_vivas"`
	MortalidadePct     float64         `json:"mortalidade_pct"` // ponderada pelas aves alojadas
	ICAMedio           *float64        `json:"ica_medio,omitempty"`
	IEPMedio           *float64        `json:"iep_medio,omitempty"`
	GPDMedio           *float64        `json:"gpd_medio,omitempty"`
	DesvioPesoMedioPct *float64        `json:"desvio_peso_medio_pct,omitempty"`
	RankingIEP         *int            `json:"ranking_iep,omitempty"`
	Lotes              []PainelLoteDTO `json:"lotes"`
}

// DashboardConsolidadoResponse representa o dashboard consolidado de todas as granjas.
type DashboardConsolidadoResponse struct {
	TotalGranjas     int               `json:"total_granjas"`
	TotalGalpaos     int               `json:"total_galpaos"`
	TotalLotesAtivos int               `json:"total_lotes_ativos"`
	TotalAves        int               `json:"total_aves"`
	TotalAvesVivas   int               `json:"total_aves_vivas"`
	MortalidadeMedia float64           `json:"mortalidade_media"`
	ICAMedio         *float64          `json:"ica_medio,omitempty"`
	IEPMedio         *float64          `json:"iep_medio,omitempty"`
	GPDMedio         *float64          `json:"gpd_medio,omitempty"`
	Granjas          []GranjaPainelDTO `json:"granjas"`
}

// ComparativoGranjaResponse e o comparativo entre granjas e entre lotes,
// ambos ordenados por IEP decrescente (sem IEP por ultimo).
type ComparativoGranjaResponse struct {
	Granjas []GranjaPainelDTO `json:"granjas"`
	Lotes   []PainelLoteDTO   `json:"lotes"`
}
