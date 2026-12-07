package ai_test

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
	"github.com/FBSNSOUSA/egranja/backend/internal/ai/adapters"
	"github.com/FBSNSOUSA/egranja/backend/internal/testutil"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"gorm.io/gorm"
)

type notifs struct {
	mu  sync.Mutex
	got []string
}

func (n *notifs) NotificarAdmins(_ context.Context, titulo, _ string) {
	n.mu.Lock()
	defer n.mu.Unlock()
	n.got = append(n.got, titulo)
}

func (n *notifs) list() []string {
	n.mu.Lock()
	defer n.mu.Unlock()
	return append([]string(nil), n.got...)
}

type consent struct{ ok bool }

func (c consent) Tem(context.Context, uuid.UUID, string) (bool, error) { return c.ok, nil }

type fx struct {
	db     *gorm.DB
	router *ai.Router
	admin  *ai.Admin
	notif  *notifs
	user   uuid.UUID
	ctx    context.Context
}

func newFx(t *testing.T, c ai.Consentimentos) *fx {
	t.Helper()
	db, _ := testutil.NewDB(t)
	user := uuid.New()
	require.NoError(t, db.Exec(`INSERT INTO usuarios (id, login, password_digest, tipo) VALUES (?, ?, 'x', 'admin')`, user, user.String()+"@t").Error)
	n := &notifs{}
	r := ai.NewRouter(ai.NewStore(db), ai.RouterOptions{
		Registry: adapters.Default(true), Notifier: n, Consent: c, LimiteDiarioPadrao: 100,
		Breaker:    ai.BreakerConfig{Falhas: 2, Aberto: time.Minute},
		HTTPClient: func(t time.Duration) *http.Client { return ai.NewHTTPClient(t, nil) },
	})
	return &fx{db: db, router: r, admin: ai.NewAdmin(r, ai.NewNetGuard([]string{"127.0.0.1"})), notif: n, user: user, ctx: context.Background()}
}

func b(v bool) *bool        { return &v }
func fl(v float64) *float64 { return &v }
func str(v string) *string  { return &v }

func (f *fx) mock(t *testing.T, nome string, opcoes map[string]interface{}, externo bool) ai.ProviderView {
	t.Helper()
	v, err := f.admin.Create(f.ctx, f.user, ai.ProviderInput{
		Nome: nome, TipoAdaptador: "mock", Modelo: "mock-1", Capacidades: []string{"text", "embeddings"},
		Opcoes: opcoes, Externo: b(externo), PrecoEntradaPorMTok: fl(1000), PrecoSaidaPorMTok: fl(1000),
	})
	require.NoError(t, err)
	return v
}

func (f *fx) ordem(t *testing.T, c ai.Capability, ids ...uuid.UUID) {
	t.Helper()
	_, err := f.admin.SetOrdem(f.ctx, f.user, ai.EscopoGlobal, nil, c, ids)
	require.NoError(t, err)
}

func chat() ai.ChatRequest {
	return ai.ChatRequest{Messages: []ai.Message{ai.TextMessage(ai.RoleUser, "como esta o lote?")}}
}

func TestRouter_FallbackELogDeChamadas(t *testing.T) {
	f := newFx(t, nil)
	ruim := f.mock(t, "Ruim", map[string]interface{}{"falha": "unavailable"}, true)
	bom := f.mock(t, "Bom", nil, false)
	f.ordem(t, ai.CapText, ruim.ID, bom.ID)

	resp, info, err := f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{UsuarioID: &f.user, Finalidade: "chat_assistente", PromptNome: "assistente", PromptVersao: 1})
	require.NoError(t, err)
	assert.Contains(t, resp.Text, "provedor mock")
	assert.Equal(t, bom.ID, info.ProviderID)
	assert.True(t, info.Fallback)
	assert.Equal(t, 2, info.Tentativas)
	assert.Greater(t, info.CustoEstimado, 0.0)

	var logs []ai.CallLog
	require.NoError(t, f.db.Order("id").Find(&logs).Error)
	require.Len(t, logs, 2)
	assert.False(t, logs[0].Sucesso)
	assert.Equal(t, "unavailable", *logs[0].ErroTipo)
	assert.True(t, logs[1].Sucesso)
	assert.True(t, logs[1].Fallback)
	assert.Equal(t, "assistente", *logs[1].PromptNome)
	assert.Greater(t, logs[1].TokensEntrada, 0)

	uso, err := f.admin.Uso(f.ctx, "", nil)
	require.NoError(t, err)
	assert.EqualValues(t, 2, uso.Total.Chamadas)
	assert.EqualValues(t, 1, uso.Total.Falhas)
	assert.EqualValues(t, 1, uso.Total.Fallbacks)
}

