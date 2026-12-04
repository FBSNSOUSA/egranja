package server

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/consentimento"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/FBSNSOUSA/egranja/backend/internal/whatsapp"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// graphFake simula a Graph API da Meta.
type graphFake struct {
	mu    sync.Mutex
	srv   *httptest.Server
	reqs  []map[string]interface{}
	erros map[string]string // por numero "to": corpo de erro
	n     int
	midia []byte // ultimo arquivo enviado a /media
}

func newGraphFake(t *testing.T) *graphFake {
	g := &graphFake{erros: map[string]string{}}
	g.srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		assert.Equal(t, "Bearer token-de-teste", r.Header.Get("Authorization"))
		if r.URL.Path == "/v23.0/PNID/media" {
			f, _, err := r.FormFile("file")
			require.NoError(t, err)
			b, _ := io.ReadAll(f)
			g.mu.Lock()
			g.midia = b
			g.mu.Unlock()
			_, _ = io.WriteString(w, `{"id":"media.1"}`)
			return
		}
		assert.Equal(t, "/v23.0/PNID/messages", r.URL.Path)
		var body map[string]interface{}
		_ = json.NewDecoder(r.Body).Decode(&body)
		g.mu.Lock()
		defer g.mu.Unlock()
		g.reqs = append(g.reqs, body)
		to, _ := body["to"].(string)
		if e, ok := g.erros[to]; ok {
			w.WriteHeader(400)
			_, _ = io.WriteString(w, e)
			return
		}
		g.n++
		_, _ = fmt.Fprintf(w, `{"messaging_product":"whatsapp","contacts":[{"wa_id":"%s"}],"messages":[{"id":"wamid.%d"}]}`, to, g.n)
	}))
	t.Cleanup(g.srv.Close)
	return g
}

func (g *graphFake) ultimo() map[string]interface{} {
	g.mu.Lock()
	defer g.mu.Unlock()
	if len(g.reqs) == 0 {
		return nil
	}
	return g.reqs[len(g.reqs)-1]
}

func (g *graphFake) total() int {
	g.mu.Lock()
	defer g.mu.Unlock()
	return len(g.reqs)
}

const waSecret = "app-secret-de-teste"

func waLigado(g *graphFake) func(*config.Config) {
	return func(c *config.Config) {
		c.WhatsAppEnabled = true
		c.WhatsAppGraphBaseURL = g.srv.URL
		c.WhatsAppGraphVersion = "v23.0"
		c.WhatsAppPhoneNumberID = "PNID"
		c.WhatsAppAccessToken = "token-de-teste"
		c.WhatsAppAppSecret = waSecret
		c.WhatsAppVerifyToken = "verify-token-de-teste-com-32-bytes!"
		c.WhatsAppDefaultLang = "pt_BR"
		c.WhatsAppMaxMPS = 100
	}
}

