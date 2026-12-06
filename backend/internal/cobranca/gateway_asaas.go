package cobranca

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"
)

// AsaasSandboxURL e a URL padrao (sandbox). Fora de APP_ENV=production o
// Granjex recusa a URL de producao do Asaas (D85).
const AsaasSandboxURL = "https://api-sandbox.asaas.com/v3"

// AsaasConfig configura o adaptador.
type AsaasConfig struct {
	BaseURL      string
	APIKey       string
	WebhookToken string
	// Servico municipal da NFS-e (descricao usada pelo Asaas).
	NFSeServico string
	HTTP        *http.Client
}

// Asaas implementa Gateway com a API v3 do Asaas (PIX, boleto, cartao,
// webhooks com token e NFS-e).
type Asaas struct {
	cfg AsaasConfig
	hc  *http.Client
}

// NewAsaas cria o adaptador.
func NewAsaas(cfg AsaasConfig) *Asaas {
	if cfg.BaseURL == "" {
		cfg.BaseURL = AsaasSandboxURL
	}
	cfg.BaseURL = strings.TrimRight(cfg.BaseURL, "/")
	hc := cfg.HTTP
	if hc == nil {
		hc = &http.Client{Timeout: 20 * time.Second}
	}
	return &Asaas{cfg: cfg, hc: hc}
}

// EhURLProducaoAsaas informa se a URL aponta para a producao do Asaas.
func EhURLProducaoAsaas(raw string) bool {
	u, err := url.Parse(raw)
	if err != nil {
		return false
	}
	h := strings.ToLower(u.Hostname())
	return h == "api.asaas.com" || h == "www.asaas.com" || h == "asaas.com"
}

func (a *Asaas) Nome() string          { return "asaas" }
func (a *Asaas) RequerDocumento() bool { return true }

type asaasErro struct {
	Errors []struct {
		Code        string `json:"code"`
		Description string `json:"description"`
	} `json:"errors"`
}

func (a *Asaas) do(ctx context.Context, method, path string, in, out interface{}) error {
	var body io.Reader
	if in != nil {
		raw, err := json.Marshal(in)
		if err != nil {
			return err
		}
		body = bytes.NewReader(raw)
	}
	req, err := http.NewRequestWithContext(ctx, method, a.cfg.BaseURL+path, body)
	if err != nil {
		return err
	}
	req.Header.Set("access_token", a.cfg.APIKey)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json")
	req.Header.Set("User-Agent", "Granjex/1.0")
	resp, err := a.hc.Do(req)
	if err != nil {
		return fmt.Errorf("%w: %v", ErrGateway, err)
	}
	defer resp.Body.Close()
	raw, _ := io.ReadAll(io.LimitReader(resp.Body, 2<<20))
	if resp.StatusCode >= 300 {
		var e asaasErro
		_ = json.Unmarshal(raw, &e)
		msg := http.StatusText(resp.StatusCode)
		if len(e.Errors) > 0 {
			msg = e.Errors[0].Code + ": " + e.Errors[0].Description
		}
		return fmt.Errorf("%w: asaas %s %s: %s", ErrGateway, method, path, msg)
	}
	if out != nil && len(raw) > 0 {
		if err := json.Unmarshal(raw, out); err != nil {
			return fmt.Errorf("%w: resposta ilegivel: %v", ErrGateway, err)
		}
	}
	return nil
}

// CriarCliente cadastra o pagador (POST /customers).
func (a *Asaas) CriarCliente(ctx context.Context, c Cliente) (string, error) {
	in := map[string]interface{}{
		"name": c.Nome, "email": c.Email, "cpfCnpj": NormalizarDocumento(c.CpfCnpj),
		"externalReference": c.Referencia, "notificationDisabled": false,
	}
	if tel := NormalizarDocumento(c.Telefone); tel != "" {
		in["mobilePhone"] = tel
	}
	var out struct {
		ID string `json:"id"`
	}
	if err := a.do(ctx, http.MethodPost, "/customers", in, &out); err != nil {
		return "", err
	}
	return out.ID, nil
}

func billingType(forma string) string {
	switch forma {
	case FormaPix:
		return "PIX"
	case FormaBoleto:
		return "BOLETO"
	case FormaCartao:
		return "CREDIT_CARD"
	}
	return "UNDEFINED"
}

type asaasPayment struct {
	ID          string `json:"id"`
	Status      string `json:"status"`
	BillingType string `json:"billingType"`
	InvoiceURL  string `json:"invoiceUrl"`
	BankSlipURL string `json:"bankSlipUrl"`
}

// CriarCobranca cria a cobranca da fatura (POST /payments).
func (a *Asaas) CriarCobranca(ctx context.Context, c NovaCobranca) (*CobrancaGateway, error) {
	in := map[string]interface{}{
		"customer":          c.ClienteID,
		"billingType":       billingType(c.Forma),
		"value":             float64(c.ValorCentavos) / 100,
		"dueDate":           c.Vencimento.Format("2006-01-02"),
		"description":       c.Descricao,
		"externalReference": c.Referencia,
	}
	var p asaasPayment
	if err := a.do(ctx, http.MethodPost, "/payments", in, &p); err != nil {
		return nil, err
	}
	return a.completar(ctx, p), nil
}

