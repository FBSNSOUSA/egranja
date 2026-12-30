package dto

import (
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
	"github.com/google/uuid"
)

// CreateVacinacaoRequest representa o payload de registro de vacinacao (e o
// payload da entidade vacinacao do sync). D105: local, origem, dose,
// fabricante e tipo de produto.
type CreateVacinacaoRequest struct {
	Data             string     `json:"data" validate:"required"` // formato: YYYY-MM-DD
	Vacina           string     `json:"vacina" validate:"required,max=200"`
	LoteProduto      *string    `json:"lote_produto,omitempty" validate:"omitempty,max=100"`
	ViaAdministracao *string    `json:"via_administracao,omitempty" validate:"omitempty,max=50"`
	Responsavel      *string    `json:"responsavel,omitempty" validate:"omitempty,max=200"`
	Observacao       *string    `json:"observacao,omitempty" validate:"omitempty,max=2000"`
	Local            string     `json:"local,omitempty" validate:"omitempty,oneof=incubatorio campo"`
	LoteOrigemID     *uuid.UUID `json:"lote_origem_id,omitempty"`
	Dose             *string    `json:"dose,omitempty" validate:"omitempty,max=60"`
	Fabricante       *string    `json:"fabricante,omitempty" validate:"omitempty,max=120"`
	TipoProduto      string     `json:"tipo_produto,omitempty" validate:"omitempty,oneof=vacina probiotico outro"`
}

// VacinacaoResponse representa a resposta de um registro de vacinacao.
type VacinacaoResponse struct {
	ID               uuid.UUID  `json:"id"`
	LoteID           uuid.UUID  `json:"lote_id"`
	Data             time.Time  `json:"data"`
	Vacina           string     `json:"vacina"`
	LoteProduto      *string    `json:"lote_produto,omitempty"`
	ViaAdministracao *string    `json:"via_administracao,omitempty"`
	Responsavel      *string    `json:"responsavel,omitempty"`
	Observacao       *string    `json:"observacao,omitempty"`
	Local            string     `json:"local"`
	LoteOrigemID     *uuid.UUID `json:"lote_origem_id,omitempty"`
	Dose             *string    `json:"dose,omitempty"`
	Fabricante       *string    `json:"fabricante,omitempty"`
	TipoProduto      string     `json:"tipo_produto"`
	CreatedAt        time.Time  `json:"created_at"`
}

// MedicamentoResponse representa a resposta de um registro de medicamento. O
// corpo do POST e o sanidade.MedicamentoInput (D121).
type MedicamentoResponse struct {
	ID                  uuid.UUID  `json:"id"`
	LoteID              uuid.UUID  `json:"lote_id"`
	DataInicio          time.Time  `json:"data_inicio"`
	DataFim             *time.Time `json:"data_fim,omitempty"`
	Medicamento         string     `json:"medicamento"`
	Dosagem             *string    `json:"dosagem,omitempty"`
	Via                 *string    `json:"via,omitempty"`
	PeriodoCarenciaDias *int       `json:"periodo_carencia_dias,omitempty"`
	Responsavel         *string    `json:"responsavel,omitempty"`
	Observacao          *string    `json:"observacao,omitempty"`
	Quantidade          *float64   `json:"quantidade,omitempty"`
	Unidade             *string    `json:"unidade,omitempty"`
	Partida             *string    `json:"partida,omitempty"`
	Validade            *time.Time `json:"validade,omitempty"`
	VeterinarioID       *uuid.UUID `json:"veterinario_id,omitempty"`
	VeterinarioNome     *string    `json:"veterinario_nome,omitempty"`
	VeterinarioCRMV     *string    `json:"veterinario_crmv,omitempty"`
	Prescricao          *string    `json:"prescricao,omitempty"`
	EmCarencia          bool       `json:"em_carencia"`
	// LiberacaoEm = data de termino + carencia (D26); nulo em tratamento.
	LiberacaoEm *time.Time `json:"liberacao_em,omitempty"`
	// ValidadeVencida: o produto venceu antes do fim da administracao (D121).
	ValidadeVencida bool      `json:"validade_vencida"`
	CreatedAt       time.Time `json:"created_at"`
}

