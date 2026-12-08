package cobranca

import (
	"database/sql/driver"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"time"

	"github.com/google/uuid"
)

// Data e uma data civil (coluna DATE) serializada como "AAAA-MM-DD".
type Data struct{ time.Time }

// NovaData cria uma Data a partir de um instante (dia civil UTC).
func NovaData(t time.Time) Data { return Data{dia(t)} }

// PData devolve um ponteiro para a Data.
func PData(t time.Time) *Data { d := NovaData(t); return &d }

// MarshalJSON grava "AAAA-MM-DD".
func (d Data) MarshalJSON() ([]byte, error) {
	return []byte(`"` + d.Format("2006-01-02") + `"`), nil
}

// UnmarshalJSON le "AAAA-MM-DD".
func (d *Data) UnmarshalJSON(b []byte) error {
	var s string
	if err := json.Unmarshal(b, &s); err != nil {
		return err
	}
	t, err := time.Parse("2006-01-02", s)
	if err != nil {
		return err
	}
	d.Time = t
	return nil
}

// Scan le do banco.
func (d *Data) Scan(v interface{}) error {
	switch t := v.(type) {
	case time.Time:
		d.Time = dia(t)
		return nil
	case nil:
		d.Time = time.Time{}
		return nil
	}
	return fmt.Errorf("data: tipo %T", v)
}

// Value grava no banco.
func (d Data) Value() (driver.Value, error) { return d.Format("2006-01-02"), nil }

// Plano e um plano por faixa de galpoes (max_galpoes nil = ilimitado).
type Plano struct {
	ID            uuid.UUID `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	Codigo        string    `json:"codigo"`
	Nome          string    `json:"nome"`
	Descricao     string    `json:"descricao"`
	MaxGalpoes    *int      `json:"max_galpoes"`
	PrecoCentavos int64     `json:"preco_centavos"`
	TrialDias     int       `json:"trial_dias"`
	Ativo         bool      `json:"ativo"`
	Ordem         int       `json:"ordem"`
}

// TableName da tabela.
func (Plano) TableName() string { return "planos" }

func (p Plano) faixa() PlanoFaixa {
	return PlanoFaixa{ID: p.ID.String(), MaxGalpoes: p.MaxGalpoes, Preco: p.PrecoCentavos, Ordem: p.Ordem}
}

// FaixaTexto descreve a faixa ("até 5 galpões" ou "galpões ilimitados").
func (p Plano) FaixaTexto() string {
	if p.MaxGalpoes == nil {
		return "galpões ilimitados"
	}
	return "até " + plural(*p.MaxGalpoes, "galpão", "galpões")
}

// Assinatura e a assinatura de um pagador.
type Assinatura struct {
	ID               uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()"`
	PagadorTipo      string     `gorm:"column:pagador_tipo"`
	UsuarioID        *uuid.UUID `gorm:"type:uuid"`
	OrganizacaoID    *uuid.UUID `gorm:"type:uuid"`
	PlanoID          uuid.UUID  `gorm:"type:uuid"`
	Status           string
	FormaPagamento   string
	TrialAte         *Data `gorm:"type:date"`
	PeriodoInicio    *Data `gorm:"type:date"`
	PeriodoFim       *Data `gorm:"type:date"`
	CarenciaAte      *Data `gorm:"type:date"`
	CanceladaEm      *time.Time
	Gateway          *string
	GatewayClienteID *string
	CreatedAt        time.Time `gorm:"default:now()"`
	UpdatedAt        time.Time `gorm:"default:now()"`
}

// TableName da tabela.
func (Assinatura) TableName() string { return "assinaturas" }

// AssinaturaResumo e a assinatura na resposta da API.
type AssinaturaResumo struct {
	ID             uuid.UUID  `json:"id"`
	Status         string     `json:"status"`
	FormaPagamento string     `json:"forma_pagamento"`
	TrialAte       *Data      `json:"trial_ate,omitempty"`
	PeriodoFim     *Data      `json:"periodo_fim,omitempty"`
	CarenciaAte    *Data      `json:"carencia_ate,omitempty"`
	CanceladaEm    *time.Time `json:"cancelada_em,omitempty"`
}

func (a *Assinatura) resumo() *AssinaturaResumo {
	if a == nil {
		return nil
	}
	return &AssinaturaResumo{ID: a.ID, Status: a.Status, FormaPagamento: a.FormaPagamento,
		TrialAte: a.TrialAte, PeriodoFim: a.PeriodoFim, CarenciaAte: a.CarenciaAte, CanceladaEm: a.CanceladaEm}
}

// ItemFatura e uma linha da fatura (no patrocinio, um por produtor).
type ItemFatura struct {
	Descricao     string `json:"descricao"`
	ProdutorNome  string `json:"produtor_nome,omitempty"`
	Galpoes       *int   `json:"galpoes,omitempty"`
	ValorCentavos *int64 `json:"valor_centavos,omitempty"`
}

// Itens e a lista de itens gravada em JSONB.
type Itens []ItemFatura

