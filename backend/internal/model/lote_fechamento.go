package model

import (
	"time"

	"github.com/google/uuid"
)

// LoteFechamento e o snapshot dos indicadores oficiais do lote no fechamento
// (D22): aves e peso entregues, consumo liquido (recebida - sobra), CA e IEP.
type LoteFechamento struct {
	LoteID                uuid.UUID  `gorm:"type:uuid;primaryKey" json:"lote_id"`
	DataFechamento        time.Time  `gorm:"type:date;not null" json:"data_fechamento"`
	IdadeDias             int        `gorm:"not null" json:"idade_dias"`
	AvesAlojadas          int        `gorm:"not null" json:"aves_alojadas"`
	AvesEntregues         int        `gorm:"not null" json:"aves_entregues"`
	MortalidadeRegistrada int        `gorm:"not null" json:"mortalidade_registrada"`
	PesoEntregueG         int64      `gorm:"not null" json:"peso_entregue_g"`
	PesoMedioEntregueG    float64    `gorm:"type:numeric(10,2);not null" json:"peso_medio_entregue_g"`
	RacaoRecebidaKg       float64    `gorm:"type:numeric(14,3);not null" json:"racao_recebida_kg"`
	SobraRacaoKg          float64    `gorm:"type:numeric(14,3);not null" json:"sobra_racao_kg"`
	ConsumoLiquidoKg      float64    `gorm:"type:numeric(14,3);not null" json:"consumo_liquido_kg"`
	ViabilidadePct        float64    `gorm:"type:numeric(6,2);not null" json:"viabilidade_pct"`
	MortalidadePct        float64    `gorm:"type:numeric(6,2);not null" json:"mortalidade_pct"`
	GPDG                  *float64   `gorm:"column:gpd_g;type:numeric(8,2)" json:"gpd_g,omitempty"`
	CA                    *float64   `gorm:"column:ca;type:numeric(6,3)" json:"ca,omitempty"`
	IEA                   *float64   `gorm:"column:iea;type:numeric(6,3)" json:"iea,omitempty"`
	IEP                   *float64   `gorm:"column:iep;type:numeric(8,1)" json:"iep,omitempty"`
	ClassificacaoIEP      *string    `gorm:"column:classificacao_iep;type:varchar(20)" json:"classificacao_iep,omitempty"`
	DensidadeKgM2         *float64   `gorm:"column:densidade_kg_m2;type:numeric(8,2)" json:"densidade_kg_m2,omitempty"`
	CarenciaJustificativa *string    `gorm:"type:text" json:"carencia_justificativa,omitempty"`
	FinalizadoPor         *uuid.UUID `gorm:"type:uuid" json:"finalizado_por,omitempty"`
	CreatedAt             time.Time  `gorm:"not null;default:now()" json:"created_at"`
}

func (LoteFechamento) TableName() string { return "lote_fechamentos" }

// AlertaRegistro e um alerta gravado (historico por lote, §4.10).
type AlertaRegistro struct {
	ID                 uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	LoteID             uuid.UUID  `gorm:"type:uuid;not null" json:"lote_id"`
	Tipo               string     `gorm:"type:varchar(40);not null" json:"tipo"`
	Prioridade         string     `gorm:"type:varchar(10);not null" json:"prioridade"`
	Condicao           string     `gorm:"type:text;not null" json:"condicao"`
	Mensagem           string     `gorm:"type:text;not null" json:"mensagem"`
	Valor              *float64   `gorm:"type:numeric(14,3)" json:"valor,omitempty"`
	Limite             *float64   `gorm:"type:numeric(14,3)" json:"limite,omitempty"`
	DiasDeVida         int        `json:"dias_de_vida"`
	Status             string     `gorm:"type:varchar(10);not null;default:ativo" json:"status"`
	PrimeiraOcorrencia time.Time  `gorm:"not null;default:now()" json:"primeira_ocorrencia"`
	UltimaOcorrencia   time.Time  `gorm:"not null;default:now()" json:"ultima_ocorrencia"`
	ResolvidoEm        *time.Time `json:"resolvido_em,omitempty"`
	NotificadoEm       *time.Time `json:"notificado_em,omitempty"`
	CreatedAt          time.Time  `gorm:"not null;default:now()" json:"created_at"`
}

func (AlertaRegistro) TableName() string { return "alertas" }
