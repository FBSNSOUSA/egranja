package dto

import (
	"time"

	"github.com/google/uuid"
)

// CreateLoteRequest representa o payload de criacao de um novo lote.
type CreateLoteRequest struct {
	GalpaoID          uuid.UUID `json:"galpao_id" validate:"required"`
	DataAlojamento    string    `json:"data_alojamento" validate:"required"`     // formato: YYYY-MM-DD
	DataPrevistaAbate string    `json:"data_prevista_abate" validate:"required"` // formato: YYYY-MM-DD
	Quantidade        int       `json:"quantidade" validate:"required,gt=0"`
	Tipo              string    `json:"tipo" validate:"required,oneof=Femea Macho Misto"`
	Linhagem          *string   `json:"linhagem,omitempty"`
	PesoInicialG      *float64  `json:"peso_inicial_g,omitempty" validate:"omitempty,gt=0"`
	// Justificativa para alojar antes do fim do vazio sanitario (I1).
	VazioJustificativa *string `json:"vazio_justificativa,omitempty" validate:"omitempty,max=2000"`
	// Identificacao na integradora (D102). Sem cama_ciclo, usa a do lote anterior + 1.
	CodigoIntegradora *string    `json:"codigo_integradora,omitempty" validate:"omitempty,max=40"`
	TecnicoID         *uuid.UUID `json:"tecnico_id,omitempty"`
	CamaCiclo         *int       `json:"cama_ciclo,omitempty" validate:"omitempty,gte=1,lte=99"`
}

// LoteResponse representa a resposta de um lote com dados basicos.
type LoteResponse struct {
	ID                uuid.UUID  `json:"id"`
	UsuarioID         uuid.UUID  `json:"usuario_id"`
	GalpaoID          uuid.UUID  `json:"galpao_id"`
	GalpaoNome        string     `json:"galpao_nome"`
	DataAlojamento    time.Time  `json:"data_alojamento"`
	DataPrevistaAbate time.Time  `json:"data_prevista_abate"`
	Quantidade        int        `json:"quantidade"`
	Tipo              string     `json:"tipo"`
	Linhagem          *string    `json:"linhagem,omitempty"`
	PesoInicialG      float64    `json:"peso_inicial_g"`
	Status            string     `json:"status"`
	DiasDeVida        int        `json:"dias_de_vida"`
	AvesVivas         int        `json:"aves_vivas"`
	UltimoPesoMedio   *float64   `json:"ultimo_peso_medio,omitempty"`
	MortalidadeTotal  int        `json:"mortalidade_total"`
	DataFinalizacao   *time.Time `json:"data_finalizacao,omitempty"`
	AvesEntregues     *int       `json:"aves_entregues,omitempty"`
	PesoEntregueG     *int64     `json:"peso_entregue_g,omitempty"`
	// Integradora (D102). IntervaloDias = dias de vazio desde a saida do lote anterior.
	CodigoIntegradora *string    `json:"codigo_integradora,omitempty"`
	TecnicoID         *uuid.UUID `json:"tecnico_id,omitempty"`
	TecnicoNome       *string    `json:"tecnico_nome,omitempty"`
	CamaCiclo         *int       `json:"cama_ciclo,omitempty"`
	IntervaloDias     *int       `json:"intervalo_dias,omitempty"`
	CreatedAt         time.Time  `json:"created_at"`
	UpdatedAt         time.Time  `json:"updated_at"`
	// Permissao e o papel de quem pediu (proprietario, editor, tecnico, visualizador,
	// operador). So vem no detalhe do lote; a UI usa para esconder acoes de escrita.
	Permissao string `json:"permissao,omitempty"`
	// ProdutorNome so vem na lista do tecnico (/tecnico/lotes), para agrupar por produtor.
	ProdutorNome string `json:"produtor_nome,omitempty"`
}