// webhook envia o corpo assinado como a Meta.
func (e *env) webhook(body string, assinatura string) resp {
	e.t.Helper()
	req := httptest.NewRequest("POST", "/api/v1/webhooks/whatsapp", strings.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	if assinatura == "" {
		assinatura = whatsapp.Assinar(waSecret, []byte(body))
	}
	req.Header.Set("X-Hub-Signature-256", assinatura)
	w := httptest.NewRecorder()
	e.srv.Router.ServeHTTP(w, req)
	return resp{Code: w.Code, Body: w.Body.Bytes()}
}

func (e *env) processarWA() {
	e.t.Helper()
	ctx := context.Background()
	_, err := e.srv.wa.ProcessarEventos(ctx)
	require.NoError(e.t, err)
	_, err = e.srv.wa.ProcessarOutbox(ctx)
	require.NoError(e.t, err)
}

func inbound(id, from, campo string) string {
	return fmt.Sprintf(`{"object":"whatsapp_business_account","entry":[{"id":"WABA","changes":[{"field":"messages","value":{"messages":[{"id":"%s","from":"%s","timestamp":"1","type":"button",%s}]}}]}]}`, id, from, campo)
}

func statusEvt(wamid, st string) string {
	return fmt.Sprintf(`{"object":"whatsapp_business_account","entry":[{"id":"WABA","changes":[{"field":"messages","value":{"statuses":[{"id":"%s","status":"%s","timestamp":"1","recipient_id":"5549999112233","pricing":{"category":"utility"}}]}}]}]}`, wamid, st)
}

// Fluxo completo da Cloud API com servidor falso: opt-in, envio, status,
// idempotencia, erros da Graph e opt-out (D43, WA-001...011).
func TestWhatsApp_CloudAPIFluxoCompleto(t *testing.T) {
	g := newGraphFake(t)
	e := newEnv(t, waLigado(g))
	base := "/api/v1/lotes/" + s(e.seed.LoteAtivoA)
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), e.seed.Usuarios[seed.Produtor1.Email], consentimento.WhatsApp, true, "v1"))

	res := e.do("GET", "/api/v1/whatsapp/status", atorA, nil)
	assert.Equal(t, true, res.data(t)["cloud_api_habilitada"])

	// Verificacao do webhook.
	ok := e.do("GET", "/api/v1/webhooks/whatsapp?hub.mode=subscribe&hub.verify_token=verify-token-de-teste-com-32-bytes!&hub.challenge=123abc", "", nil)
	assert.Equal(t, http.StatusOK, ok.Code)
	assert.Equal(t, "123abc", string(ok.Body))
	assert.Equal(t, http.StatusForbidden, e.do("GET", "/api/v1/webhooks/whatsapp?hub.mode=subscribe&hub.verify_token=errado&hub.challenge=1", "", nil).Code)

	// Cadastro normaliza o numero e dispara o convite de opt-in.
	res = e.do("POST", base+"/whatsapp_recipients", atorA, map[string]interface{}{"numero": "(49) 99911-2233", "nome": "Tecnico Integradora"})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	rec := res.data(t)
	assert.Equal(t, "5549999112233", rec["numero"])
	assert.Equal(t, "+55 (49) 99911-2233", rec["numero_exibicao"])
	assert.Equal(t, "aguardando_consentimento", rec["situacao"])
	rid := rec["id"].(string)
	assert.Equal(t, http.StatusConflict, e.do("POST", base+"/whatsapp_recipients", atorA, map[string]interface{}{"numero": "+55 49 99911 2233"}).Code)
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", base+"/whatsapp_recipients", atorA, map[string]interface{}{"numero": "123"}).Code)

	e.processarWA()
	conv := g.ultimo()
	require.NotNil(t, conv)
	tpl := conv["template"].(map[string]interface{})
	assert.Equal(t, whatsapp.TplOptin, tpl["name"])
	assert.Equal(t, "5549999112233", conv["to"])

	// Sem consentimento, nao envia relatorio.
	envio := map[string]interface{}{"recipient_id": rid, "tipo_envio": "pesagem"}
	res = e.do("POST", base+"/whatsapp/envios", atorA, envio)
	assert.Equal(t, http.StatusConflict, res.Code)
	assert.Equal(t, "WHATSAPP_SEM_CONSENTIMENTO", res.errCode(t))

	// Webhook: assinatura invalida e recusada; o botao "Aceitar" grava o opt-in.
	aceite := inbound("wamid.in1", "5549999112233", `"button":{"payload":"Aceitar","text":"Aceitar"}`)
	assert.Equal(t, http.StatusUnauthorized, e.webhook(aceite, "sha256=00").Code)
	assert.Equal(t, http.StatusOK, e.webhook(aceite, "").Code)
	assert.Equal(t, http.StatusOK, e.webhook(aceite, "").Code, "reentrega da Meta e aceita (idempotente)")
	antes := g.total()
	e.processarWA()
	var r model.WhatsappRecipient
	require.NoError(t, e.db.First(&r, "id = ?", rid).Error)
	require.NotNil(t, r.ConsentimentoEm)
	assert.Equal(t, "template_optin", *r.ConsentimentoOrigem)
	assert.NotNil(t, r.LastInboundAt)
	assert.Equal(t, antes+1, g.total(), "uma confirmacao so, mesmo com o evento repetido")
	assert.Equal(t, "text", g.ultimo()["type"])

	// Envio da pesagem: template com parametros nomeados montados no backend.
	res = e.do("POST", base+"/whatsapp/envios", atorA, envio)
	require.Equal(t, http.StatusAccepted, res.Code, string(res.Body))
	outID := res.data(t)["id"].(string)
	res = e.do("POST", base+"/whatsapp/envios", atorA, envio)
	assert.Equal(t, http.StatusOK, res.Code, "idempotente: mesma pesagem e destinatario")
	assert.Equal(t, outID, res.data(t)["id"])

	e.processarWA()
	msg := g.ultimo()
	tpl = msg["template"].(map[string]interface{})
	assert.Equal(t, whatsapp.TplPesagem, tpl["name"])
	assert.Equal(t, "pt_BR", tpl["language"].(map[string]interface{})["code"])
	raw, _ := json.Marshal(tpl["components"])
	assert.Contains(t, string(raw), `"parameter_name":"peso_medio"`)
	assert.Contains(t, string(raw), `"parameter_name":"uniformidade"`)

	var o model.WhatsappOutbox
	require.NoError(t, e.db.First(&o, "id = ?", outID).Error)
	assert.Equal(t, model.WAStatusSentAPI, o.Status)
	require.NotNil(t, o.WAMID)

	// Status fora de ordem: read antes de delivered; nunca regride.
	require.Equal(t, http.StatusOK, e.webhook(statusEvt(*o.WAMID, "read"), "").Code)
	require.Equal(t, http.StatusOK, e.webhook(statusEvt(*o.WAMID, "delivered"), "").Code)
	e.processarWA()
	require.NoError(t, e.db.First(&o, "id = ?", outID).Error)
	assert.Equal(t, model.WAStatusRead, o.Status)
	assert.Equal(t, "utility", *o.PricingCategory)

	// Historico unificado.
	res = e.do("GET", base+"/whatsapp/historico", atorVis, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.Contains(t, string(res.Body), `"canal":"cloud_api"`)

	// Opt-out por "SAIR": novos envios sao recusados.
	sair := inbound("wamid.in2", "5549999112233", `"text":{"body":"SAIR"}`)
	sair = strings.Replace(sair, `"type":"button"`, `"type":"text"`, 1)
	require.Equal(t, http.StatusOK, e.webhook(sair, "").Code)
	e.processarWA()
	require.NoError(t, e.db.First(&r, "id = ?", rid).Error)
	assert.NotNil(t, r.OptOutEm)
	res = e.do("POST", base+"/whatsapp/envios", atorA, map[string]interface{}{"recipient_id": rid, "tipo_envio": "resumo_diario"})
	assert.Equal(t, http.StatusConflict, res.Code)
	assert.Equal(t, "WHATSAPP_OPT_OUT", res.errCode(t))
}