func TestRouter_ErroNaoRetentavelParaAFila(t *testing.T) {
	f := newFx(t, nil)
	bloqueia := f.mock(t, "Bloqueia", map[string]interface{}{"falha": "safety"}, false)
	bom := f.mock(t, "Bom", nil, false)
	f.ordem(t, ai.CapText, bloqueia.ID, bom.ID)
	_, _, err := f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{UsuarioID: &f.user})
	assert.True(t, errors.Is(err, ai.ErrSafety))
	used, _ := f.router.Store().UsoHoje(f.ctx, f.user, time.Now())
	assert.Equal(t, 1, used, "bloqueio por seguranca conta na cota")
}

func TestRouter_TodosFalhamLiberaCotaEAbreBreaker(t *testing.T) {
	f := newFx(t, nil)
	ruim := f.mock(t, "Ruim", map[string]interface{}{"falha": "timeout"}, false)
	f.ordem(t, ai.CapText, ruim.ID)
	for i := 0; i < 2; i++ {
		_, _, err := f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{UsuarioID: &f.user})
		assert.True(t, errors.Is(err, ai.ErrUnavailable), "%v", err)
	}
	used, _ := f.router.Store().UsoHoje(f.ctx, f.user, time.Now())
	assert.Zero(t, used, "falha dos provedores nao consome cota")
	assert.Equal(t, ai.BreakerAberto, f.router.Breakers().State(ruim.ID))
	assert.Contains(t, f.notif.list(), "Provedor de IA fora da fila")

	var n int64
	f.db.Model(&ai.CallLog{}).Count(&n)
	_, _, _ = f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{UsuarioID: &f.user})
	var n2 int64
	f.db.Model(&ai.CallLog{}).Count(&n2)
	assert.Equal(t, n, n2, "breaker aberto: o provedor nem e chamado")

	require.NoError(t, f.admin.ResetBreaker(f.ctx, f.user, ruim.ID))
	assert.Equal(t, ai.BreakerFechado, f.router.Breakers().State(ruim.ID))
}

func TestRouter_LimiteDiarioPorUsuario(t *testing.T) {
	f := newFx(t, nil)
	bom := f.mock(t, "Bom", nil, false)
	f.ordem(t, ai.CapText, bom.ID)
	_, err := f.admin.SetConfig(f.ctx, f.user, ai.ConfigView{LimiteDiarioUsuario: 2})
	require.NoError(t, err)

	var wg sync.WaitGroup
	var mu sync.Mutex
	ok, limit := 0, 0
	for i := 0; i < 6; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, _, err := f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{UsuarioID: &f.user})
			mu.Lock()
			defer mu.Unlock()
			if err == nil {
				ok++
			} else if errors.Is(err, ai.ErrLimiteDiario) {
				limit++
			}
		}()
	}
	wg.Wait()
	assert.Equal(t, 2, ok, "reserva atomica: paralelas nao furam o limite (INT-004)")
	assert.Equal(t, 4, limit)

	_, _, err = f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{UsuarioID: &f.user, SemCota: true})
	assert.NoError(t, err, "tarefa do sistema nao usa cota")
}

