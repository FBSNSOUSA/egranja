package ai

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// ValidationError lista erros por campo (422).
type ValidationError struct{ Fields map[string]string }

func (e *ValidationError) Error() string { return fmt.Sprintf("dados invalidos: %v", e.Fields) }

// ConflictError e um conflito de regra (409).
type ConflictError struct {
	Msg     string
	Details map[string]interface{}
}

func (e *ConflictError) Error() string { return e.Msg }

// ProviderInput e o corpo de criacao/edicao de provedor.
type ProviderInput struct {
	Nome                string                 `json:"nome"`
	TipoAdaptador       string                 `json:"tipo_adaptador"`
	BaseURL             *string                `json:"base_url"`
	Modelo              string                 `json:"modelo"`
	APIKey              *string                `json:"api_key"` // nil = manter; "" = remover
	Capacidades         []string               `json:"capacidades"`
	Opcoes              map[string]interface{} `json:"opcoes"`
	TimeoutMs           *int                   `json:"timeout_ms"`
	MaxTokens           *int                   `json:"max_tokens"`
	PrecoEntradaPorMTok *float64               `json:"preco_entrada_por_mtok"`
	PrecoSaidaPorMTok   *float64               `json:"preco_saida_por_mtok"`
	Moeda               *string                `json:"moeda"`
	LimiteCustoMensal   *float64               `json:"limite_custo_mensal"`
	Externo             *bool                  `json:"externo"`
	Ativo               *bool                  `json:"ativo"`
}

// ProviderView e o provedor como a API devolve (nunca a chave).
type ProviderView struct {
	ID                  uuid.UUID              `json:"id"`
	Nome                string                 `json:"nome"`
	TipoAdaptador       string                 `json:"tipo_adaptador"`
	BaseURL             *string                `json:"base_url"`
	Modelo              string                 `json:"modelo"`
	Capacidades         []string               `json:"capacidades"`
	Opcoes              map[string]interface{} `json:"opcoes"`
	TimeoutMs           int                    `json:"timeout_ms"`
	MaxTokens           int                    `json:"max_tokens"`
	PrecoEntradaPorMTok *float64               `json:"preco_entrada_por_mtok"`
	PrecoSaidaPorMTok   *float64               `json:"preco_saida_por_mtok"`
	Moeda               string                 `json:"moeda"`
	LimiteCustoMensal   *float64               `json:"limite_custo_mensal"`
	Externo             bool                   `json:"externo"`
	Ativo               bool                   `json:"ativo"`
	TemChave            bool                   `json:"tem_chave"`
	APIKeyLast4         *string                `json:"api_key_last4"`
	Breaker             string                 `json:"breaker"`
	CustoMes            float64                `json:"custo_mes"`
	OrcamentoEsgotado   bool                   `json:"orcamento_esgotado"`
	AdaptadorDisponivel bool                   `json:"adaptador_disponivel"`
	CreatedAt           time.Time              `json:"created_at"`
	UpdatedAt           time.Time              `json:"updated_at"`
}

// TestResult e o resultado do botao "testar conexao".
type TestResult struct {
	OK         bool   `json:"ok"`
	LatenciaMs int    `json:"latencia_ms"`
	Modelo     string `json:"modelo,omitempty"`
	Capacidade string `json:"capacidade,omitempty"`
	ErroTipo   string `json:"erro_tipo,omitempty"`
	Erro       string `json:"erro,omitempty"`
}

// ProviderRef e um item da ordem.
type ProviderRef struct {
	ID      uuid.UUID `json:"id"`
	Nome    string    `json:"nome"`
	Ativo   bool      `json:"ativo"`
	Externo bool      `json:"externo"`
	Breaker string    `json:"breaker"`
}

// OrdemView e a ordem de um escopo.
type OrdemView struct {
	EscopoTipo string                       `json:"escopo_tipo"`
	EscopoID   *uuid.UUID                   `json:"escopo_id"`
	Ordem      map[Capability][]ProviderRef `json:"ordem"`
	// SemProvedor lista as capacidades sem nenhum provedor ativo.
	SemProvedor []Capability `json:"sem_provedor"`
}