// Scan le o JSONB.
func (it *Itens) Scan(v interface{}) error {
	var b []byte
	switch t := v.(type) {
	case []byte:
		b = t
	case string:
		b = []byte(t)
	case nil:
		*it = nil
		return nil
	default:
		return fmt.Errorf("itens: tipo %T", v)
	}
	return json.Unmarshal(b, it)
}

// Value grava o JSONB como texto.
func (it Itens) Value() (driver.Value, error) {
	if it == nil {
		return "[]", nil
	}
	b, err := json.Marshal(it)
	return string(b), err
}

// Fatura e uma fatura de assinatura.
type Fatura struct {
	ID                uuid.UUID  `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	AssinaturaID      uuid.UUID  `gorm:"type:uuid" json:"-"`
	Competencia       Data       `gorm:"type:date" json:"competencia"`
	PeriodoInicio     Data       `gorm:"type:date" json:"periodo_inicio"`
	PeriodoFim        Data       `gorm:"type:date" json:"periodo_fim"`
	ValorCentavos     int64      `json:"valor_centavos"`
	Vencimento        Data       `gorm:"type:date" json:"vencimento"`
	Status            string     `json:"status"`
	FormaPagamento    string     `json:"forma_pagamento"`
	Descricao         string     `json:"descricao"`
	Itens             Itens      `gorm:"type:jsonb" json:"itens"`
	Gateway           *string    `json:"-"`
	GatewayCobrancaID *string    `json:"-"`
	LinkPagamento     *string    `json:"link_pagamento,omitempty"`
	BoletoURL         *string    `json:"boleto_url,omitempty"`
	LinhaDigitavel    *string    `json:"linha_digitavel,omitempty"`
	PixCopiaCola      *string    `json:"pix_copia_cola,omitempty"`
	PixQRCodeBase64   *string    `gorm:"column:pix_qrcode_base64" json:"pix_qrcode_base64,omitempty"`
	PagaEm            *time.Time `json:"paga_em,omitempty"`
	NFSeStatus        string     `gorm:"column:nfse_status" json:"nfse_status"`
	NFSeID            *string    `gorm:"column:nfse_id" json:"-"`
	NFSeURL           *string    `gorm:"column:nfse_url" json:"nfse_url,omitempty"`
	CreatedAt         time.Time  `gorm:"default:now()" json:"created_at"`
	UpdatedAt         time.Time  `gorm:"default:now()" json:"-"`

	// Calculados na resposta.
	Vencida     bool   `gorm:"-" json:"vencida"`
	PagadorNome string `gorm:"-" json:"pagador_nome"`
	// Simulavel: so em desenvolvimento com o gateway fake, fatura pendente
	// (o app mostra "Simular pagamento").
	Simulavel bool `gorm:"-" json:"simulavel,omitempty"`
	// AmbienteTeste: o gateway nao cobra de verdade (fake ou sandbox do Asaas);
	// o app avisa que boleto e Pix sao de exemplo.
	AmbienteTeste bool `gorm:"-" json:"ambiente_teste,omitempty"`
}

// TableName da tabela.
func (Fatura) TableName() string { return "faturas" }

// Status de fatura.
const (
	FaturaPendente  = "pendente"
	FaturaPaga      = "paga"
	FaturaCancelada = "cancelada"
	FaturaEstornada = "estornada"
)

// Parametros sao os ajustes de cobranca do admin.
type Parametros struct {
	CarenciaInadimplenciaDias int        `json:"carencia_inadimplencia_dias"`
	CarenciaPatrocinioDias    int        `json:"carencia_patrocinio_dias"`
	DiasVencimento            int        `json:"dias_vencimento"`
	TrialPlanoID              *uuid.UUID `json:"trial_plano_id"`
	Gateway                   string     `gorm:"-" json:"gateway"`
}

// Pagador identifica quem paga (produtor, tecnico ou organizacao).
type Pagador struct {
	Tipo          string
	UsuarioID     *uuid.UUID
	OrganizacaoID *uuid.UUID
}

// Tipos de pagador.
const (
	PagadorProdutor    = "produtor"
	PagadorTecnico     = "tecnico"
	PagadorOrganizacao = "organizacao"
)

// PagadorUsuario monta o pagador de um usuario.
func PagadorUsuario(tipo string, id uuid.UUID) Pagador { return Pagador{Tipo: tipo, UsuarioID: &id} }

// PagadorOrg monta o pagador de uma organizacao.
func PagadorOrg(id uuid.UUID) Pagador { return Pagador{Tipo: PagadorOrganizacao, OrganizacaoID: &id} }

// Erro e uma recusa de regra de negocio com codigo da API.
type Erro struct {
	Status  int
	Code    string
	Message string
	Details map[string]interface{}
}

func (e *Erro) Error() string { return e.Code + ": " + e.Message }

func negocio(status int, code, msg string) *Erro {
	return &Erro{Status: status, Code: code, Message: msg}
}

// ErrNaoEncontrado: recurso inexistente ou sem acesso (404, sem revelar).
var ErrNaoEncontrado = negocio(http.StatusNotFound, "NOT_FOUND", "Recurso não encontrado.")

// ComoErro extrai *Erro.
func ComoErro(err error) (*Erro, bool) {
	var e *Erro
	ok := errors.As(err, &e)
	return e, ok
}
