package server

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"net/textproto"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/FBSNSOUSA/egranja/backend/internal/storage"
	"github.com/google/uuid"
	"github.com/gorilla/websocket"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// ── Fakes das integracoes externas ─────────────────────────────────────

type fakePush struct {
	mu   sync.Mutex
	msgs map[string][]notificacao.PushMsg
}

func (f *fakePush) Publicar(_ context.Context, topico string, m notificacao.PushMsg) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.msgs == nil {
		f.msgs = map[string][]notificacao.PushMsg{}
	}
	f.msgs[topico] = append(f.msgs[topico], m)
	return nil
}

func (f *fakePush) count(topico string) int {
	f.mu.Lock()
	defer f.mu.Unlock()
	return len(f.msgs[topico])
}

type fakeAssinante struct{ removidos []string }

func (f *fakeAssinante) CriarLeitor(_ context.Context, usuario, topico string, v time.Duration) (string, time.Time, error) {
	return "tk_" + usuario, time.Now().Add(v), nil
}
func (f *fakeAssinante) RemoverLeitor(_ context.Context, usuario string) error {
	f.removidos = append(f.removidos, usuario)
	return nil
}

type fakeMail struct {
	mu    sync.Mutex
	envio []string
}

func (f *fakeMail) EnviarEmail(_ context.Context, para, assunto, _ string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.envio = append(f.envio, para+"|"+assunto)
	return nil
}

type p2cEnv struct {
	*env
	store *storage.Memory
	push  *fakePush
	ass   *fakeAssinante
	mail  *fakeMail
}

func newP2C(t *testing.T) *p2cEnv {
	st := storage.NewMemory()
	p, a, m := &fakePush{}, &fakeAssinante{}, &fakeMail{}
	e := newEnvWith(t, []Option{WithStorage(st), WithNotificacaoDeps(p, a, m, true)})
	return &p2cEnv{env: e, store: st, push: p, ass: a, mail: m}
}

var pngBytes = append([]byte("\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR"), bytes.Repeat([]byte{7}, 64)...)

func (e *p2cEnv) upload(ator, loteID, contexto, filename, ctype string, data []byte) resp {
	e.t.Helper()
	var buf bytes.Buffer
	w := multipart.NewWriter(&buf)
	_ = w.WriteField("lote_id", loteID)
	_ = w.WriteField("contexto", contexto)
	h := make(textproto.MIMEHeader)
	h.Set("Content-Disposition", fmt.Sprintf(`form-data; name="file"; filename="%s"`, filename))
	h.Set("Content-Type", ctype)
	part, _ := w.CreatePart(h)
	_, _ = part.Write(data)
	_ = w.Close()
	req := httptest.NewRequest(http.MethodPost, "/api/v1/upload", &buf)
	req.RemoteAddr = "192.0.2.10:4000"
	req.Header.Set("Content-Type", w.FormDataContentType())
	req.Header.Set("Authorization", "Bearer "+e.tokens[ator])
	rec := httptest.NewRecorder()
	e.srv.Router.ServeHTTP(rec, req)
	return resp{Code: rec.Code, Body: rec.Body.Bytes()}
}

// ── SEC-016 / INT-001: upload real com autorizacao por objeto ──────────