// ConfigView e a configuracao global do registro.
type ConfigView struct {
	LimiteDiarioUsuario int `json:"limite_diario_usuario"`
}

// Admin implementa as acoes de administracao do registro (so admin).
type Admin struct {
	router *Router
	store  *Store
	guard  *NetGuard
	now    func() time.Time
}

// NewAdmin cria o servico de administracao.
func NewAdmin(router *Router, guard *NetGuard) *Admin {
	return &Admin{router: router, store: router.store, guard: guard, now: router.now}
}

// Adaptadores lista os tipos de adaptador disponiveis neste ambiente.
func (a *Admin) Adaptadores() []AdapterInfo { return a.router.reg.Infos() }

func (a *Admin) view(ctx context.Context, p Provider) ProviderView {
	v := ProviderView{
		ID: p.ID, Nome: p.Nome, TipoAdaptador: p.TipoAdaptador, BaseURL: p.BaseURL, Modelo: p.Modelo,
		Capacidades: []string(p.Capacidades), Opcoes: map[string]interface{}(p.Opcoes), TimeoutMs: p.TimeoutMs,
		MaxTokens: p.MaxTokens, PrecoEntradaPorMTok: p.PrecoEntradaPorMTok, PrecoSaidaPorMTok: p.PrecoSaidaPorMTok,
		Moeda: p.Moeda, LimiteCustoMensal: p.LimiteCustoMensal, Externo: p.Externo, Ativo: p.Ativo,
		TemChave: len(p.APIKeyCiphertext) > 0, APIKeyLast4: p.APIKeyLast4, Breaker: a.router.breakers.State(p.ID),
		CreatedAt: p.CreatedAt, UpdatedAt: p.UpdatedAt,
	}
	if v.Capacidades == nil {
		v.Capacidades = []string{}
	}
	if v.Opcoes == nil {
		v.Opcoes = map[string]interface{}{}
	}
	_, v.AdaptadorDisponivel = a.router.reg.Get(p.TipoAdaptador)
	if c, err := a.store.CustoMes(ctx, p.ID, a.now()); err == nil {
		v.CustoMes = c
		v.OrcamentoEsgotado = p.LimiteCustoMensal != nil && c >= *p.LimiteCustoMensal
	}
	return v
}

// snapshot e o estado auditado (sem chave; so last4).
func snapshot(p Provider) JSONMap {
	m := JSONMap{
		"nome": p.Nome, "tipo_adaptador": p.TipoAdaptador, "modelo": p.Modelo, "capacidades": []string(p.Capacidades),
		"opcoes": map[string]interface{}(p.Opcoes), "timeout_ms": p.TimeoutMs, "max_tokens": p.MaxTokens,
		"moeda": p.Moeda, "externo": p.Externo, "ativo": p.Ativo, "tem_chave": len(p.APIKeyCiphertext) > 0,
	}
	if p.BaseURL != nil {
		m["base_url"] = *p.BaseURL
	}
	if p.APIKeyLast4 != nil {
		m["api_key_last4"] = *p.APIKeyLast4
	}
	if p.PrecoEntradaPorMTok != nil {
		m["preco_entrada_por_mtok"] = *p.PrecoEntradaPorMTok
	}
	if p.PrecoSaidaPorMTok != nil {
		m["preco_saida_por_mtok"] = *p.PrecoSaidaPorMTok
	}
	if p.LimiteCustoMensal != nil {
		m["limite_custo_mensal"] = *p.LimiteCustoMensal
	}
	return m
}

func (a *Admin) audit(ctx context.Context, actor uuid.UUID, acao, entidade string, id *uuid.UUID, antes, depois JSONMap) {
	var u *uuid.UUID
	if actor != uuid.Nil {
		u = &actor
	}
	_ = a.store.Audit(context.WithoutCancel(ctx), &AuditEntry{UsuarioID: u, Acao: acao, Entidade: entidade, EntidadeID: id, Antes: antes, Depois: depois})
}

// List lista os provedores.
func (a *Admin) List(ctx context.Context) ([]ProviderView, error) {
	ps, err := a.store.ListProviders(ctx)
	if err != nil {
		return nil, err
	}
	out := make([]ProviderView, 0, len(ps))
	for _, p := range ps {
		out = append(out, a.view(ctx, p))
	}
	return out, nil
}

