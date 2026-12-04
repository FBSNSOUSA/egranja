package iacampo

import (
	"encoding/json"
	"time"

	"github.com/google/uuid"
)

// Tipos de captura (ordem de entrega: cama -> peso -> som).
const (
	TipoCama = "cama"
	TipoPeso = "peso"
	TipoSom  = "som"
)

// Status da captura.
const (
	StatusPendente    = "pendente"
	StatusProcessando = "processando"
	StatusProcessada  = "processada"
	StatusRejeitada   = "rejeitada"
	StatusErro        = "erro"
)

// Papeis do rotulador.
const (
	PapelProdutor    = "produtor"
	PapelTecnico     = "tecnico"
	PapelVeterinario = "veterinario"
)

// SeloBeta acompanha todo resultado exibido.
const SeloBeta = "estimado — Beta"

// TipoValido informa se o tipo de captura existe.
func TipoValido(t string) bool { return t == TipoCama || t == TipoPeso || t == TipoSom }

// ConfigGranja e o liga/desliga por granja.
type ConfigGranja struct {
	GranjaID       uuid.UUID  `gorm:"type:uuid;primaryKey" json:"granja_id"`
	CamaHabilitada bool       `json:"cama_habilitada"`
	PesoHabilitada bool       `json:"peso_habilitada"`
	SomHabilitada  bool       `json:"som_habilitada"`
	UpdatedBy      *uuid.UUID `gorm:"type:uuid" json:"updated_by,omitempty"`
	UpdatedAt      time.Time  `json:"updated_at"`
}

func (ConfigGranja) TableName() string { return "ia_campo_config" }

// Habilitado informa se o tipo esta ligado.
func (c ConfigGranja) Habilitado(tipo string) bool {
	switch tipo {
	case TipoCama:
		return c.CamaHabilitada
	case TipoPeso:
		return c.PesoHabilitada
	case TipoSom:
		return c.SomHabilitada
	}
	return false
}

// Captura e uma foto ou audio enviado para analise.
type Captura struct {
	ID          uuid.UUID       `gorm:"type:uuid;primaryKey" json:"id"`
	LoteID      uuid.UUID       `gorm:"type:uuid" json:"lote_id"`
	GalpaoID    uuid.UUID       `gorm:"type:uuid" json:"galpao_id"`
	GranjaID    uuid.UUID       `gorm:"type:uuid" json:"granja_id"`
	UsuarioID   *uuid.UUID      `gorm:"type:uuid" json:"usuario_id,omitempty"`
	MidiaID     *uuid.UUID      `gorm:"type:uuid" json:"midia_id,omitempty"`
	Tipo        string          `json:"tipo"`
	Regiao      *string         `json:"regiao,omitempty"`
	Metadados   json.RawMessage `gorm:"type:jsonb" json:"metadados"`
	Status      string          `json:"status"`
	Mensagem    *string         `json:"mensagem,omitempty"`
	CapturadoEm time.Time       `json:"capturado_em"`
	CreatedAt   time.Time       `json:"created_at"`
	UpdatedAt   time.Time       `json:"updated_at"`
}

func (Captura) TableName() string { return "ia_campo_capturas" }

// Job e um item da fila.
type Job struct {
	ID         uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()"`
	CapturaID  uuid.UUID  `gorm:"type:uuid"`
	Status     string     `gorm:"default:pendente"`
	Tentativas int        `gorm:"default:0"`
	ProximoEm  time.Time  `gorm:"default:now()"`
	LockedAt   *time.Time `gorm:"column:locked_at"`
	Erro       *string
	CreatedAt  time.Time
	UpdatedAt  time.Time
}

func (Job) TableName() string { return "ia_campo_jobs" }

// Resultado e a estimativa de uma captura.
type Resultado struct {
	ID              uuid.UUID       `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	CapturaID       uuid.UUID       `gorm:"type:uuid" json:"captura_id"`
	LoteID          uuid.UUID       `gorm:"type:uuid" json:"lote_id"`
	GalpaoID        uuid.UUID       `gorm:"type:uuid" json:"galpao_id"`
	Tipo            string          `json:"tipo"`
	Valor           *float64        `json:"valor"`
	ValorBruto      *float64        `json:"valor_bruto,omitempty"`
	ValorSecundario *float64        `json:"valor_secundario,omitempty"`
	IntervaloInf    *float64        `json:"intervalo_inf,omitempty"`
	IntervaloSup    *float64        `json:"intervalo_sup,omitempty"`
	Confianca       *float64        `json:"confianca,omitempty"`
	Modelo          string          `json:"modelo"`
	Detalhes        json.RawMessage `gorm:"type:jsonb" json:"detalhes"`
	MedidoEm        time.Time       `json:"medido_em"`
	CreatedAt       time.Time       `json:"created_at"`
}

func (Resultado) TableName() string { return "ia_campo_resultados" }

// Rotulo e a confirmacao ou correcao humana de uma captura.
type Rotulo struct {
	ID          uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	CapturaID   uuid.UUID  `gorm:"type:uuid" json:"captura_id"`
	RotuladorID *uuid.UUID `gorm:"type:uuid" json:"rotulador_id,omitempty"`
	Papel       string     `json:"papel"`
	Confirmado  bool       `json:"confirmado"`
	Valor       *float64   `json:"valor,omitempty"`
	Classe      *string    `json:"classe,omitempty"`
	Observacao  *string    `json:"observacao,omitempty"`
	CreatedAt   time.Time  `json:"created_at"`
	UpdatedAt   time.Time  `json:"updated_at"`
}

func (Rotulo) TableName() string { return "ia_campo_rotulos" }

// Alerta e um alerta da IA de campo (Beta).
type Alerta struct {
	ID          uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	LoteID      uuid.UUID  `gorm:"type:uuid" json:"lote_id"`
	GalpaoID    uuid.UUID  `gorm:"type:uuid" json:"galpao_id"`
	Tipo        string     `json:"tipo"`
	Prioridade  string     `json:"prioridade"`
	Mensagem    string     `json:"mensagem"`
	Valor       *float64   `json:"valor,omitempty"`
	Limite      *float64   `json:"limite,omitempty"`
	Estado      string     `json:"estado"`
	FeedbackPor *uuid.UUID `gorm:"type:uuid" json:"feedback_por,omitempty"`
	ChaveDedup  string     `json:"-"`
	CreatedAt   time.Time  `json:"created_at"`
}

func (Alerta) TableName() string { return "ia_campo_alertas" }