// Codigos de erro da Graph: nao entregavel marca o numero; rate limit agenda retry.
func TestWhatsApp_CodigosDeErroDaGraph(t *testing.T) {
	g := newGraphFake(t)
	e := newEnv(t, waLigado(g))
	base := "/api/v1/lotes/" + s(e.seed.LoteAtivoA)
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), e.seed.Usuarios[seed.Produtor1.Email], consentimento.WhatsApp, true, "v1"))
	agora := time.Now()
	origem := "app_titular"
	novo := func(numero string) model.WhatsappRecipient {
		r := model.WhatsappRecipient{LoteID: e.seed.LoteAtivoA, Numero: numero, ConsentimentoEm: &agora, ConsentimentoOrigem: &origem}
		require.NoError(t, e.db.Create(&r).Error)
		return r
	}
	semWA := novo("5549988887777")
	lento := novo("5549977776666")
	g.erros["5549988887777"] = `{"error":{"message":"Message undeliverable","code":131026}}`
	g.erros["5549977776666"] = `{"error":{"message":"Rate limit hit","code":130429}}`

	// D60: sem o consentimento "whatsapp" do usuario, a Cloud API recusa (falha fechada).
	uidA := e.seed.Usuarios[seed.Produtor1.Email]
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), uidA, consentimento.WhatsApp, false, "v1"))
	res0 := e.do("POST", base+"/whatsapp/envios", atorA, map[string]interface{}{"recipient_id": semWA.ID, "tipo_envio": "mortalidade"})
	assert.Equal(t, http.StatusPreconditionRequired, res0.Code)
	assert.Equal(t, "CONSENTIMENTO_NECESSARIO", res0.errCode(t))
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), uidA, consentimento.WhatsApp, true, "v1"))

	for _, r := range []model.WhatsappRecipient{semWA, lento} {
		res := e.do("POST", base+"/whatsapp/envios", atorA, map[string]interface{}{"recipient_id": r.ID, "tipo_envio": "mortalidade"})
		require.Equal(t, http.StatusAccepted, res.Code, string(res.Body))
	}
	e.processarWA()

	var o1, o2 model.WhatsappOutbox
	require.NoError(t, e.db.First(&o1, "recipient_id = ?", semWA.ID).Error)
	require.NoError(t, e.db.First(&o2, "recipient_id = ?", lento.ID).Error)
	assert.Equal(t, model.WAStatusFailed, o1.Status)
	assert.Equal(t, 131026, *o1.LastErrorCode)
	var r model.WhatsappRecipient
	require.NoError(t, e.db.First(&r, "id = ?", semWA.ID).Error)
	assert.NotNil(t, r.NaoEntregavelEm, "numero sem WhatsApp fica marcado")
	assert.Positive(t, e.count(`SELECT count(*) FROM notificacoes WHERE usuario_id = ? AND tipo = 'whatsapp'`, uidA),
		"produtor e avisado no app (D42)")

	assert.Equal(t, model.WAStatusRetry, o2.Status)
	assert.Equal(t, 1, o2.Attempts)
	assert.True(t, o2.NextAttemptAt.After(time.Now()), "backoff agenda a proxima tentativa")

	res := e.do("POST", base+"/whatsapp/envios", atorA, map[string]interface{}{"recipient_id": semWA.ID, "tipo_envio": "pesagem"})
	assert.Equal(t, "WHATSAPP_NAO_ENTREGAVEL", res.errCode(t))
}