// Get devolve um provedor.
func (a *Admin) Get(ctx context.Context, id uuid.UUID) (ProviderView, error) {
	p, err := a.store.GetProvider(ctx, id)
	if err != nil {
		return ProviderView{}, err
	}
	return a.view(ctx, *p), nil
}

// apply valida o input e preenche p (sem tocar na chave).
func (a *Admin) apply(in ProviderInput, p *Provider) error {
	f := map[string]string{}
	in.Nome = strings.TrimSpace(in.Nome)
	in.Modelo = strings.TrimSpace(in.Modelo)
	if in.Nome == "" || len(in.Nome) > 100 {
		f["nome"] = "Informe um nome de ate 100 caracteres."
	}
	spec, ok := a.router.reg.Get(in.TipoAdaptador)
	if !ok {
		f["tipo_adaptador"] = "Tipo de adaptador inválido ou indisponível neste ambiente."
	}
	if in.Modelo == "" || len(in.Modelo) > 120 {
		f["modelo"] = "Informe o modelo (ate 120 caracteres)."
	}
	var base *string
	if in.BaseURL != nil && strings.TrimSpace(*in.BaseURL) != "" {
		b := strings.TrimRight(strings.TrimSpace(*in.BaseURL), "/")
		base = &b
	}
	if ok {
		if spec.Info.ExigeBaseURL && base == nil {
			f["base_url"] = "URL base obrigatória para este adaptador."
		}
		if base != nil && in.TipoAdaptador != "mock" {
			if err := a.guard.ValidateBaseURL(*base); err != nil {
				f["base_url"] = err.Error()
			}
		}
	}
	caps := JSONList{}
	seen := map[string]bool{}
	for _, c := range in.Capacidades {
		cap, valid := ParseCapability(c)
		switch {
		case !valid:
			f["capacidades"] = "Capacidade inválida: " + c
		case ok && !spec.Info.Supports(cap):
			f["capacidades"] = fmt.Sprintf("O adaptador %s nao suporta %s.", in.TipoAdaptador, c)
		case !seen[c]:
			seen[c] = true
			caps = append(caps, c)
		}
	}
	if len(caps) == 0 && f["capacidades"] == "" {
		f["capacidades"] = "Marque ao menos uma capacidade."
	}
	timeout := 20000
	if in.TimeoutMs != nil {
		timeout = *in.TimeoutMs
	}
	if timeout < 1000 || timeout > 120000 {
		f["timeout_ms"] = "Timeout entre 1000 e 120000 ms."
	}
	maxTok := 1024
	if in.MaxTokens != nil {
		maxTok = *in.MaxTokens
	}
	if maxTok < 1 || maxTok > 128000 {
		f["max_tokens"] = "Máximo de tokens entre 1 e 128000."
	}
	for campo, v := range map[string]*float64{"preco_entrada_por_mtok": in.PrecoEntradaPorMTok, "preco_saida_por_mtok": in.PrecoSaidaPorMTok, "limite_custo_mensal": in.LimiteCustoMensal} {
		if v != nil && *v < 0 {
			f[campo] = "Valor não pode ser negativo."
		}
	}
	moeda := "USD"
	if in.Moeda != nil && *in.Moeda != "" {
		moeda = strings.ToUpper(strings.TrimSpace(*in.Moeda))
	}
	if len(moeda) != 3 {
		f["moeda"] = "Use o código de 3 letras (USD, BRL)."
	}
	if in.APIKey != nil && len(*in.APIKey) > 500 {
		f["api_key"] = "Chave longa demais."
	}
	if len(f) > 0 {
		return &ValidationError{Fields: f}
	}
	p.Nome, p.TipoAdaptador, p.BaseURL, p.Modelo, p.Capacidades = in.Nome, in.TipoAdaptador, base, in.Modelo, caps
	p.Opcoes = JSONMap(in.Opcoes)
	if p.Opcoes == nil {
		p.Opcoes = JSONMap{}
	}
	p.TimeoutMs, p.MaxTokens, p.Moeda = timeout, maxTok, moeda
	p.PrecoEntradaPorMTok, p.PrecoSaidaPorMTok, p.LimiteCustoMensal = in.PrecoEntradaPorMTok, in.PrecoSaidaPorMTok, in.LimiteCustoMensal
	p.Externo = true
	if in.Externo != nil {
		p.Externo = *in.Externo
	}
	if in.Ativo != nil {
		p.Ativo = *in.Ativo
	}
	return nil
}