func TestUpload_GravaNoStorageComAuthzPorLote(t *testing.T) {
	e := newP2C(t)
	loteA := s(e.seed.LoteAtivoA)

	r := e.upload(atorA, loteA, "chat", "foto.jpg", "image/jpeg", pngBytes) // declarado jpeg, conteudo png
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	d := r.data(t)
	assert.Equal(t, "image/png", d["content_type"], "tipo vem do conteudo, nao do cliente (INT-018)")
	assert.Equal(t, "ativo", d["status"])
	assert.True(t, strings.HasPrefix(d["url"].(string), "memory://get/lotes/"+loteA+"/chat/"))
	midiaID := d["id"].(string)
	var m model.Midia
	require.NoError(t, e.db.First(&m, "id = ?", midiaID).Error)
	assert.True(t, e.store.Has(m.ObjectKey), "o arquivo foi gravado de verdade")

	// Produtor B nao envia para o lote de A nem le a midia de A (404, nao confirma existencia).
	assert.Equal(t, http.StatusNotFound, e.upload(atorB, loteA, "chat", "x.png", "image/png", pngBytes).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/midias/"+midiaID, atorB, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/midias/"+midiaID, atorTecX, nil).Code)
	// Visualizadora le, mas nao envia (403); tecnico vinculado conversa (chat) mas nao escreve registro.
	assert.Equal(t, http.StatusForbidden, e.upload(atorVis, loteA, "chat", "x.png", "image/png", pngBytes).Code)
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/midias/"+midiaID, atorVis, nil).Code)
	assert.Equal(t, http.StatusCreated, e.upload(atorTec, loteA, "chat", "x.png", "image/png", pngBytes).Code)
	assert.Equal(t, http.StatusForbidden, e.upload(atorTec, loteA, "mortalidade", "x.png", "image/png", pngBytes).Code)

	// Tipo e tamanho.
	assert.Equal(t, http.StatusUnsupportedMediaType, e.upload(atorA, loteA, "chat", "a.png", "image/png", []byte("<html>oi</html>")).Code)
	assert.Equal(t, http.StatusBadRequest, e.upload(atorA, loteA, "outro", "a.png", "image/png", pngBytes).Code)
}