func TestRouter_OrcamentoMensalTiraProvedorDaFila(t *testing.T) {
	f := newFx(t, nil)
	caro := f.mock(t, "Caro", nil, false)
	barato := f.mock(t, "Barato", nil, false)
	p, err := f.router.Store().GetProvider(f.ctx, caro.ID)
	require.NoError(t, err)
	p.LimiteCustoMensal = fl(0.01)
	require.NoError(t, f.router.Store().SaveProvider(f.ctx, p))
	f.ordem(t, ai.CapText, caro.ID, barato.ID)

	_, info, err := f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{UsuarioID: &f.user})
	require.NoError(t, err)
	require.Equal(t, caro.ID, info.ProviderID, "custo do mes ainda abaixo do teto")
	require.Greater(t, info.CustoEstimado, 0.01)

	_, info, err = f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{UsuarioID: &f.user})
	require.NoError(t, err)
	assert.Equal(t, barato.ID, info.ProviderID, "teto estourado: proximo da fila")
	assert.Contains(t, f.notif.list(), "Orcamento de IA esgotado")

	v, _ := f.admin.Get(f.ctx, caro.ID)
	assert.True(t, v.OrcamentoEsgotado)
}

func TestRouter_ConsentimentoParaExternos(t *testing.T) {
	f := newFx(t, consent{ok: false})
	ext := f.mock(t, "Externo", nil, true)
	f.ordem(t, ai.CapText, ext.ID)
	_, _, err := f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{UsuarioID: &f.user})
	assert.True(t, errors.Is(err, ai.ErrConsentimentoNecessario))

	inte := f.mock(t, "Interno", nil, false)
	f.ordem(t, ai.CapText, ext.ID, inte.ID)
	_, info, err := f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{UsuarioID: &f.user})
	require.NoError(t, err)
	assert.Equal(t, inte.ID, info.ProviderID, "sem consentimento so usa provedor interno")
	assert.False(t, info.Fallback, "o externo nem entra na fila")
}

func TestRouter_EscopoGranjaTemPrioridadeEInativoFica(t *testing.T) {
	f := newFx(t, nil)
	glob := f.mock(t, "Global", nil, false)
	loc := f.mock(t, "DaGranja", nil, false)
	f.ordem(t, ai.CapText, glob.ID)
	granja := uuid.New()
	_, err := f.admin.SetOrdem(f.ctx, f.user, ai.EscopoGranja, &granja, ai.CapText, []uuid.UUID{loc.ID})
	require.NoError(t, err)

	_, info, err := f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{GranjaID: &granja})
	require.NoError(t, err)
	assert.Equal(t, loc.ID, info.ProviderID)
	_, info, err = f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{})
	require.NoError(t, err)
	assert.Equal(t, glob.ID, info.ProviderID)

	_, err = f.admin.SetAtivo(f.ctx, f.user, loc.ID, false)
	require.NoError(t, err)
	_, _, err = f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{GranjaID: &granja})
	assert.True(t, errors.Is(err, ai.ErrSemProvedor), "lista da granja so com inativo nao cai no global")

	_, _, err = f.router.Chat(f.ctx, ai.CapVision, chat(), ai.CallMeta{})
	assert.True(t, errors.Is(err, ai.ErrSemProvedor))
}