func (a *Admin) setKey(p *Provider, key *string) error {
	if key == nil {
		return nil
	}
	k := strings.TrimSpace(*key)
	if k == "" {
		p.APIKeyCiphertext, p.APIKeyLast4 = nil, nil
		return nil
	}
	ct, err := a.router.box.Seal([]byte(k), p.ID[:])
	if err != nil {
		return err
	}
	l4 := Last4(k)
	p.APIKeyCiphertext, p.APIKeyLast4, p.KeyVersion = ct, &l4, KeyVersion
	return nil
}

// Create cadastra um provedor.
func (a *Admin) Create(ctx context.Context, actor uuid.UUID, in ProviderInput) (ProviderView, error) {
	p := Provider{ID: uuid.New(), Ativo: true, KeyVersion: KeyVersion}
	if err := a.apply(in, &p); err != nil {
		return ProviderView{}, err
	}
	if err := a.setKey(&p, in.APIKey); err != nil {
		return ProviderView{}, err
	}
	if actor != uuid.Nil {
		p.CriadoPor, p.AtualizadoPor = &actor, &actor
	}
	if err := a.store.CreateProvider(ctx, &p); err != nil {
		if isUniqueViolation(err) {
			return ProviderView{}, &ValidationError{Fields: map[string]string{"nome": "Ja existe um provedor com esse nome."}}
		}
		return ProviderView{}, err
	}
	a.audit(ctx, actor, "create", "provider", &p.ID, nil, snapshot(p))
	return a.view(ctx, p), nil
}

// Update edita o provedor (chave opcional: nil mantem, "" remove).
func (a *Admin) Update(ctx context.Context, actor uuid.UUID, id uuid.UUID, in ProviderInput) (ProviderView, error) {
	p, err := a.store.GetProvider(ctx, id)
	if err != nil {
		return ProviderView{}, err
	}
	antes := snapshot(*p)
	if err := a.apply(in, p); err != nil {
		return ProviderView{}, err
	}
	if err := a.setKey(p, in.APIKey); err != nil {
		return ProviderView{}, err
	}
	if actor != uuid.Nil {
		p.AtualizadoPor = &actor
	}
	if err := a.store.SaveProvider(ctx, p); err != nil {
		if isUniqueViolation(err) {
			return ProviderView{}, &ValidationError{Fields: map[string]string{"nome": "Ja existe um provedor com esse nome."}}
		}
		return ProviderView{}, err
	}
	acao := "update"
	if in.APIKey != nil {
		acao = "update_key"
	}
	a.audit(ctx, actor, acao, "provider", &p.ID, antes, snapshot(*p))
	return a.view(ctx, *p), nil
}

// SetAtivo ativa ou desativa o provedor.
func (a *Admin) SetAtivo(ctx context.Context, actor, id uuid.UUID, ativo bool) (ProviderView, error) {
	p, err := a.store.GetProvider(ctx, id)
	if err != nil {
		return ProviderView{}, err
	}
	antes := snapshot(*p)
	p.Ativo = ativo
	if actor != uuid.Nil {
		p.AtualizadoPor = &actor
	}
	if err := a.store.SaveProvider(ctx, p); err != nil {
		return ProviderView{}, err
	}
	acao := "deactivate"
	if ativo {
		acao = "activate"
	}
	a.audit(ctx, actor, acao, "provider", &p.ID, antes, snapshot(*p))
	return a.view(ctx, *p), nil
}