// LoteIndicadoresResponse representa os indicadores zootecnicos do lote.
// GPD, desvio, CA e IEP sao calculados na data da ultima pesagem (D21); o
// peso de hoje aparece so em projecao_peso. Pesos em gramas.
type LoteIndicadoresResponse struct {
	LoteID           uuid.UUID `json:"lote_id"`
	DataReferencia   time.Time `json:"data_referencia"` // "hoje" no fuso da granja (D27)
	Timezone         string    `json:"timezone"`
	DiasDeVida       int       `json:"dias_de_vida"`
	SemanaDeVida     int       `json:"semana_de_vida"`
	AvesVivas        int       `json:"aves_vivas"`
	AvesAlojadas     int       `json:"aves_alojadas"`
	MortalidadeTotal int       `json:"mortalidade_total"` // mortes + eliminacoes (D25)
	Mortes           int       `json:"mortes"`
	Eliminacoes      int       `json:"eliminacoes"`
	AvesRetiradas    int       `json:"aves_retiradas"` // consumo proprio (D113), fora da mortalidade
	MortesHoje       int       `json:"mortes_hoje"`
	MortalidadePct   float64   `json:"mortalidade_pct"`
	Viabilidade      float64   `json:"viabilidade"`
	// Mortalidade acumulada aceitavel na semana atual (tabela 5.6), para a cor.
	MortalidadeAceitavelPct float64 `json:"mortalidade_aceitavel_pct"`

	// Pesagem de referencia (D21)
	DataPesagem          *time.Time `json:"data_pesagem,omitempty"`
	IdadePesagem         *int       `json:"idade_pesagem,omitempty"`
	DiasDesdePesagem     *int       `json:"dias_desde_pesagem,omitempty"`
	UltimoPesoMedio      *float64   `json:"ultimo_peso_medio,omitempty"` // g
	PesoPadraoG          *float64   `json:"peso_padrao_g,omitempty"`     // padrao na idade da pesagem
	DesvioPesoPct        *float64   `json:"desvio_peso_pct,omitempty"`
	MetodoPesagem        *string    `json:"metodo_pesagem,omitempty"`
	CVPct                *float64   `json:"cv_pct,omitempty"`
	UniformidadePct      *float64   `json:"uniformidade_pct,omitempty"`
	CurvaReferencia      *string    `json:"curva_referencia,omitempty"` // ex.: "Cobb 500 - curva mista"
	CurvaStatus          *string    `json:"curva_status,omitempty"`     // "a validar"
	AvesVivasNaPesagem   *int       `json:"aves_vivas_na_pesagem,omitempty"`
	ViabilidadeNaPesagem *float64   `json:"viabilidade_na_pesagem,omitempty"`
	ConsumoAtePesagemKg  *float64   `json:"consumo_ate_pesagem_kg,omitempty"`

	// Indices zootecnicos
	GPD              *float64 `json:"gpd,omitempty"`               // Ganho de peso diario (g/dia)
	ICA              *float64 `json:"ica,omitempty"`               // CA = racao / peso vivo total (D20)
	IEA              *float64 `json:"iea,omitempty"`               // 1 / CA
	IEP              *float64 `json:"iep,omitempty"`               // GPD x Viab / (CA x 10)
	ClassificacaoIEP *string  `json:"classificacao_iep,omitempty"` // Ruim, Regular, Bom, Excelente

	// Racao
	ConsumoTotalRacaoKg   *float64 `json:"consumo_total_racao_kg,omitempty"`
	RecebidoTotalRacaoKg  *float64 `json:"recebido_total_racao_kg,omitempty"`
	SobraRacaoKg          *float64 `json:"sobra_racao_kg,omitempty"`
	SaldoRacaoKg          *float64 `json:"saldo_racao_kg,omitempty"`
	ConsumoMedioRecenteKg *float64 `json:"consumo_medio_recente_kg,omitempty"` // media dos ultimos 3 dias (D28)
	DiasEstoqueRacao      *float64 `json:"dias_estoque_racao,omitempty"`
	ConsumoRacaoPorAve    *float64 `json:"consumo_racao_por_ave,omitempty"` // kg/ave

	// Agua (ultimo dia registrado)
	DataAgua                  *time.Time `json:"data_agua,omitempty"`
	ConsumoAguaDiaL           *float64   `json:"consumo_agua_dia_l,omitempty"`
	ConsumoAguaMlAve          *float64   `json:"consumo_agua_ml_ave,omitempty"`
	RelacaoAguaRacao          *float64   `json:"relacao_agua_racao,omitempty"` // do dia (DOM-010)
	RelacaoAguaRacaoAcumulada *float64   `json:"relacao_agua_racao_acumulada,omitempty"`

	// Densidade (DOM-021)
	DensidadeAvesM2 *float64 `json:"densidade_aves_m2,omitempty"`
	DensidadeKgM2   *float64 `json:"densidade_kg_m2,omitempty"`

	// Projecao (REQ-003)
	ProjecaoPeso *ProjecaoPesoDTO `json:"projecao_peso,omitempty"`

	// Fechamento oficial (D22), so em lote finalizado. Tipo model.LoteFechamento.
	Fechamento interface{} `json:"fechamento,omitempty"`
}

// ProjecaoPesoDTO representa a projecao de peso do lote ate o abate.
type ProjecaoPesoDTO struct {
	PesoEstimadoG    float64   `json:"peso_estimado_g"` // na data prevista de abate
	DataEstimada     time.Time `json:"data_estimada"`
	DiasRestantes    int       `json:"dias_restantes"`
	GPDG             float64   `json:"gpd_g"`        // ritmo usado na projecao
	BaseCalculo      string    `json:"base_calculo"` // ritmo_entre_pesagens | gpd_desde_alojamento
	PesoHojeG        *float64  `json:"peso_hoje_g,omitempty"`
	PesoPadraoAbateG *float64  `json:"peso_padrao_abate_g,omitempty"`
	Mensagem         string    `json:"mensagem"`
}

// FinalizarLoteRequest representa o payload para finalizar um lote (D22, D26).
type FinalizarLoteRequest struct {
	DataFinalizacao string `json:"data_finalizacao" validate:"required"` // formato: YYYY-MM-DD
	// Omitidos (0) usam a soma dos romaneios do lote (I2, D22).
	AvesEntregues         int      `json:"aves_entregues" validate:"gte=0"`
	PesoEntregueG         int64    `json:"peso_entregue_g" validate:"gte=0"`
	SobraRacaoKg          *float64 `json:"sobra_racao_kg,omitempty" validate:"omitempty,gte=0"`
	TransferirSobra       bool     `json:"transferir_sobra,omitempty"`
	CarenciaJustificativa *string  `json:"justificativa_carencia,omitempty" validate:"omitempty,min=10,max=2000"`
}