func TestAdmin_ChaveCifradaNuncaDevolvida(t *testing.T) {
	var auth string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		auth = r.Header.Get("Authorization")
		_, _ = io.WriteString(w, `{"model":"m","choices":[{"message":{"content":"ok"},"finish_reason":"stop"}],"usage":{"prompt_tokens":1,"completion_tokens":1}}`)
	}))
	defer srv.Close()
	f := newFx(t, nil)

	v, err := f.admin.Create(f.ctx, f.user, ai.ProviderInput{
		Nome: "Local", TipoAdaptador: "openai_compat", BaseURL: str(srv.URL + "/v1"), Modelo: "m",
		APIKey: str("sk-chave-super-secreta-9876"), Capacidades: []string{"text"},
	})
	require.NoError(t, err)
	assert.True(t, v.TemChave)
	assert.Equal(t, "9876", *v.APIKeyLast4)

	var raw struct{ APIKeyCiphertext []byte }
	require.NoError(t, f.db.Raw(`SELECT api_key_ciphertext FROM ai_providers WHERE id = ?`, v.ID).Scan(&raw).Error)
	assert.NotEmpty(t, raw.APIKeyCiphertext)
	assert.NotContains(t, string(raw.APIKeyCiphertext), "sk-chave-super-secreta")

	res, err := f.admin.Test(f.ctx, f.user, v.ID)
	require.NoError(t, err)
	assert.True(t, res.OK, res.Erro)
	assert.Equal(t, "Bearer sk-chave-super-secreta-9876", auth, "a chave decifrada chega ao provedor")

	// PUT sem api_key mantem; "" remove.
	in := ai.ProviderInput{Nome: "Local", TipoAdaptador: "openai_compat", BaseURL: str(srv.URL + "/v1"), Modelo: "m2", Capacidades: []string{"text"}}
	v, err = f.admin.Update(f.ctx, f.user, v.ID, in)
	require.NoError(t, err)
	assert.True(t, v.TemChave)
	assert.Equal(t, "m2", v.Modelo)
	in.APIKey = str("")
	v, err = f.admin.Update(f.ctx, f.user, v.ID, in)
	require.NoError(t, err)
	assert.False(t, v.TemChave)

	var audits []struct{ Acao, Antes, Depois string }
	require.NoError(t, f.db.Raw(`SELECT acao, COALESCE(antes::text,'') AS antes, COALESCE(depois::text,'') AS depois FROM ai_config_audit`).Scan(&audits).Error)
	assert.GreaterOrEqual(t, len(audits), 4)
	for _, a := range audits {
		assert.NotContains(t, a.Antes+a.Depois, "super-secreta", "auditoria nunca guarda a chave (%s)", a.Acao)
	}
}

func TestAdmin_Validacoes(t *testing.T) {
	f := newFx(t, nil)
	_, err := f.admin.Create(f.ctx, f.user, ai.ProviderInput{Nome: "", TipoAdaptador: "anthropic", Modelo: "", Capacidades: []string{"audio"}})
	var ve *ai.ValidationError
	require.ErrorAs(t, err, &ve)
	assert.Contains(t, ve.Fields, "nome")
	assert.Contains(t, ve.Fields, "modelo")
	assert.Contains(t, ve.Fields["capacidades"], "nao suporta")

	_, err = f.admin.Create(f.ctx, f.user, ai.ProviderInput{Nome: "X", TipoAdaptador: "openai_compat", BaseURL: str("http://169.254.169.254/v1"), Modelo: "m", Capacidades: []string{"text"}})
	require.ErrorAs(t, err, &ve)
	assert.Contains(t, ve.Fields, "base_url", "SSRF bloqueado")

	_, err = f.admin.Create(f.ctx, f.user, ai.ProviderInput{Nome: "X", TipoAdaptador: "desconhecido", Modelo: "m", Capacidades: []string{"text"}})
	require.ErrorAs(t, err, &ve)

	a := f.mock(t, "Dup", nil, false)
	_, err = f.admin.Create(f.ctx, f.user, ai.ProviderInput{Nome: "dup", TipoAdaptador: "mock", Modelo: "m", Capacidades: []string{"text"}})
	require.ErrorAs(t, err, &ve, "nome unico sem caixa")

	_, err = f.admin.SetOrdem(f.ctx, f.user, ai.EscopoGlobal, nil, ai.CapVision, []uuid.UUID{a.ID})
	require.ErrorAs(t, err, &ve, "provedor sem a capacidade nao entra na lista")

	f.ordem(t, ai.CapText, a.ID)
	err = f.admin.Delete(f.ctx, f.user, a.ID, false)
	var ce *ai.ConflictError
	require.ErrorAs(t, err, &ce, "unico da lista exige forcar")
	require.NoError(t, f.admin.Delete(f.ctx, f.user, a.ID, true))
	o, err := f.admin.GetOrdem(f.ctx, ai.EscopoGlobal, nil)
	require.NoError(t, err)
	assert.Empty(t, o.Ordem[ai.CapText])
	assert.Contains(t, o.SemProvedor, ai.CapText)
}