// CreateVisitanteRequest representa o payload de registro de visitante.
// O documento e guardado mascarado (D62): so os ultimos 4 caracteres.
type CreateVisitanteRequest struct {
	Nome              string  `json:"nome" validate:"required,max=200"`
	Documento         *string `json:"documento,omitempty" validate:"omitempty,max=50"`
	Origem            *string `json:"origem,omitempty" validate:"omitempty,max=200"`
	Motivo            *string `json:"motivo,omitempty" validate:"omitempty,max=200"`
	UltimoContatoAves *string `json:"ultimo_contato_aves,omitempty"` // formato: YYYY-MM-DD
	PlacaVeiculo      *string `json:"placa_veiculo,omitempty" validate:"omitempty,max=20"`
	DataEntrada       string  `json:"data_entrada" validate:"required"` // formato: YYYY-MM-DDTHH:MM:SS
	Observacao        *string `json:"observacao,omitempty"`
}

// VisitanteResponse representa a resposta de um registro de visitante.
// Documento sempre mascarado; a placa so aparece inteira para dono e editor.
type VisitanteResponse struct {
	ID                uuid.UUID  `json:"id"`
	GranjaID          uuid.UUID  `json:"granja_id"`
	Nome              string     `json:"nome"`
	Documento         *string    `json:"documento,omitempty"`
	Origem            *string    `json:"origem,omitempty"`
	Motivo            *string    `json:"motivo,omitempty"`
	UltimoContatoAves *time.Time `json:"ultimo_contato_aves,omitempty"`
	PlacaVeiculo      *string    `json:"placa_veiculo,omitempty"`
	DataEntrada       time.Time  `json:"data_entrada"`
	DataSaida         *time.Time `json:"data_saida,omitempty"`
	Observacao        *string    `json:"observacao,omitempty"`
	CreatedAt         time.Time  `json:"created_at"`
	// Alerta48h: entrou com menos de 48 h desde o contato com outras aves.
	Alerta48h         bool     `json:"alerta_48h"`
	HorasDesdeContato *float64 `json:"horas_desde_contato,omitempty"`
	// Mascarado informa que a placa foi ocultada para o papel de quem consulta.
	Mascarado bool `json:"mascarado"`
}

// GTAResumoResponse e o retorno de GET /lotes/:id/gta.
type GTAResumoResponse struct {
	LoteID            uuid.UUID              `json:"lote_id"`
	Galpao            string                 `json:"galpao"`
	DataAlojamento    string                 `json:"data_alojamento"`
	DataPrevistaAbate string                 `json:"data_prevista_abate"`
	Tipo              string                 `json:"tipo"`
	Linhagem          *string                `json:"linhagem,omitempty"`
	AvesAlojadas      int                    `json:"aves_alojadas"`
	AvesVivas         int                    `json:"aves_vivas"`
	EmCarencia        bool                   `json:"em_carencia"`
	Carencia          []sanidade.Medicamento `json:"carencia"`
	Vacinacoes        []VacinacaoResponse    `json:"vacinacoes"`
	Medicamentos      []MedicamentoResponse  `json:"medicamentos"`
	Gtas              []sanidade.GTA         `json:"gtas"`
}

// BiosseguranciaRequest e o checklist de biosseguridade da granja.
type BiosseguridadeRequest struct {
	Data       string                           `json:"data" validate:"required"` // YYYY-MM-DD
	Itens      []sanidade.RespostaBiosseguranca `json:"itens" validate:"required,min=1,dive"`
	Observacao *string                          `json:"observacao,omitempty"`
}

// ProgramarVacinaRequest agenda uma vacina.
type ProgramarVacinaRequest struct {
	Vacina       string `json:"vacina" validate:"required,max=200"`
	DataPrevista string `json:"data_prevista" validate:"required"` // YYYY-MM-DD
}

// CausaMortalidadeResponse e uma causa da lista unica (D25).
type CausaMortalidadeResponse struct {
	Codigo       string `json:"codigo"`
	Nome         string `json:"nome"`
	GrupoFicha   string `json:"grupo_ficha"`   // natural | locomotor | refugo_caquetico | outros (D110)
	TiposAceitos string `json:"tipos_aceitos"` // natural | eliminado | ambos
}