// Delete remove o provedor. Se ele for o unico ativo em alguma lista, exige forcar.
func (a *Admin) Delete(ctx context.Context, actor, id uuid.UUID, forcar bool) error {
	p, err := a.store.GetProvider(ctx, id)
	if err != nil {
		return err
	}
	if !forcar {
		listas, err := a.store.ListasOndeUnico(ctx, id)
		if err != nil {
			return err
		}
		if len(listas) > 0 {
			return &ConflictError{
				Msg:     "Este provedor e o unico ativo em uma ou mais capacidades; remova mesmo assim com forcar=true.",
				Details: map[string]interface{}{"listas": listas},
			}
		}
	}
	if err := a.store.DeleteProvider(ctx, id); err != nil {
		return err
	}
	a.router.breakers.Reset(id)
	a.audit(ctx, actor, "delete", "provider", &id, snapshot(*p), nil)
	return nil
}

// Test testa a conexao do provedor salvo.
func (a *Admin) Test(ctx context.Context, actor, id uuid.UUID) (TestResult, error) {
	p, err := a.store.GetProvider(ctx, id)
	if err != nil {
		return TestResult{}, err
	}
	ad, err := a.router.AdapterFor(*p)
	res := TestResult{}
	if err != nil {
		res.ErroTipo, res.Erro = ErrorType(err), MensagemErro(err)
	} else {
		res = a.runTest(ctx, ad, *p)
	}
	a.audit(ctx, actor, "test", "provider", &id, nil, JSONMap{"ok": res.OK, "erro_tipo": res.ErroTipo, "latencia_ms": res.LatenciaMs})
	return res, nil
}

// TestDraft testa os dados do formulario antes de salvar (a chave nao e
// persistida). Com existingID e sem api_key, usa a chave ja salva.
func (a *Admin) TestDraft(ctx context.Context, in ProviderInput, existingID *uuid.UUID) (TestResult, error) {
	p := Provider{ID: uuid.New(), Ativo: true}
	if err := a.apply(in, &p); err != nil {
		return TestResult{}, err
	}
	key := ""
	if in.APIKey != nil {
		key = strings.TrimSpace(*in.APIKey)
	} else if existingID != nil {
		old, err := a.store.GetProvider(ctx, *existingID)
		if err != nil {
			return TestResult{}, err
		}
		if len(old.APIKeyCiphertext) > 0 {
			pt, err := a.router.box.Open(old.APIKeyCiphertext, old.ID[:])
			if err != nil {
				return TestResult{OK: false, ErroTipo: "auth", Erro: "Nao foi possivel decifrar a chave salva."}, nil
			}
			key = string(pt)
		}
	}
	spec, _ := a.router.reg.Get(p.TipoAdaptador)
	cfg := p.Config()
	ad, err := spec.New(cfg, key, a.router.httpc(cfg.Timeout))
	if err != nil {
		return TestResult{OK: false, ErroTipo: ErrorType(err), Erro: MensagemErro(err)}, nil
	}
	return a.runTest(ctx, ad, p), nil
}

func (a *Admin) runTest(ctx context.Context, ad Adapter, p Provider) TestResult {
	ctx, cancel := context.WithTimeout(ctx, time.Duration(p.TimeoutMs)*time.Millisecond)
	defer cancel()
	inicio := time.Now()
	res := TestResult{}
	var err error
	switch {
	case p.HasCapability(CapText) || p.HasCapability(CapVision):
		res.Capacidade = string(CapText)
		var out ChatResponse
		out, err = ad.Chat(ctx, ChatRequest{Messages: []Message{TextMessage(RoleUser, "Responda apenas: ok")}, MaxTokens: 5})
		res.Modelo = out.Model
	case p.HasCapability(CapEmbeddings):
		res.Capacidade = string(CapEmbeddings)
		_, _, err = ad.Embed(ctx, []string{"teste de conexao"})
		res.Modelo = p.Modelo
	default:
		res.Capacidade = string(CapAudio)
		_, _, err = ad.Transcribe(ctx, Part{MIMEType: "audio/wav", Data: silentWAV()}, "pt")
		res.Modelo = p.Modelo
	}
	res.LatenciaMs = int(time.Since(inicio) / time.Millisecond)
	if err != nil {
		res.ErroTipo, res.Erro = ErrorType(err), MensagemErro(err)
		return res
	}
	res.OK = true
	return res
}