func TestAdmin_TestDraftComChaveSalva(t *testing.T) {
	var auth string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		auth = r.Header.Get("Authorization")
		w.WriteHeader(401)
		_, _ = io.WriteString(w, `{"error":{"message":"bad key","type":"invalid_request_error"}}`)
	}))
	defer srv.Close()
	f := newFx(t, nil)
	in := ai.ProviderInput{Nome: "P", TipoAdaptador: "openai_compat", BaseURL: str(srv.URL), Modelo: "m", APIKey: str("sk-salva-11112222"), Capacidades: []string{"text"}}
	v, err := f.admin.Create(f.ctx, f.user, in)
	require.NoError(t, err)
	in.APIKey = nil
	res, err := f.admin.TestDraft(f.ctx, in, &v.ID)
	require.NoError(t, err)
	assert.False(t, res.OK)
	assert.Equal(t, "auth", res.ErroTipo)
	assert.Equal(t, "Chave invalida ou sem permissao.", res.Erro)
	assert.Equal(t, "Bearer sk-salva-11112222", auth)
}

func TestBootstrap_DevEGeminiUmaVez(t *testing.T) {
	f := newFx(t, nil)
	require.NoError(t, ai.Bootstrap(f.ctx, f.router, ai.BootstrapOptions{Dev: true, GeminiAPIKey: "AIza-teste", GeminiModel: "gemini-x"}, testLogger()))
	o, err := f.admin.GetOrdem(f.ctx, ai.EscopoGlobal, nil)
	require.NoError(t, err)
	for _, c := range ai.AllCapabilities {
		require.Len(t, o.Ordem[c], 2, c)
		assert.Equal(t, ai.NomeMockDev, o.Ordem[c][0].Nome, "mock e o 1o em %s", c)
		assert.Equal(t, ai.NomeGeminiMigrado, o.Ordem[c][1].Nome)
	}
	ps, _ := f.admin.List(f.ctx)
	require.Len(t, ps, 2)
	for _, p := range ps {
		if p.TipoAdaptador == "mock" {
			assert.False(t, p.Externo)
		} else {
			assert.True(t, p.Externo)
			assert.True(t, p.TemChave)
		}
	}
	require.NoError(t, f.admin.Delete(f.ctx, f.user, ps[0].ID, true))
	require.NoError(t, ai.Bootstrap(f.ctx, f.router, ai.BootstrapOptions{Dev: true, GeminiAPIKey: "AIza-teste"}, testLogger()))
	ps, _ = f.admin.List(f.ctx)
	assert.Len(t, ps, 1, "bootstrap roda uma vez so")
}

func TestRouter_MockDevNaoViraReservaDeExterno(t *testing.T) {
	f := newFx(t, consent{ok: false})
	ext := f.mock(t, "Externo", nil, true)
	dev := f.mock(t, ai.NomeMockDev, nil, false)

	// Atras do externo, sem consentimento: erro real, nunca resposta simulada.
	f.ordem(t, ai.CapText, ext.ID, dev.ID)
	_, _, err := f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{UsuarioID: &f.user})
	assert.True(t, errors.Is(err, ai.ErrConsentimentoNecessario))

	// Na frente (ex.: suite E2E), o mock responde.
	f.ordem(t, ai.CapText, dev.ID, ext.ID)
	_, info, err := f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{UsuarioID: &f.user})
	require.NoError(t, err)
	assert.Equal(t, dev.ID, info.ProviderID)
}

func TestRouter_MockDevNaoCobreFalhaDoExterno(t *testing.T) {
	f := newFx(t, nil)
	ruim := f.mock(t, "Externo fora", map[string]interface{}{"falha": "unavailable"}, true)
	dev := f.mock(t, ai.NomeMockDev, nil, false)
	f.ordem(t, ai.CapText, ruim.ID, dev.ID)
	_, _, err := f.router.Chat(f.ctx, ai.CapText, chat(), ai.CallMeta{UsuarioID: &f.user})
	require.Error(t, err, "com o externo fora do ar o usuario ve o erro, nao o mock")
}