// Desligado (padrao): deep link com previa no backend; webhook e envio indisponiveis.
func TestWhatsApp_DeepLinkPadrao(t *testing.T) {
	e := newEnv(t)
	base := "/api/v1/lotes/" + s(e.seed.LoteAtivoA)

	assert.Equal(t, http.StatusNotFound, e.webhook(`{}`, "").Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/webhooks/whatsapp?hub.mode=subscribe", "", nil).Code)

	res := e.do("GET", base+"/whatsapp/previa?tipo=pesagem&ref_id="+s(e.seed.PesagemA), atorTec, nil)
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	prev := res.data(t)
	texto := prev["texto"].(string)
	assert.True(t, strings.HasPrefix(texto, "*Pesagem semanal*"), texto)
	assert.Contains(t, texto, "Peso médio:")
	assert.Contains(t, texto, "Uniformidade:")
	// D24: a uniformidade e a gravada na pesagem (P2-A), nao um recalculo.
	var unif *float64
	require.NoError(t, e.db.Raw(`SELECT uniformidade_pct FROM pesagens WHERE id = ?`, e.seed.PesagemA).Scan(&unif).Error)
	require.NotNil(t, unif, "seed pesa ave a ave")
	params := prev["params"].(map[string]interface{})
	assert.Equal(t, strings.Replace(fmt.Sprintf("%.1f", *unif), ".", ",", 1)+" %", params["uniformidade"])
	assert.NotEmpty(t, params["peso_padrao"], "padrao na idade da pesagem")
	assert.Equal(t, whatsapp.TplPesagem, prev["template"])

	res = e.do("GET", base+"/whatsapp/previa?tipo=resumo_diario", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	assert.Contains(t, res.data(t)["texto"], "Resumo do dia")
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("GET", base+"/whatsapp/previa?tipo=xyz", atorA, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", base+"/whatsapp/previa?tipo=fechamento", atorA, nil).Code, "lote ativo nao tem fechamento")

	res = e.do("POST", base+"/whatsapp/compartilhamentos", atorA, map[string]interface{}{
		"recipient_id": e.seed.RecipientA, "tipo_envio": "mortalidade",
	})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	d := res.data(t)
	assert.True(t, strings.HasPrefix(d["link"].(string), "https://wa.me/5549999000101?text="))
	assert.Equal(t, "compartilhado", d["historico"].(map[string]interface{})["status"])

	res = e.do("POST", base+"/whatsapp/envios", atorA, map[string]interface{}{"recipient_id": e.seed.RecipientA, "tipo_envio": "pesagem"})
	assert.Equal(t, http.StatusConflict, res.Code)
	assert.Equal(t, "WHATSAPP_CLOUD_DESABILITADO", res.errCode(t))

	res = e.do("GET", base+"/whatsapp/historico", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.Contains(t, string(res.Body), `"canal":"deep_link"`)

	// Titular so consente pelo proprio telefone do perfil.
	res = e.do("POST", base+"/whatsapp_recipients", atorA, map[string]interface{}{"numero": "49 98888-1111", "titular": true})
	assert.Equal(t, http.StatusUnprocessableEntity, res.Code)

	res = e.do("GET", "/api/v1/admin/whatsapp/templates", atorAdmin, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.Contains(t, string(res.Body), "egranja_fechamento_lote")
	assert.Equal(t, http.StatusForbidden, e.do("GET", "/api/v1/admin/whatsapp/templates", atorA, nil).Code)
}

// Fechamento pela Cloud API com o PDF real do relatorio do P2-A (REQ-004):
// antes da integracao, respondia 409 (PDF indisponivel).
func TestWhatsApp_FechamentoComPDF(t *testing.T) {
	g := newGraphFake(t)
	e := newEnv(t, waLigado(g))
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), e.seed.Usuarios[seed.Produtor1.Email], consentimento.WhatsApp, true, "v1"))
	agora, origem := time.Now(), "app_titular"
	r := model.WhatsappRecipient{LoteID: e.seed.LoteFinalA, Numero: "5549966665555", ConsentimentoEm: &agora, ConsentimentoOrigem: &origem}
	require.NoError(t, e.db.Create(&r).Error)

	res := e.do("POST", "/api/v1/lotes/"+s(e.seed.LoteFinalA)+"/whatsapp/envios", atorA,
		map[string]interface{}{"recipient_id": r.ID, "tipo_envio": "fechamento"})
	require.Equal(t, http.StatusAccepted, res.Code, string(res.Body))
	e.processarWA()

	var o model.WhatsappOutbox
	require.NoError(t, e.db.First(&o, "recipient_id = ?", r.ID).Error)
	assert.Equal(t, model.WAStatusSentAPI, o.Status, o.LastErrorTitle)
	require.NotNil(t, o.MediaID)
	assert.Equal(t, "media.1", *o.MediaID)
	g.mu.Lock()
	assert.True(t, bytes.HasPrefix(g.midia, []byte("%PDF")), "PDF real do relatorio")
	g.mu.Unlock()
	assert.Contains(t, fmt.Sprint(g.ultimo()), "media.1")
}