// silentWAV gera 0,25 s de silencio (16 kHz, mono, 16 bits) para testar transcricao.
func silentWAV() []byte {
	const rate, n = 16000, 4000
	var b bytes.Buffer
	data := n * 2
	b.WriteString("RIFF")
	_ = binary.Write(&b, binary.LittleEndian, uint32(36+data))
	b.WriteString("WAVEfmt ")
	for _, v := range []interface{}{uint32(16), uint16(1), uint16(1), uint32(rate), uint32(rate * 2), uint16(2), uint16(16)} {
		_ = binary.Write(&b, binary.LittleEndian, v)
	}
	b.WriteString("data")
	_ = binary.Write(&b, binary.LittleEndian, uint32(data))
	b.Write(make([]byte, data))
	return b.Bytes()
}

// ParseEscopo valida escopo_tipo/escopo_id.
func ParseEscopo(tipo, id string) (string, *uuid.UUID, error) {
	if tipo == "" {
		tipo = EscopoGlobal
	}
	switch tipo {
	case EscopoGlobal:
		return tipo, nil, nil
	case EscopoGranja, EscopoCliente:
		u, err := uuid.Parse(id)
		if err != nil {
			return "", nil, &ValidationError{Fields: map[string]string{"escopo_id": "Informe o ID do escopo."}}
		}
		return tipo, &u, nil
	}
	return "", nil, &ValidationError{Fields: map[string]string{"escopo_tipo": "Use global, granja ou cliente."}}
}

// GetOrdem devolve a ordem do escopo com os nomes dos provedores.
func (a *Admin) GetOrdem(ctx context.Context, escopoTipo string, escopoID *uuid.UUID) (OrdemView, error) {
	ordem, err := a.store.GetOrdem(ctx, escopoTipo, escopoID)
	if err != nil {
		return OrdemView{}, err
	}
	ps, err := a.store.ListProviders(ctx)
	if err != nil {
		return OrdemView{}, err
	}
	byID := map[uuid.UUID]Provider{}
	for _, p := range ps {
		byID[p.ID] = p
	}
	v := OrdemView{EscopoTipo: escopoTipo, EscopoID: escopoID, Ordem: map[Capability][]ProviderRef{}, SemProvedor: []Capability{}}
	for _, c := range AllCapabilities {
		refs := []ProviderRef{}
		algumAtivo := false
		for _, id := range ordem[c] {
			p, ok := byID[id]
			if !ok {
				continue
			}
			refs = append(refs, ProviderRef{ID: p.ID, Nome: p.Nome, Ativo: p.Ativo, Externo: p.Externo, Breaker: a.router.breakers.State(p.ID)})
			algumAtivo = algumAtivo || p.Ativo
		}
		v.Ordem[c] = refs
		if !algumAtivo {
			v.SemProvedor = append(v.SemProvedor, c)
		}
	}
	return v, nil
}

// SetOrdem substitui a lista de uma capacidade no escopo.
func (a *Admin) SetOrdem(ctx context.Context, actor uuid.UUID, escopoTipo string, escopoID *uuid.UUID, c Capability, ids []uuid.UUID) (OrdemView, error) {
	seen := map[uuid.UUID]bool{}
	for _, id := range ids {
		if seen[id] {
			return OrdemView{}, &ValidationError{Fields: map[string]string{"provider_ids": "Provedor repetido na lista."}}
		}
		seen[id] = true
		p, err := a.store.GetProvider(ctx, id)
		if errors.Is(err, ErrProviderNotFound) {
			return OrdemView{}, &ValidationError{Fields: map[string]string{"provider_ids": "Provedor inexistente: " + id.String()}}
		}
		if err != nil {
			return OrdemView{}, err
		}
		if !p.HasCapability(c) {
			return OrdemView{}, &ValidationError{Fields: map[string]string{"provider_ids": fmt.Sprintf("O provedor %q nao tem a capacidade %s.", p.Nome, c)}}
		}
	}
	antes, _ := a.store.GetOrdem(ctx, escopoTipo, escopoID)
	if err := a.store.SetOrdem(ctx, escopoTipo, escopoID, c, ids); err != nil {
		return OrdemView{}, err
	}
	strs := func(xs []uuid.UUID) []string {
		out := make([]string, 0, len(xs))
		for _, x := range xs {
			out = append(out, x.String())
		}
		return out
	}
	a.audit(ctx, actor, "reorder", "ordem", escopoID,
		JSONMap{"escopo_tipo": escopoTipo, "capacidade": string(c), "provider_ids": strs(antes[c])},
		JSONMap{"escopo_tipo": escopoTipo, "capacidade": string(c), "provider_ids": strs(ids)})
	return a.GetOrdem(ctx, escopoTipo, escopoID)
}

