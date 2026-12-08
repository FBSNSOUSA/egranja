package cobranca

import (
	"context"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"errors"
	"net/http"
	"time"
)

// Formas de pagamento.
const (
	FormaPix        = "pix"
	FormaBoleto     = "boleto"
	FormaCartao     = "cartao"
	FormaIndefinida = "indefinida"
)

// Cliente e o pagador cadastrado no gateway.
type Cliente struct {
	Nome       string
	Email      string
	Telefone   string
	CpfCnpj    string
	Referencia string // id do pagador no Granjex
}

// NovaCobranca e o pedido de cobranca avulsa de uma fatura. A recorrencia e
// feita pelo Granjex (job de ciclo), uma cobranca por fatura (D87): assim o
// valor consolidado do patrocinio pode mudar a cada ciclo.
type NovaCobranca struct {
	ClienteID     string
	ValorCentavos int64
	Vencimento    time.Time
	Forma         string
	Descricao     string
	Referencia    string // id da fatura
}

// CobrancaGateway e o retrato da cobranca no gateway (dados da segunda via).
type CobrancaGateway struct {
	ID              string
	Status          string
	LinkPagamento   string
	BoletoURL       string
	LinhaDigitavel  string
	PixCopiaCola    string
	PixQRCodeBase64 string
}

// EventoWebhook e o evento normalizado do gateway.
type EventoWebhook struct {
	ID         string // identificador do evento (idempotencia)
	Tipo       string
	CobrancaID string
	Referencia string // id da fatura (externalReference)
	Pago       bool
	Vencido    bool
	Cancelado  bool
	Estornado  bool
	PagoEm     *time.Time
}

// PedidoNFSe pede a NFS-e de uma cobranca paga.
type PedidoNFSe struct {
	CobrancaID    string
	ValorCentavos int64
	Descricao     string
	Referencia    string
}

// NFSe e o retorno do agendamento da nota.
type NFSe struct {
	ID     string
	Status string // agendada | emitida | erro
	URL    string
}

// Gateway e a fronteira trocavel com o provedor de pagamento (D85). Asaas e o
// primeiro; o fake atende desenvolvimento e testes.
type Gateway interface {
	Nome() string
	// RequerDocumento informa se o cliente precisa de CPF/CNPJ valido.
	RequerDocumento() bool
	CriarCliente(ctx context.Context, c Cliente) (string, error)
	CriarCobranca(ctx context.Context, c NovaCobranca) (*CobrancaGateway, error)
	ConsultarCobranca(ctx context.Context, id string) (*CobrancaGateway, error)
	CancelarCobranca(ctx context.Context, id string) error
	AgendarNFSe(ctx context.Context, p PedidoNFSe) (*NFSe, error)
	// VerificarWebhook confere o token do webhook (tempo constante).
	VerificarWebhook(h http.Header) bool
	InterpretarWebhook(body []byte) (*EventoWebhook, error)
}

// ErrGateway embrulha falhas do provedor (mensagem segura para o log).
var ErrGateway = errors.New("falha no gateway de pagamento")

func tokenIgual(recebido, esperado string) bool {
	if esperado == "" || recebido == "" {
		return false
	}
	return subtle.ConstantTimeCompare([]byte(recebido), []byte(esperado)) == 1
}

// idEvento usa o id do evento ou, sem ele, o SHA-256 do corpo.
func idEvento(id string, body []byte) string {
	if id != "" {
		return id
	}
	h := sha256.Sum256(body)
	return "sha256:" + hex.EncodeToString(h[:])
}

// GatewayDeTeste informa se o gateway nao faz cobranca real: o simulado
// (fake) ou o Asaas apontado para fora da producao (sandbox).
func GatewayDeTeste(g Gateway) bool {
	switch v := g.(type) {
	case nil:
		return true
	case *Asaas:
		return !EhURLProducaoAsaas(v.cfg.BaseURL)
	default:
		return g.Nome() == "fake"
	}
}