// ConsultarCobranca le a cobranca e os dados de PIX e boleto (segunda via).
func (a *Asaas) ConsultarCobranca(ctx context.Context, id string) (*CobrancaGateway, error) {
	var p asaasPayment
	if err := a.do(ctx, http.MethodGet, "/payments/"+url.PathEscape(id), nil, &p); err != nil {
		return nil, err
	}
	return a.completar(ctx, p), nil
}

// completar busca o QR Code PIX e a linha digitavel quando a forma permite.
// Falhas nesses detalhes nao derrubam a cobranca (o link de pagamento basta).
func (a *Asaas) completar(ctx context.Context, p asaasPayment) *CobrancaGateway {
	out := &CobrancaGateway{ID: p.ID, Status: p.Status, LinkPagamento: p.InvoiceURL, BoletoURL: p.BankSlipURL}
	if p.BillingType != "CREDIT_CARD" {
		var pix struct {
			EncodedImage string `json:"encodedImage"`
			Payload      string `json:"payload"`
		}
		if err := a.do(ctx, http.MethodGet, "/payments/"+url.PathEscape(p.ID)+"/pixQrCode", nil, &pix); err == nil {
			out.PixCopiaCola, out.PixQRCodeBase64 = pix.Payload, pix.EncodedImage
		}
	}
	if p.BillingType == "BOLETO" || p.BillingType == "UNDEFINED" {
		var lin struct {
			IdentificationField string `json:"identificationField"`
		}
		if err := a.do(ctx, http.MethodGet, "/payments/"+url.PathEscape(p.ID)+"/identificationField", nil, &lin); err == nil {
			out.LinhaDigitavel = lin.IdentificationField
		}
	}
	return out
}

// CancelarCobranca remove a cobranca pendente (DELETE /payments/{id}).
func (a *Asaas) CancelarCobranca(ctx context.Context, id string) error {
	return a.do(ctx, http.MethodDelete, "/payments/"+url.PathEscape(id), nil, nil)
}

// AgendarNFSe agenda a NFS-e da cobranca paga (POST /invoices).
func (a *Asaas) AgendarNFSe(ctx context.Context, p PedidoNFSe) (*NFSe, error) {
	in := map[string]interface{}{
		"payment":              p.CobrancaID,
		"serviceDescription":   p.Descricao,
		"observations":         "Fatura " + p.Referencia,
		"value":                float64(p.ValorCentavos) / 100,
		"deductions":           0,
		"effectiveDate":        time.Now().Format("2006-01-02"),
		"municipalServiceName": a.cfg.NFSeServico,
		"taxes":                map[string]interface{}{"retainIss": false, "iss": 0, "cofins": 0, "csll": 0, "inss": 0, "ir": 0, "pis": 0},
	}
	var out struct {
		ID     string `json:"id"`
		Status string `json:"status"`
		PdfURL string `json:"pdfUrl"`
	}
	if err := a.do(ctx, http.MethodPost, "/invoices", in, &out); err != nil {
		return nil, err
	}
	st := "agendada"
	if out.Status == "AUTHORIZED" {
		st = "emitida"
	}
	return &NFSe{ID: out.ID, Status: st, URL: out.PdfURL}, nil
}

// VerificarWebhook confere o cabecalho asaas-access-token.
func (a *Asaas) VerificarWebhook(h http.Header) bool {
	return tokenIgual(h.Get("asaas-access-token"), a.cfg.WebhookToken)
}

// InterpretarWebhook normaliza o evento de cobranca do Asaas.
func (a *Asaas) InterpretarWebhook(body []byte) (*EventoWebhook, error) {
	return interpretarFormatoAsaas(body)
}

// interpretarFormatoAsaas tambem atende o gateway fake (mesmo formato).
func interpretarFormatoAsaas(body []byte) (*EventoWebhook, error) {
	var in struct {
		ID      string `json:"id"`
		Event   string `json:"event"`
		Payment struct {
			ID                string `json:"id"`
			ExternalReference string `json:"externalReference"`
			PaymentDate       string `json:"paymentDate"`
			ClientPaymentDate string `json:"clientPaymentDate"`
			ConfirmedDate     string `json:"confirmedDate"`
		} `json:"payment"`
	}
	if err := json.Unmarshal(body, &in); err != nil {
		return nil, fmt.Errorf("webhook ilegivel: %w", err)
	}
	if in.Event == "" {
		return nil, fmt.Errorf("webhook sem evento")
	}
	ev := &EventoWebhook{ID: idEvento(in.ID, body), Tipo: in.Event, CobrancaID: in.Payment.ID, Referencia: in.Payment.ExternalReference}
	switch in.Event {
	case "PAYMENT_RECEIVED", "PAYMENT_CONFIRMED", "PAYMENT_RECEIVED_IN_CASH":
		ev.Pago = true
		for _, d := range []string{in.Payment.PaymentDate, in.Payment.ClientPaymentDate, in.Payment.ConfirmedDate} {
			if t, err := time.Parse("2006-01-02", d); err == nil {
				ev.PagoEm = &t
				break
			}
		}
	case "PAYMENT_OVERDUE":
		ev.Vencido = true
	case "PAYMENT_DELETED":
		ev.Cancelado = true
	case "PAYMENT_REFUNDED", "PAYMENT_CHARGEBACK_REQUESTED", "PAYMENT_CHARGEBACK_DISPUTE":
		ev.Estornado = true
	}
	return ev, nil
}