// ResetBreaker fecha o circuito do provedor.
func (a *Admin) ResetBreaker(ctx context.Context, actor, id uuid.UUID) error {
	if _, err := a.store.GetProvider(ctx, id); err != nil {
		return err
	}
	a.router.breakers.Reset(id)
	a.audit(ctx, actor, "breaker_reset", "provider", &id, nil, nil)
	return nil
}

// UsoView e o painel de uso e custo do mes.
type UsoView struct {
	Mes        string      `json:"mes"`
	Provedores []UsoRow    `json:"provedores"`
	Dias       []UsoDiaRow `json:"dias"`
	Total      UsoRow      `json:"total"`
}

// Uso devolve o painel do mes (YYYY-MM; vazio = mes atual).
func (a *Admin) Uso(ctx context.Context, mes string, providerID *uuid.UUID) (UsoView, error) {
	ref := a.now().UTC()
	if mes != "" {
		t, err := time.Parse("2006-01", mes)
		if err != nil {
			return UsoView{}, &ValidationError{Fields: map[string]string{"mes": "Use o formato AAAA-MM."}}
		}
		ref = t
	}
	rows, dias, err := a.store.Uso(ctx, ref, providerID)
	if err != nil {
		return UsoView{}, err
	}
	if rows == nil {
		rows = []UsoRow{}
	}
	if dias == nil {
		dias = []UsoDiaRow{}
	}
	tot := UsoRow{ProviderNome: "Total"}
	for _, r := range rows {
		tot.Chamadas += r.Chamadas
		tot.Falhas += r.Falhas
		tot.Fallbacks += r.Fallbacks
		tot.TokensEntrada += r.TokensEntrada
		tot.TokensSaida += r.TokensSaida
		tot.Custo += r.Custo
		if r.LatenciaP95 > tot.LatenciaP95 {
			tot.LatenciaP95 = r.LatenciaP95
		}
	}
	return UsoView{Mes: ref.Format("2006-01"), Provedores: rows, Dias: dias, Total: tot}, nil
}

// Auditoria lista a trilha de alteracoes.
func (a *Admin) Auditoria(ctx context.Context, page, pageSize int) ([]AuditEntry, int64, error) {
	return a.store.ListAudit(ctx, page, pageSize)
}

// GetConfig devolve a configuracao global.
func (a *Admin) GetConfig(ctx context.Context) ConfigView {
	return ConfigView{LimiteDiarioUsuario: a.router.LimiteDiario(ctx)}
}

// SetConfig altera a configuracao global.
func (a *Admin) SetConfig(ctx context.Context, actor uuid.UUID, in ConfigView) (ConfigView, error) {
	if in.LimiteDiarioUsuario < 0 || in.LimiteDiarioUsuario > 100000 {
		return ConfigView{}, &ValidationError{Fields: map[string]string{"limite_diario_usuario": "Use um valor entre 0 (sem limite) e 100000."}}
	}
	antes := a.GetConfig(ctx)
	if err := a.store.SetConfig(ctx, ConfigLimiteDiario, strconv.Itoa(in.LimiteDiarioUsuario)); err != nil {
		return ConfigView{}, err
	}
	a.audit(ctx, actor, "config", "config", nil,
		JSONMap{"limite_diario_usuario": antes.LimiteDiarioUsuario}, JSONMap{"limite_diario_usuario": in.LimiteDiarioUsuario})
	return a.GetConfig(ctx), nil
}

func isUniqueViolation(err error) bool {
	return err != nil && (errors.Is(err, gorm.ErrDuplicatedKey) || strings.Contains(err.Error(), "SQLSTATE 23505") || strings.Contains(err.Error(), "duplicate key"))
}
