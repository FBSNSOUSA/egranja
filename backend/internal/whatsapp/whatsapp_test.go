package whatsapp

import (
	"context"
	"encoding/json"
	"io"
	"math/rand"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestNormalizarE164(t *testing.T) {
	ok := map[string]string{
		"(49) 99900-0101":   "5549999000101",
		"49999000101":       "5549999000101",
		"049 99900 0101":    "5549999000101",
		"+55 49 99900-0101": "5549999000101",
		"5549999000101":     "5549999000101",
		"(11) 3333-4444":    "551133334444",
		"+1 (415) 555-2671": "14155552671",
		"0044 20 7946 0958": "442079460958",
	}
	for in, want := range ok {
		got, err := NormalizarE164(in)
		require.NoError(t, err, in)
		assert.Equal(t, want, got, in)
	}
	for _, in := range []string{"", "123", "(49) 89900-0101", "(00) 99900-0101", "5549", "99900-0101", "+12"} {
		_, err := NormalizarE164(in)
		assert.ErrorIs(t, err, ErrNumeroInvalido, in)
	}
	assert.Equal(t, "+55 (49) 99900-0101", FormatarExibicao("5549999000101"))
	assert.Equal(t, "+55 (11) 3333-4444", FormatarExibicao("551133334444"))
	assert.Equal(t, "https://wa.me/5549999000101?text=Peso%20m%C3%A9dio%3A%201.234%20g%0Aok", DeepLink("5549999000101", "Peso médio: 1.234 g\nok"))
}

func TestTemplates_CatalogoEComponentes(t *testing.T) {
	assert.Len(t, Templates, 12)
	for nome, tpl := range Templates {
		assert.Equal(t, nome, tpl.Nome)
		assert.Equal(t, CategoriaUtility, tpl.Categoria)
		assert.Equal(t, "pt_BR", tpl.Idioma)
		assert.Equal(t, Rodape, tpl.Rodape)
		assert.False(t, strings.HasPrefix(tpl.Corpo, "{{"), "%s: template nao comeca com variavel (regra da Meta)", nome)
		assert.False(t, strings.HasSuffix(strings.TrimRight(tpl.Corpo, ".?"), "}}"), "%s: nao termina com variavel", nome)
	}
	tpl := Templates[TplPesagem]
	assert.Equal(t, []string{"aviario", "lote", "data", "idade", "aves_vivas", "peso_medio", "linhagem", "peso_padrao", "diferenca", "uniformidade", "gpd", "ca"}, tpl.ParamsCorpo())

	p := map[string]string{"aviario": "Aviario 1", "lote": "05/11/2026", "peso_medio": "1.234"}
	txt := tpl.Texto(p)
	assert.True(t, strings.HasPrefix(txt, "*Pesagem semanal*\nGalpão: Aviario 1 – lote alojado em 05/11/2026"))
	assert.Contains(t, txt, "Peso médio: 1.234 g")
	assert.Contains(t, txt, "GPD: — g/dia", "parametro sem valor vira travessao")
	assert.Contains(t, tpl.Faltando(p), "gpd")

	comps := tpl.Componentes(p, "", "", "lote-123")
	require.Len(t, comps, 2)
	body := comps[0]["parameters"].([]map[string]interface{})
	assert.Equal(t, "aviario", body[0]["parameter_name"])
	assert.Equal(t, "Aviario 1", body[0]["text"])
	assert.Equal(t, "—", body[10]["text"])
	assert.Equal(t, "url", comps[1]["sub_type"])

	f := Templates[TplFechamento].Componentes(map[string]string{"lote": "x"}, "MEDIA1", "fech.pdf", "")
	assert.Equal(t, "header", f[0]["type"])
	doc := f[0]["parameters"].([]map[string]interface{})[0]["document"].(map[string]interface{})
	assert.Equal(t, "MEDIA1", doc["id"])
	assert.Equal(t, []string{"aviario"}, Templates[TplAlertaLote].ParamsCorpo()[1:2])
	assert.Equal(t, []string{"prioridade"}, Templates[TplAlertaLote].ParamsHeader())
}

func TestClassificarCodigosDaGraph(t *testing.T) {
	ge := func(code, status int) error { return &GraphError{Code: code, HTTPStatus: status} }
	casos := map[Acao][]error{
		AcaoRetry:           {ge(130429, 400), ge(131000, 500), ge(1, 500), ge(2, 503), ge(0, 502), &GraphError{Transporte: true}},
		AcaoRetryPar:        {ge(131056, 400)},
		AcaoJanela24h:       {ge(131047, 400)},
		AcaoNaoEntregavel:   {ge(131026, 400), ge(133010, 400)},
		AcaoOptOut:          {ge(131050, 400)},
		AcaoPausarFila:      {ge(131048, 400)},
		AcaoAlertarTemplate: {ge(132000, 400), ge(132001, 400), ge(132015, 400)},
		AcaoAlertarBug:      {ge(100, 400), ge(131008, 400), ge(131009, 400)},
		AcaoRetryMidia:      {ge(131053, 400)},
		AcaoPararWorker:     {ge(190, 401), ge(131031, 400), ge(368, 400), ge(131042, 400)},
		AcaoFalhar:          {ge(131049, 400), ge(999999, 400)},
	}
	for want, errs := range casos {
		for _, err := range errs {
			assert.Equal(t, want, Classificar(err), "%v", err)
		}
	}
	r := rand.New(rand.NewSource(1))
	assert.GreaterOrEqual(t, Backoff(1, r), time.Second)
	assert.Less(t, Backoff(1, r), 1300*time.Millisecond)
	assert.GreaterOrEqual(t, Backoff(3, nil), 4*time.Second)
	assert.Equal(t, 5*time.Minute, Backoff(30, nil))
}

func TestWebhook_AssinaturaTokenEOptOut(t *testing.T) {
	body := []byte(`{"object":"whatsapp_business_account"}`)
	sig := Assinar("segredo", body)
	assert.True(t, VerificarAssinatura("segredo", body, sig))
	assert.False(t, VerificarAssinatura("outro", body, sig))
	assert.False(t, VerificarAssinatura("segredo", append(body, ' '), sig))
	assert.False(t, VerificarAssinatura("segredo", body, "sha1=abc"))
	assert.False(t, VerificarAssinatura("", body, sig), "sem app secret nada passa")
	assert.True(t, VerificarToken("tok", "tok"))
	assert.False(t, VerificarToken("", ""))

	for _, s := range []string{"SAIR", "sair", " Sair. ", "PARAR", "stop", "Cancelar", "Não aceito"} {
		assert.True(t, EhOptOut(s), s)
	}
	assert.False(t, EhOptOut("sair do lote 3 amanha"))
	for _, s := range []string{"Aceitar", "aceito", "SIM"} {
		assert.True(t, EhOptIn(s), s)
	}
	p, err := Parse([]byte(`{"entry":[{"changes":[{"value":{"messages":[{"id":"m1","from":"5549","type":"button","button":{"payload":"Aceitar","text":"Aceitar"}}],"statuses":[{"id":"wamid.1","status":"read"}]}}]}]}`))
	require.NoError(t, err)
	assert.Equal(t, "Aceitar", p.Entry[0].Changes[0].Value.Messages[0].TextoResposta())
	assert.Equal(t, 3, RankStatus(p.Entry[0].Changes[0].Value.Statuses[0].Status))
}

func TestClient_EnviaTemplateETrataErro(t *testing.T) {
	var got map[string]interface{}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		assert.Equal(t, "Bearer token-sistema", r.Header.Get("Authorization"))
		switch r.URL.Path {
		case "/v23.0/PNID/messages":
			require.NoError(t, json.NewDecoder(r.Body).Decode(&got))
			if got["to"] == "5549000000000" {
				w.WriteHeader(400)
				_, _ = io.WriteString(w, `{"error":{"message":"Message undeliverable","code":131026,"error_data":{"details":"numero sem whatsapp"}}}`)
				return
			}
			_, _ = io.WriteString(w, `{"messaging_product":"whatsapp","contacts":[{"input":"5549999000101","wa_id":"554999000101"}],"messages":[{"id":"wamid.ABC"}]}`)
		case "/v23.0/PNID/media":
			require.NoError(t, r.ParseMultipartForm(1<<20))
			assert.Equal(t, "application/pdf", r.FormValue("type"))
			_, _ = io.WriteString(w, `{"id":"MEDIA9"}`)
		}
	}))
	defer srv.Close()
	c := NewClient(Config{BaseURL: srv.URL, Version: "v23.0", PhoneNumberID: "PNID", AccessToken: "token-sistema"}, nil)

	res, err := c.SendTemplate(context.Background(), "5549999000101", TplPesagem, "pt_BR", Templates[TplPesagem].Componentes(map[string]string{"aviario": "A"}, "", "", ""))
	require.NoError(t, err)
	assert.Equal(t, "wamid.ABC", res.WAMID)
	assert.Equal(t, "554999000101", res.WaID, "wa_id pode divergir no 9o digito")
	assert.Equal(t, "template", got["type"])
	tpl := got["template"].(map[string]interface{})
	assert.Equal(t, "pt_BR", tpl["language"].(map[string]interface{})["code"])

	_, err = c.SendText(context.Background(), "5549000000000", "oi")
	var ge *GraphError
	require.ErrorAs(t, err, &ge)
	assert.Equal(t, 131026, ge.Code)
	assert.Contains(t, ge.Message, "numero sem whatsapp")
	assert.Equal(t, AcaoNaoEntregavel, Classificar(err))

	id, err := c.UploadMedia(context.Background(), "application/pdf", "f.pdf", []byte("%PDF"))
	require.NoError(t, err)
	assert.Equal(t, "MEDIA9", id)

	srv.Close()
	_, err = c.SendText(context.Background(), "5549999000101", "oi")
	require.ErrorAs(t, err, &ge)
	assert.True(t, ge.Transporte)
	assert.Equal(t, AcaoRetry, Classificar(err))
}
