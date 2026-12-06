package cobranca

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// fakeAsaas simula a API v3 do Asaas (sandbox) para o adaptador.
func fakeAsaas(t *testing.T) (*httptest.Server, *[]string) {
	var chamadas []string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		chamadas = append(chamadas, r.Method+" "+r.URL.Path)
		if r.Header.Get("access_token") != "chave-sandbox" {
			w.WriteHeader(http.StatusUnauthorized)
			_, _ = io.WriteString(w, `{"errors":[{"code":"invalid_access_token","description":"Chave invalida"}]}`)
			return
		}
		var in map[string]interface{}
		_ = json.NewDecoder(r.Body).Decode(&in)
		w.Header().Set("Content-Type", "application/json")
		switch {
		case r.Method == http.MethodPost && r.URL.Path == "/v3/customers":
			assert.Equal(t, "52998224725", in["cpfCnpj"])
			_, _ = io.WriteString(w, `{"id":"cus_000001"}`)
		case r.Method == http.MethodPost && r.URL.Path == "/v3/payments":
			assert.Equal(t, "BOLETO", in["billingType"])
			assert.Equal(t, 99.9, in["value"])
			assert.Equal(t, "2026-12-13", in["dueDate"])
			_, _ = io.WriteString(w, `{"id":"pay_123","status":"PENDING","billingType":"BOLETO","invoiceUrl":"https://sandbox.asaas.com/i/123","bankSlipUrl":"https://sandbox.asaas.com/b/123"}`)
		case r.URL.Path == "/v3/payments/pay_123/pixQrCode":
			_, _ = io.WriteString(w, `{"encodedImage":"iVBORw0KGgo=","payload":"00020126PIX"}`)
		case r.URL.Path == "/v3/payments/pay_123/identificationField":
			_, _ = io.WriteString(w, `{"identificationField":"34191.79001 01043.510047"}`)
		case r.Method == http.MethodDelete && r.URL.Path == "/v3/payments/pay_123":
			_, _ = io.WriteString(w, `{"deleted":true}`)
		case r.Method == http.MethodPost && r.URL.Path == "/v3/invoices":
			assert.Equal(t, "pay_123", in["payment"])
			_, _ = io.WriteString(w, `{"id":"inv_1","status":"SCHEDULED"}`)
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	t.Cleanup(srv.Close)
	return srv, &chamadas
}

func TestAsaasFluxo(t *testing.T) {
	srv, chamadas := fakeAsaas(t)
	a := NewAsaas(AsaasConfig{BaseURL: srv.URL + "/v3/", APIKey: "chave-sandbox", WebhookToken: "tok"})
	ctx := context.Background()

	cli, err := a.CriarCliente(ctx, Cliente{Nome: "Joao", Email: "j@x.dev", CpfCnpj: "529.982.247-25", Referencia: "ref"})
	require.NoError(t, err)
	assert.Equal(t, "cus_000001", cli)

	venc := time.Date(2026, 12, 13, 0, 0, 0, 0, time.UTC)
	cg, err := a.CriarCobranca(ctx, NovaCobranca{ClienteID: cli, ValorCentavos: 9990, Vencimento: venc, Forma: FormaBoleto, Descricao: "x", Referencia: "f1"})
	require.NoError(t, err)
	assert.Equal(t, "pay_123", cg.ID)
	assert.Equal(t, "00020126PIX", cg.PixCopiaCola, "boleto hibrido traz PIX")
	assert.Equal(t, "34191.79001 01043.510047", cg.LinhaDigitavel)
	assert.Equal(t, "https://sandbox.asaas.com/i/123", cg.LinkPagamento)

	require.NoError(t, a.CancelarCobranca(ctx, "pay_123"))
	n, err := a.AgendarNFSe(ctx, PedidoNFSe{CobrancaID: "pay_123", ValorCentavos: 9990, Descricao: "Assinatura", Referencia: "f1"})
	require.NoError(t, err)
	assert.Equal(t, "agendada", n.Status)
	assert.Contains(t, strings.Join(*chamadas, ","), "DELETE /v3/payments/pay_123")
}

func TestAsaasErroLegivel(t *testing.T) {
	srv, _ := fakeAsaas(t)
	a := NewAsaas(AsaasConfig{BaseURL: srv.URL + "/v3", APIKey: "errada"})
	_, err := a.CriarCliente(context.Background(), Cliente{Nome: "x", CpfCnpj: "52998224725"})
	require.Error(t, err)
	assert.ErrorIs(t, err, ErrGateway)
	assert.Contains(t, err.Error(), "invalid_access_token")
}

func TestWebhookTokenEFormato(t *testing.T) {
	a := NewAsaas(AsaasConfig{WebhookToken: "segredo"})
	h := http.Header{}
	assert.False(t, a.VerificarWebhook(h), "sem token")
	h.Set("asaas-access-token", "outro")
	assert.False(t, a.VerificarWebhook(h))
	h.Set("asaas-access-token", "segredo")
	assert.True(t, a.VerificarWebhook(h))
	assert.False(t, NewAsaas(AsaasConfig{}).VerificarWebhook(h), "token vazio no servidor recusa tudo")

	ev, err := a.InterpretarWebhook([]byte(`{"id":"evt_1","event":"PAYMENT_RECEIVED","payment":{"id":"pay_1","externalReference":"f1","paymentDate":"2026-12-11"}}`))
	require.NoError(t, err)
	assert.True(t, ev.Pago)
	assert.Equal(t, "evt_1", ev.ID)
	assert.Equal(t, "2026-12-11", ev.PagoEm.Format("2006-01-02"))

	body := []byte(`{"event":"PAYMENT_OVERDUE","payment":{"id":"pay_1"}}`)
	ev, err = a.InterpretarWebhook(body)
	require.NoError(t, err)
	assert.True(t, ev.Vencido)
	assert.True(t, strings.HasPrefix(ev.ID, "sha256:"), "sem id usa o hash do corpo")
	ev2, _ := a.InterpretarWebhook(body)
	assert.Equal(t, ev.ID, ev2.ID, "mesmo corpo, mesmo id (idempotencia)")

	_, err = a.InterpretarWebhook([]byte(`{}`))
	assert.Error(t, err)
}

func TestURLProducaoAsaas(t *testing.T) {
	assert.True(t, EhURLProducaoAsaas("https://api.asaas.com/v3"))
	assert.False(t, EhURLProducaoAsaas(AsaasSandboxURL))
}

func TestFakeGateway(t *testing.T) {
	f := NewFake("tok")
	cg, err := f.CriarCobranca(context.Background(), NovaCobranca{ValorCentavos: 4990, Vencimento: time.Now(), Forma: FormaBoleto, Referencia: "x"})
	require.NoError(t, err)
	assert.Contains(t, cg.PixCopiaCola, "GRANJEX SANDBOX")
	assert.NotEmpty(t, cg.LinhaDigitavel)
	f.Falhar = true
	_, err = f.CriarCliente(context.Background(), Cliente{})
	assert.ErrorIs(t, err, ErrGateway)
}
