package model

import (
	"time"

	"encoding/json"
	"github.com/google/uuid"
)

// Midia e um objeto no storage S3, sempre ligado a um lote (SEC-016).
type Midia struct {
	ID           uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	UsuarioID    uuid.UUID  `gorm:"type:uuid;not null" json:"usuario_id"`
	LoteID       *uuid.UUID `gorm:"type:uuid" json:"lote_id,omitempty"`   // midia de lote (chat, mortalidade, checklist, ia_campo)
	GranjaID     *uuid.UUID `gorm:"type:uuid" json:"granja_id,omitempty"` // midia de granja (foto, biosseguranca)
	Contexto     string     `gorm:"type:varchar(20);not null" json:"contexto"`
	ObjectKey    string     `gorm:"type:text;not null" json:"-"`
	ContentType  string     `gorm:"type:varchar(100);not null" json:"content_type"`
	Tamanho      int64      `gorm:"not null" json:"tamanho"`
	Status       string     `gorm:"type:varchar(12);not null;default:pendente" json:"status"`
	CreatedAt    time.Time  `gorm:"not null" json:"created_at"`
	ConfirmadoEm *time.Time `json:"confirmado_em,omitempty"`
}

func (Midia) TableName() string { return "midias" }

// Notificacao e um item da central de notificacoes (D42).
type Notificacao struct {
	ID          uuid.UUID       `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	UsuarioID   uuid.UUID       `gorm:"type:uuid;not null" json:"usuario_id"`
	Tipo        string          `gorm:"type:varchar(40);not null" json:"tipo"`
	Prioridade  string          `gorm:"type:varchar(10);not null" json:"prioridade"`
	Titulo      string          `gorm:"type:varchar(200);not null" json:"titulo"`
	Corpo       string          `gorm:"type:text;not null" json:"corpo"`
	Dados       json.RawMessage `gorm:"type:jsonb;not null" json:"dados"`
	PushStatus  string          `gorm:"type:varchar(12);not null" json:"push_status"`
	EmailStatus string          `gorm:"type:varchar(12);not null" json:"email_status"`
	LidaEm      *time.Time      `json:"lida_em"`
	CreatedAt   time.Time       `gorm:"not null" json:"created_at"`
}

func (Notificacao) TableName() string { return "notificacoes" }

// NotificacaoPreferencia guarda os canais escolhidos para um tipo.
type NotificacaoPreferencia struct {
	UsuarioID uuid.UUID `gorm:"type:uuid;primaryKey" json:"-"`
	Tipo      string    `gorm:"type:varchar(40);primaryKey" json:"tipo"`
	Push      bool      `gorm:"not null" json:"push"`
	Email     bool      `gorm:"not null" json:"email"`
	UpdatedAt time.Time `gorm:"not null" json:"updated_at"`
}

func (NotificacaoPreferencia) TableName() string { return "notificacao_preferencias" }

// NtfyAssinatura liga o usuario ao topico e ao usuario so-leitura do ntfy.
type NtfyAssinatura struct {
	UsuarioID     uuid.UUID  `gorm:"type:uuid;primaryKey"`
	Topico        string     `gorm:"type:varchar(64);not null"`
	NtfyUsuario   string     `gorm:"type:varchar(64);not null"`
	TokenExpiraEm *time.Time `gorm:""`
	CreatedAt     time.Time  `gorm:"not null"`
	UpdatedAt     time.Time  `gorm:"not null"`
}

func (NtfyAssinatura) TableName() string { return "ntfy_assinaturas" }

// IoTGateway e um gateway autorizado a enviar leituras de um galpao (D45).
type IoTGateway struct {
	ID              uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	GalpaoID        uuid.UUID  `gorm:"type:uuid;not null" json:"galpao_id"`
	Nome            string     `gorm:"type:varchar(100);not null" json:"nome"`
	APIKeyPrefixo   string     `gorm:"column:api_key_prefixo;type:varchar(16);not null" json:"api_key_prefixo"`
	APIKeyHash      string     `gorm:"column:api_key_hash;type:varchar(64);not null" json:"-"`
	MQTTUsuario     *string    `gorm:"column:mqtt_usuario;type:varchar(64)" json:"mqtt_usuario,omitempty"`
	Ativo           bool       `gorm:"not null;default:true" json:"ativo"`
	UltimoContatoEm *time.Time `json:"ultimo_contato_em,omitempty"`
	CriadoPor       *uuid.UUID `gorm:"type:uuid" json:"-"`
	CreatedAt       time.Time  `gorm:"not null" json:"created_at"`
	UpdatedAt       time.Time  `gorm:"not null" json:"updated_at"`
}

func (IoTGateway) TableName() string { return "iot_gateways" }

// IoTSensor e o estado de um tipo de sensor no galpao.
type IoTSensor struct {
	ID                 uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	GalpaoID           uuid.UUID  `gorm:"type:uuid;not null" json:"galpao_id"`
	GatewayID          *uuid.UUID `gorm:"type:uuid" json:"gateway_id,omitempty"`
	Tipo               string     `gorm:"type:varchar(30);not null" json:"tipo"`
	IntervaloEsperadoS int        `gorm:"column:intervalo_esperado_s;not null;default:300" json:"intervalo_esperado_s"`
	UltimaLeituraEm    *time.Time `json:"ultima_leitura_em,omitempty"`
	UltimoValor        *float64   `gorm:"type:numeric(12,3)" json:"ultimo_valor,omitempty"`
	BateriaPct         *int       `gorm:"type:smallint" json:"bateria_pct,omitempty"`
	Status             string     `gorm:"type:varchar(12);not null;default:desconhecido" json:"status"`
	CreatedAt          time.Time  `gorm:"not null" json:"created_at"`
	UpdatedAt          time.Time  `gorm:"not null" json:"updated_at"`
}

func (IoTSensor) TableName() string { return "iot_sensores" }

// IoTAlerta e um alerta de sensor com estado (aberto/fechado).
type IoTAlerta struct {
	ID            uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	GalpaoID      uuid.UUID  `gorm:"type:uuid;not null" json:"galpao_id"`
	SensorTipo    string     `gorm:"type:varchar(30);not null" json:"sensor_tipo"`
	Regra         string     `gorm:"type:varchar(20);not null" json:"regra"`
	Valor         *float64   `gorm:"type:numeric(12,3)" json:"valor,omitempty"`
	Limite        *float64   `gorm:"type:numeric(12,3)" json:"limite,omitempty"`
	Mensagem      string     `gorm:"type:text;not null" json:"mensagem"`
	AbertoEm      time.Time  `gorm:"not null" json:"aberto_em"`
	UltimoAvisoEm *time.Time `json:"ultimo_aviso_em,omitempty"`
	FechadoEm     *time.Time `json:"fechado_em,omitempty"`
}

func (IoTAlerta) TableName() string { return "iot_alertas" }

// ClimaAlerta e um alerta meteorologico gerado pelo scheduler.
type ClimaAlerta struct {
	ID           uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	GranjaID     uuid.UUID  `gorm:"type:uuid;not null" json:"granja_id"`
	Tipo         string     `gorm:"type:varchar(30);not null" json:"tipo"`
	Data         time.Time  `gorm:"type:date;not null" json:"data"`
	Severidade   string     `gorm:"type:varchar(10);not null" json:"severidade"`
	Mensagem     string     `gorm:"type:text;not null" json:"mensagem"`
	Valor        *float64   `gorm:"type:numeric(8,2)" json:"valor,omitempty"`
	Limite       *float64   `gorm:"type:numeric(8,2)" json:"limite,omitempty"`
	NotificadoEm *time.Time `json:"notificado_em,omitempty"`
	CreatedAt    time.Time  `gorm:"not null" json:"created_at"`
}

func (ClimaAlerta) TableName() string { return "clima_alertas" }