func TestUpload_PresignConfirmar(t *testing.T) {
	e := newP2C(t)
	loteA := s(e.seed.LoteAtivoA)
	r := e.do("POST", "/api/v1/midias/presign", atorA, map[string]interface{}{
		"lote_id": loteA, "contexto": "ia_campo", "content_type": "image/png", "tamanho": len(pngBytes)})
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	id := r.data(t)["id"].(string)
	assert.Contains(t, r.data(t)["upload_url"], "memory://put/")

	// Antes do PUT: 409. Outro usuario: 404.
	assert.Equal(t, http.StatusConflict, e.do("POST", "/api/v1/midias/"+id+"/confirmar", atorA, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/midias/"+id+"/confirmar", atorB, nil).Code)

	var m model.Midia
	require.NoError(t, e.db.First(&m, "id = ?", id).Error)
	e.store.PutRaw(m.ObjectKey, pngBytes)
	r = e.do("POST", "/api/v1/midias/"+id+"/confirmar", atorA, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Equal(t, "ativo", r.data(t)["status"])

	// Conteudo diferente do declarado e apagado.
	r = e.do("POST", "/api/v1/midias/presign", atorA, map[string]interface{}{
		"lote_id": loteA, "contexto": "chat", "content_type": "image/png", "tamanho": 10})
	id2 := r.data(t)["id"].(string)
	var m2 model.Midia
	require.NoError(t, e.db.First(&m2, "id = ?", id2).Error)
	e.store.PutRaw(m2.ObjectKey, []byte("#!/bin/sh\nrm -rf /"))
	assert.Equal(t, http.StatusUnsupportedMediaType, e.do("POST", "/api/v1/midias/"+id2+"/confirmar", atorA, nil).Code)
	assert.False(t, e.store.Has(m2.ObjectKey))
}

// IOT-016 / SEC-016: mensagem so referencia midia do proprio lote.
func TestChat_MensagemComMidiaENotificacao(t *testing.T) {
	e := newP2C(t)
	loteA := s(e.seed.LoteAtivoA)
	up := e.upload(atorTec, loteA, "chat", "f.png", "image/png", pngBytes)
	require.Equal(t, http.StatusCreated, up.Code)
	midiaID := up.data(t)["id"].(string)

	upB := e.upload(atorB, s(e.seed.LoteAtivoB), "chat", "f.png", "image/png", pngBytes)
	require.Equal(t, http.StatusCreated, upB.Code)
	r := e.do("POST", "/api/v1/lotes/"+loteA+"/mensagens", atorTec, map[string]interface{}{"tipo": "foto", "midia_id": upB.data(t)["id"]})
	assert.Equal(t, http.StatusUnprocessableEntity, r.Code, "midia de outro lote")
	r = e.do("POST", "/api/v1/lotes/"+loteA+"/mensagens", atorTec, map[string]interface{}{"tipo": "audio", "midia_id": midiaID})
	assert.Equal(t, http.StatusUnprocessableEntity, r.Code, "tipo nao combina com a midia")

	r = e.do("POST", "/api/v1/lotes/"+loteA+"/mensagens", atorTec, map[string]interface{}{"tipo": "foto", "midia_id": midiaID})
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	assert.NotEmpty(t, r.data(t)["midia_url"])

	// O dono recebeu notificacao in-app (o remetente nao).
	n := e.do("GET", "/api/v1/notificacoes", atorA, nil)
	require.Equal(t, http.StatusOK, n.Code)
	itens := n.json(t)["data"].([]interface{})
	require.NotEmpty(t, itens)
	assert.Equal(t, "chat_mensagem", itens[0].(map[string]interface{})["tipo"])
	nt := e.do("GET", "/api/v1/notificacoes", atorTec, nil)
	assert.Empty(t, nt.json(t)["data"])
}

// ── D42: central, preferencias, push e e-mail ──────────────────────────

func TestNotificacoes_CanaisPreferenciasEPosse(t *testing.T) {
	e := newP2C(t)
	ctx := context.Background()
	uidA := e.seed.Usuarios[seed.Produtor1.Email]

	// Sem assinatura push: so in-app.
	n, err := e.srv.Notificacoes.Enviar(ctx, uidA, notificacao.TipoAlertaIoT, "Temperatura alta", "35 C no galpao 1", map[string]interface{}{"galpao_id": "x"})
	require.NoError(t, err)
	assert.Equal(t, "desligado", n.PushStatus)
	assert.Equal(t, "critica", n.Prioridade)

	// Assina o push: o proximo alerta vai para o topico do usuario.
	r := e.do("POST", "/api/v1/notificacoes/push/assinatura", atorA, nil)
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	topico := r.data(t)["topico"].(string)
	assert.True(t, strings.HasPrefix(topico, "egr-"))
	assert.NotEmpty(t, r.data(t)["token"])
	r2 := e.do("POST", "/api/v1/notificacoes/push/assinatura", atorA, nil)
	assert.Equal(t, topico, r2.data(t)["topico"], "rotacionar o token mantem o topico")

	_, err = e.srv.Notificacoes.Enviar(ctx, uidA, notificacao.TipoAlertaIoT, "NH3 alta", "25 ppm", nil)
	require.NoError(t, err)
	assert.Equal(t, 1, e.push.count(topico))

	// Desliga push do tipo e liga e-mail: nada no ntfy, e-mail enviado.
	r = e.do("PUT", "/api/v1/notificacoes/preferencias", atorA, map[string]interface{}{
		"preferencias": []map[string]interface{}{{"tipo": "alerta_iot", "push": false, "email": true}}})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	n, err = e.srv.Notificacoes.Enviar(ctx, uidA, notificacao.TipoAlertaIoT, "CO2 alto", "3500 ppm", nil)
	require.NoError(t, err)
	assert.Equal(t, 1, e.push.count(topico))
	var gravada model.Notificacao
	require.NoError(t, e.db.First(&gravada, "id = ?", n.ID).Error)
	assert.Equal(t, "enviado", gravada.EmailStatus)
	assert.Len(t, e.mail.envio, 1)
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("PUT", "/api/v1/notificacoes/preferencias", atorA,
		map[string]interface{}{"preferencias": []map[string]interface{}{{"tipo": "inexistente", "push": true}}}).Code)

	// Contagem, posse e leitura.
	c := e.do("GET", "/api/v1/notificacoes/nao-lidas", atorA, nil)
	assert.EqualValues(t, 3, c.data(t)["nao_lidas"])
	assert.Equal(t, http.StatusNotFound, e.do("PATCH", "/api/v1/notificacoes/"+n.ID.String()+"/lida", atorB, nil).Code)
	assert.Equal(t, http.StatusOK, e.do("PATCH", "/api/v1/notificacoes/"+n.ID.String()+"/lida", atorA, nil).Code)
	assert.Equal(t, http.StatusOK, e.do("POST", "/api/v1/notificacoes/lidas", atorA, nil).Code)
	c = e.do("GET", "/api/v1/notificacoes/nao-lidas", atorA, nil)
	assert.EqualValues(t, 0, c.data(t)["nao_lidas"])

	// Revogar o push apaga o usuario ntfy.
	assert.Equal(t, http.StatusNoContent, e.do("DELETE", "/api/v1/notificacoes/push/assinatura", atorA, nil).Code)
	assert.Len(t, e.ass.removidos, 1)
}

func TestEsqueciSenha_EnviaEmail(t *testing.T) {
	e := newP2C(t)
	r := e.do("POST", "/api/v1/auth/forgot-password", "", map[string]string{"email": seed.Produtor1.Email})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	require.Eventually(t, func() bool {
		e.mail.mu.Lock()
		defer e.mail.mu.Unlock()
		return len(e.mail.envio) == 1
	}, 3*time.Second, 20*time.Millisecond)
	assert.Contains(t, e.mail.envio[0], seed.Produtor1.Email+"|[Granjex] Redefinição de senha")
	// E-mail desconhecido: mesma resposta, nenhum envio.
	r = e.do("POST", "/api/v1/auth/forgot-password", "", map[string]string{"email": "ninguem@granjex.dev"})
	require.Equal(t, http.StatusOK, r.Code)
	time.Sleep(100 * time.Millisecond)
	assert.Len(t, e.mail.envio, 1)
}

// ── D45 / IOT-010 / IOT-005 / IOT-011: gateways, ingestao, alertas ─────

func (e *p2cEnv) dados(apiKey, galpao string, body string) resp {
	e.t.Helper()
	req := httptest.NewRequest(http.MethodPost, "/api/v1/iot/"+galpao+"/dados", strings.NewReader(body))
	req.RemoteAddr = "192.0.2.20:4000"
	req.Header.Set("Content-Type", "application/json")
	if apiKey != "" {
		req.Header.Set("X-API-Key", apiKey)
	}
	rec := httptest.NewRecorder()
	e.srv.Router.ServeHTTP(rec, req)
	return resp{Code: rec.Code, Body: rec.Body.Bytes()}
}

func TestIoT_GatewayIngestaoAlertaEOffline(t *testing.T) {
	e := newP2C(t)
	galA, galB := s(e.seed.GalpaoA1), s(e.seed.GalpaoB1)

	assert.Equal(t, http.StatusForbidden, e.do("POST", "/api/v1/galpoes/"+galA+"/iot/gateways", atorVis, map[string]string{"nome": "x"}).Code)
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/galpoes/"+galA+"/iot/gateways", atorB, map[string]string{"nome": "x"}).Code)
	r := e.do("POST", "/api/v1/galpoes/"+galA+"/iot/gateways", atorA, map[string]string{"nome": "Gateway 1"})
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	key := r.data(t)["api_key"].(string)
	assert.True(t, strings.HasPrefix(key, "egk_"))
	assert.Equal(t, http.StatusConflict, e.do("POST", "/api/v1/galpoes/"+galA+"/iot/gateways", atorA, map[string]string{"nome": "Gateway 1"}).Code)

	now := time.Now().UTC().Format(time.RFC3339)
	assert.Equal(t, http.StatusUnauthorized, e.dados("", galA, `{"temperatura":25}`).Code)
	assert.Equal(t, http.StatusUnauthorized, e.dados("egk_invalida", galA, `{"temperatura":25}`).Code)
	assert.Equal(t, http.StatusForbidden, e.dados(key, galB, `{"temperatura":25}`).Code, "gateway so escreve no proprio galpao")
	assert.Equal(t, http.StatusUnprocessableEntity, e.dados(key, galA, `{"temperatura":25,"timestamp":"2020-01-01T00:00:00Z"}`).Code)

	r = e.dados(key, galA, fmt.Sprintf(`{"temperatura":25,"umidade":150,"timestamp":%q}`, now))
	require.Equal(t, http.StatusAccepted, r.Code, string(r.Body))
	assert.Len(t, r.data(t)["aceitas"], 1, "umidade 150%% e implausivel")
	// Reenvio identico (QoS 1) nao duplica.
	e.dados(key, galA, fmt.Sprintf(`{"temperatura":25,"timestamp":%q}`, now))
	var n int64
	e.db.Raw("SELECT count(*) FROM iot_readings WHERE galpao_id = ?", e.seed.GalpaoA1).Scan(&n)
	assert.EqualValues(t, 1, n)

	st := e.do("GET", "/api/v1/iot/"+galA+"/status", atorTec, nil)
	require.Equal(t, http.StatusOK, st.Code, string(st.Body))
	sens := st.data(t)["sensores"].([]interface{})
	require.Len(t, sens, 1)
	assert.Equal(t, "online", sens[0].(map[string]interface{})["status"])
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/iot/"+galA+"/status", atorB, nil).Code)

	// Debounce: uma leitura alta nao alerta; a segunda abre o alerta e notifica.
	contarAlertas := func() int64 {
		var c int64
		e.db.Raw("SELECT count(*) FROM iot_alertas WHERE galpao_id = ? AND fechado_em IS NULL", e.seed.GalpaoA1).Scan(&c)
		return c
	}
	e.dados(key, galA, `{"temperatura":38}`)
	assert.Zero(t, contarAlertas())
	time.Sleep(5 * time.Millisecond)
	e.dados(key, galA, `{"temperatura":38.5}`)
	assert.EqualValues(t, 1, contarAlertas())
	var notifs int64
	e.db.Raw("SELECT count(*) FROM notificacoes WHERE tipo = 'alerta_iot'").Scan(&notifs)
	assert.GreaterOrEqual(t, notifs, int64(2), "dono e tecnico vinculado notificados")
	// Histerese: 33 (= limite do lote acima de 21 dias? depende da idade) ainda nao fecha se nao baixar 1 C do limite.
	time.Sleep(5 * time.Millisecond)
	e.dados(key, galA, `{"temperatura":20}`)
	assert.Zero(t, contarAlertas(), "voltou ao normal: alerta fechado")

	// Offline: sensor sem leitura ha mais de 3x o intervalo.
	e.db.Exec("UPDATE iot_sensores SET ultima_leitura_em = now() - interval '2 hours' WHERE galpao_id = ?", e.seed.GalpaoA1)
	off, err := e.srv.IoT.VerificarOffline(context.Background())
	require.NoError(t, err)
	assert.Equal(t, 1, off)
	var offAberto int64
	e.db.Raw("SELECT count(*) FROM iot_alertas WHERE regra = 'offline' AND fechado_em IS NULL").Scan(&offAberto)
	assert.EqualValues(t, 1, offAberto)

	// Revogado: a chave deixa de valer.
	gid := r.data(t)
	_ = gid
	var g model.IoTGateway
	require.NoError(t, e.db.First(&g, "galpao_id = ?", e.seed.GalpaoA1).Error)
	assert.Equal(t, http.StatusNoContent, e.do("DELETE", "/api/v1/galpoes/"+galA+"/iot/gateways/"+g.ID.String(), atorA, nil).Code)
	assert.Equal(t, http.StatusUnauthorized, e.dados(key, galA, `{"temperatura":25}`).Code)

	// Historico (leituras brutas + agregados) responde.
	from := time.Now().UTC().Add(-time.Hour).Format("2006-01-02T15:04:05")
	to := time.Now().UTC().Add(time.Hour).Format("2006-01-02T15:04:05")
	h := e.do("GET", "/api/v1/galpoes/"+galA+"/iot/historico?from="+from+"&to="+to+"&intervalo=hora", atorA, nil)
	require.Equal(t, http.StatusOK, h.Code, string(h.Body))
	assert.NotEmpty(t, h.data(t)["dados"])
	require.NoError(t, e.srv.IoT.AgregarHoras(context.Background(), 2))
	_, err = e.srv.IoT.ExpurgarLeituras(context.Background(), 180*24*time.Hour)
	require.NoError(t, err)
}

// ── Ganchos do P2-E: sanidade notifica pela central; LGPD apaga do storage ─

func TestGanchosP2E_NotificadorSanidadeERemocaoDeMidia(t *testing.T) {
	e := newP2C(t)
	ctx := context.Background()
	uidA := e.seed.Usuarios[seed.Produtor1.Email]
	g := e.seed.GranjaA
	require.NoError(t, notificadorSanidade{e.srv.Notificacoes}.Notificar(ctx, sanidade.Notificacao{
		UsuarioIDs: []uuid.UUID{uidA}, Tipo: sanidade.NotifVisitante48h, Titulo: "Visitante", Mensagem: "Visitante recente", GranjaID: &g,
	}))
	var n int64
	e.db.Raw("SELECT count(*) FROM notificacoes WHERE usuario_id = ? AND tipo = 'sanidade'", uidA).Scan(&n)
	assert.EqualValues(t, 1, n)

	up := e.upload(atorA, s(e.seed.LoteAtivoA), "chat", "f.png", "image/png", pngBytes)
	require.Equal(t, http.StatusCreated, up.Code)
	var m model.Midia
	require.NoError(t, e.db.First(&m, "id = ?", up.data(t)["id"]).Error)
	require.True(t, e.store.Has(m.ObjectKey))

	// Retencao (D63): midia mais nova que o corte fica; mais velha sai do storage e do banco.
	exp := expurgadorMidias(e.srv.Midias)
	apagadas, err := exp.Expurgar(ctx, e.db, time.Now().Add(-time.Hour))
	require.NoError(t, err)
	assert.Zero(t, apagadas)
	// Gancho de referencias (MidiaRemover) aceita a chave ou a URL do proprio storage.
	require.NoError(t, e.srv.Midias.Remover(ctx, []string{"https://outro.site/x.png", "memory://get/" + m.ObjectKey + "?X-Amz=1"}))
	assert.False(t, e.store.Has(m.ObjectKey))

	// Exclusao de conta (D61): as midias do titular saem do storage.
	up2 := e.upload(atorA, s(e.seed.LoteAtivoA), "chat", "g.png", "image/png", pngBytes)
	var m2 model.Midia
	require.NoError(t, e.db.First(&m2, "id = ?", up2.data(t)["id"]).Error)
	qtd, err := e.srv.Midias.ExpurgarDoTitular(ctx, uidA)
	require.NoError(t, err)
	assert.GreaterOrEqual(t, qtd, int64(1))
	assert.False(t, e.store.Has(m2.ObjectKey))
}

// ── IOT-003/IOT-004: WebSocket por ticket, um JSON por frame ───────────

func wsURL(base, path, ticket string) string {
	return "ws" + strings.TrimPrefix(base, "http") + path + "?ticket=" + ticket
}

func (e *p2cEnv) ticket(ator string) string {
	r := e.do("POST", "/api/v1/ws/ticket", ator, nil)
	require.Equal(e.t, http.StatusCreated, r.Code)
	return r.data(e.t)["ticket"].(string)
}

func TestWebSocket_ChatNotificacoesEFrames(t *testing.T) {
	e := newP2C(t)
	ts := httptest.NewServer(e.srv.Router)
	defer ts.Close()
	loteA := s(e.seed.LoteAtivoA)

	// Sem ticket (ou com ?token=) nao conecta.
	_, rsp, err := websocket.DefaultDialer.Dial(wsURL(ts.URL, "/ws/lotes/"+loteA, "x"), nil)
	require.Error(t, err)
	assert.Equal(t, http.StatusUnauthorized, rsp.StatusCode)

	// Produtor B nao entra no chat de A.
	_, rsp, err = websocket.DefaultDialer.Dial(wsURL(ts.URL, "/ws/lotes/"+loteA, e.ticket(atorB)), nil)
	require.Error(t, err)
	assert.Equal(t, http.StatusNotFound, rsp.StatusCode)

	donoChat, _, err := websocket.DefaultDialer.Dial(wsURL(ts.URL, "/ws/lotes/"+loteA, e.ticket(atorA)), nil)
	require.NoError(t, err)
	defer donoChat.Close()
	donoNotif, _, err := websocket.DefaultDialer.Dial(wsURL(ts.URL, "/ws/usuario", e.ticket(atorA)), nil)
	require.NoError(t, err)
	defer donoNotif.Close()
	tec, _, err := websocket.DefaultDialer.Dial(wsURL(ts.URL, "/ws/lotes/"+loteA, e.ticket(atorTec)), nil)
	require.NoError(t, err)
	defer tec.Close()
	time.Sleep(150 * time.Millisecond) // registro no hub

	// Rajada de 5 mensagens: cada frame e um JSON valido (IOT-004).
	for i := 0; i < 5; i++ {
		require.NoError(t, tec.WriteJSON(map[string]interface{}{"type": "message", "data": map[string]string{"tipo": "texto", "conteudo": fmt.Sprintf("msg %d", i)}}))
	}
	recebidas := 0
	_ = donoChat.SetReadDeadline(time.Now().Add(5 * time.Second))
	for recebidas < 5 {
		_, raw, err := donoChat.ReadMessage()
		require.NoError(t, err)
		var f struct {
			Type string          `json:"type"`
			Data json.RawMessage `json:"data"`
		}
		require.NoError(t, json.Unmarshal(raw, &f), "frame com mais de um JSON: %q", raw)
		if f.Type == "message" {
			recebidas++
		}
	}

	// A central do dono recebeu as notificacoes ao vivo.
	_ = donoNotif.SetReadDeadline(time.Now().Add(5 * time.Second))
	_, raw, err := donoNotif.ReadMessage()
	require.NoError(t, err)
	assert.Contains(t, string(raw), `"type":"notificacao"`)

	// Visualizadora conecta (le), mas a mensagem dela e recusada so para ela.
	vis, _, err := websocket.DefaultDialer.Dial(wsURL(ts.URL, "/ws/lotes/"+loteA, e.ticket(atorVis)), nil)
	require.NoError(t, err)
	defer vis.Close()
	time.Sleep(100 * time.Millisecond)
	require.NoError(t, vis.WriteJSON(map[string]interface{}{"type": "message", "data": map[string]string{"tipo": "texto", "conteudo": "oi"}}))
	_ = vis.SetReadDeadline(time.Now().Add(3 * time.Second))
	_, raw, err = vis.ReadMessage()
	require.NoError(t, err)
	assert.Contains(t, string(raw), `"type":"error"`)
	var total int64
	e.db.Raw("SELECT count(*) FROM mensagens WHERE lote_id = ? AND conteudo = 'oi'", e.seed.LoteAtivoA).Scan(&total)
	assert.Zero(t, total)

	// IoT ao vivo: leitura via HTTP chega na sala do galpao.
	gw := e.do("POST", "/api/v1/galpoes/"+s(e.seed.GalpaoA1)+"/iot/gateways", atorA, map[string]string{"nome": "GW"})
	key := gw.data(t)["api_key"].(string)
	live, _, err := websocket.DefaultDialer.Dial(wsURL(ts.URL, "/ws/galpoes/"+s(e.seed.GalpaoA1), e.ticket(atorVis)), nil)
	require.NoError(t, err)
	defer live.Close()
	time.Sleep(100 * time.Millisecond)
	require.Equal(t, http.StatusAccepted, e.dados(key, s(e.seed.GalpaoA1), `{"temperatura":26}`).Code)
	_ = live.SetReadDeadline(time.Now().Add(3 * time.Second))
	_, raw, err = live.ReadMessage()
	require.NoError(t, err)
	assert.Contains(t, string(raw), `"type":"iot_leitura"`)

	// Ticket e de uso unico.
	tk := e.ticket(atorA)
	c1, _, err := websocket.DefaultDialer.Dial(wsURL(ts.URL, "/ws/usuario", tk), nil)
	require.NoError(t, err)
	c1.Close()
	_, _, err = websocket.DefaultDialer.Dial(wsURL(ts.URL, "/ws/usuario", tk), nil)
	require.Error(t, err)
	_ = uuid.Nil
}
