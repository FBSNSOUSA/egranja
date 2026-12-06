package cobranca

import (
	"context"
	"fmt"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"
)

// Fake e o gateway local de desenvolvimento e testes (D85): sem rede, gera
// dados de PIX e boleto claramente ficticios e aceita webhooks no formato do
// Asaas com o token configurado. Ativo quando ASAAS_API_KEY esta vazio.
type Fake struct {
	WebhookToken string

	mu        sync.Mutex
	cobrancas map[string]*CobrancaGateway
	// Chamadas registra as operacoes (os testes conferem).
	Chamadas []string
	// Falhar faz a proxima operacao falhar (testes de erro do gateway).
	Falhar bool
}

// NewFake cria o gateway fake.
func NewFake(webhookToken string) *Fake {
	return &Fake{WebhookToken: webhookToken, cobrancas: map[string]*CobrancaGateway{}}
}

func (f *Fake) Nome() string          { return "fake" }
func (f *Fake) RequerDocumento() bool { return false }

func (f *Fake) falha(op string) error {
	f.Chamadas = append(f.Chamadas, op)
	if f.Falhar {
		f.Falhar = false
		return fmt.Errorf("%w: falha simulada em %s", ErrGateway, op)
	}
	return nil
}

// CriarCliente devolve um id ficticio.
func (f *Fake) CriarCliente(_ context.Context, c Cliente) (string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if err := f.falha("cliente"); err != nil {
		return "", err
	}
	return "cus_fake_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:16], nil
}

// CriarCobranca gera PIX copia-e-cola e linha digitavel ficticios.
func (f *Fake) CriarCobranca(_ context.Context, c NovaCobranca) (*CobrancaGateway, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if err := f.falha("cobranca"); err != nil {
		return nil, err
	}
	id := "pay_fake_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:16]
	cg := &CobrancaGateway{ID: id, Status: "PENDING"}
	if c.Forma != FormaCartao {
		cg.PixCopiaCola = fmt.Sprintf("00020101021226900014br.gov.bcb.pix2568pix.granjex.dev/fake/%s5204000053039865405%.2f5802BR5915GRANJEX SANDBOX6009SAO PAULO62070503***6304FAKE",
			id, float64(c.ValorCentavos)/100)
	}
	if c.Forma == FormaBoleto || c.Forma == FormaIndefinida {
		cg.LinhaDigitavel = linhaFake(c.ValorCentavos, c.Vencimento)
	}
	f.cobrancas[id] = cg
	cp := *cg
	return &cp, nil
}

// linhaFake monta uma linha digitavel com o valor e o fator de vencimento
// (formato FEBRABAN, banco 000 inexistente: nao e pagavel).
func linhaFake(centavos int64, venc time.Time) string {
	fator := int(venc.Sub(time.Date(2022, 5, 29, 0, 0, 0, 0, time.UTC)).Hours()/24) + 1000
	return fmt.Sprintf("00090.00000 00000.000000 00000.000000 0 %04d%010d", fator%10000, centavos)
}

// ConsultarCobranca devolve a cobranca gerada.
func (f *Fake) ConsultarCobranca(_ context.Context, id string) (*CobrancaGateway, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if err := f.falha("consulta"); err != nil {
		return nil, err
	}
	cg, ok := f.cobrancas[id]
	if !ok {
		// Reinicio do processo: recria dados ficticios estaveis.
		return &CobrancaGateway{ID: id, Status: "PENDING",
			PixCopiaCola: "00020101021226900014br.gov.bcb.pix2568pix.granjex.dev/fake/" + id + "5802BR5915GRANJEX SANDBOX6304FAKE"}, nil
	}
	cp := *cg
	return &cp, nil
}

// CancelarCobranca marca como removida.
func (f *Fake) CancelarCobranca(_ context.Context, id string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	if err := f.falha("cancelar"); err != nil {
		return err
	}
	if cg, ok := f.cobrancas[id]; ok {
		cg.Status = "DELETED"
	}
	return nil
}

// AgendarNFSe devolve uma nota "emitida" ficticia.
func (f *Fake) AgendarNFSe(_ context.Context, p PedidoNFSe) (*NFSe, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if err := f.falha("nfse"); err != nil {
		return nil, err
	}
	return &NFSe{ID: "inv_fake_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:16], Status: "emitida"}, nil
}

// VerificarWebhook confere o cabecalho asaas-access-token (mesmo formato).
func (f *Fake) VerificarWebhook(h http.Header) bool {
	return tokenIgual(h.Get("asaas-access-token"), f.WebhookToken)
}

// InterpretarWebhook aceita o formato do Asaas.
func (f *Fake) InterpretarWebhook(body []byte) (*EventoWebhook, error) {
	return interpretarFormatoAsaas(body)
}
