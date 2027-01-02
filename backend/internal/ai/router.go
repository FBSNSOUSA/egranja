package ai

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"sync"
	"time"

	"github.com/google/uuid"
)

// CallMeta descreve quem chama e para que (vai para o log de chamadas).
type CallMeta struct {
	UsuarioID    *uuid.UUID
	LoteID       *uuid.UUID
	GranjaID     *uuid.UUID
	Finalidade   string // chat_assistente, analise, transcricao, teste...
	PromptNome   string
	PromptVersao int
	// SemCota dispensa o limite diario (tarefas do sistema, teste de conexao).
	SemCota bool
}

// CallInfo resume a chamada bem-sucedida.
type CallInfo struct {
	ProviderID    uuid.UUID `json:"provider_id"`
	ProviderNome  string    `json:"provider_nome"`
	Modelo        string    `json:"modelo"`
	Externo       bool      `json:"externo"`
	Tentativas    int       `json:"tentativas"`
	Fallback      bool      `json:"fallback"`
	LatenciaMs    int       `json:"latencia_ms"`
	CustoEstimado float64   `json:"custo_estimado"`
	Usage         Usage     `json:"-"`
}

// RouterOptions configura o roteador.
type RouterOptions struct {
	Registry *Registry
	Box      *SecretBox
	Guard    *NetGuard
	Notifier Notifier
	Consent  Consentimentos
	Logger   *slog.Logger
	Breaker  BreakerConfig
	// LimiteDiarioPadrao vale quando ai_config nao define o limite.
	LimiteDiarioPadrao int
	// HTTPClient permite injetar o cliente (testes); nil = NewHTTPClient com o guarda.
	HTTPClient func(timeout time.Duration) *http.Client
	Now        func() time.Time
}

// Router escolhe o provedor por capacidade, com fallback, breaker,
// orcamento mensal e limite diario por usuario.
type Router struct {
	store    *Store
	reg      *Registry
	box      *SecretBox
	breakers *BreakerSet
	notifier Notifier
	consent  Consentimentos
	logger   *slog.Logger
	limite   int
	httpc    func(time.Duration) *http.Client
	now      func() time.Time

	mu      sync.Mutex
	alertas map[string]time.Time // dedupe de alertas por chave
}

// NewRouter monta o roteador.
func NewRouter(store *Store, o RouterOptions) *Router {
	r := &Router{
		store: store, reg: o.Registry, box: o.Box, notifier: o.Notifier, consent: o.Consent,
		logger: o.Logger, limite: o.LimiteDiarioPadrao, httpc: o.HTTPClient, now: o.Now,
		alertas: map[string]time.Time{},
	}
	if r.logger == nil {
		r.logger = slog.New(slog.NewTextHandler(discard{}, nil))
	}
	if r.notifier == nil {
		r.notifier = LogNotifier{Logger: r.logger}
	}
	if r.consent == nil {
		r.consent = ConsentimentoPresumido{Logger: r.logger}
	}
	if r.now == nil {
		r.now = time.Now
	}
	if r.httpc == nil {
		guard := o.Guard
		r.httpc = func(t time.Duration) *http.Client { return NewHTTPClient(t, guard) }
	}
	if r.box == nil {
		r.box = NewDevSecretBox()
	}
	r.breakers = NewBreakerSet(o.Breaker, r.onBreakerOpen)
	return r
}

type discard struct{}

func (discard) Write(p []byte) (int, error) { return len(p), nil }

// Store expoe o store.
func (r *Router) Store() *Store { return r.store }

// Registry expoe o registro de adaptadores.
func (r *Router) Registry() *Registry { return r.reg }

// Breakers expoe os breakers (painel e reset).
func (r *Router) Breakers() *BreakerSet { return r.breakers }

// LimiteDiario devolve o limite vigente por usuario/dia (0 = sem limite).
func (r *Router) LimiteDiario(ctx context.Context) int {
	return r.store.GetConfigInt(ctx, ConfigLimiteDiario, r.limite)
}

func (r *Router) onBreakerOpen(id uuid.UUID) {
	nome := id.String()
	if p, err := r.store.GetProvider(context.Background(), id); err == nil {
		nome = p.Nome
	}
	r.alertar("breaker:"+id.String(), time.Minute, "Provedor de IA fora da fila",
		fmt.Sprintf("O provedor %q falhou seguidamente e saiu temporariamente da fila (circuit breaker aberto).", nome))
}

// alertar envia o alerta no maximo uma vez por janela e chave.
func (r *Router) alertar(chave string, janela time.Duration, titulo, msg string) {
	r.mu.Lock()
	if t, ok := r.alertas[chave]; ok && r.now().Sub(t) < janela {
		r.mu.Unlock()
		return
	}
	r.alertas[chave] = r.now()
	r.mu.Unlock()
	r.notifier.NotificarAdmins(context.Background(), titulo, msg)
}

// AdapterFor monta o adaptador do provedor (decifra a chave em memoria).
func (r *Router) AdapterFor(p Provider) (Adapter, error) {
	spec, ok := r.reg.Get(p.TipoAdaptador)
	if !ok {
		return nil, NewProviderError(ErrUnsupported, 0, "adaptador "+p.TipoAdaptador+" indisponivel neste ambiente")
	}
	key := ""
	if len(p.APIKeyCiphertext) > 0 {
		pt, err := r.box.Open(p.APIKeyCiphertext, p.ID[:])
		if err != nil {
			return nil, NewProviderError(ErrAuth, 0, "nao foi possivel decifrar a chave (AI_MASTER_KEY mudou?)")
		}
		key = string(pt)
	}
	cfg := p.Config()
	return spec.New(cfg, key, r.httpc(cfg.Timeout))
}

// Chat executa o chat na capacidade (text ou vision).
func (r *Router) Chat(ctx context.Context, c Capability, req ChatRequest, meta CallMeta) (ChatResponse, CallInfo, error) {
	var resp ChatResponse
	info, err := r.run(ctx, c, meta, func(ctx context.Context, a Adapter, p Provider) (Usage, string, error) {
		rq := req
		if rq.MaxTokens <= 0 || rq.MaxTokens > p.MaxTokens {
			rq.MaxTokens = p.MaxTokens
		}
		out, err := a.Chat(ctx, rq)
		if err == nil {
			resp = out
		}
		return out.Usage, out.Model, err
	})
	return resp, info, err
}

// Transcribe transcreve audio (capacidade audio).
func (r *Router) Transcribe(ctx context.Context, audio Part, lang string, meta CallMeta) (string, CallInfo, error) {
	var text string
	info, err := r.run(ctx, CapAudio, meta, func(ctx context.Context, a Adapter, p Provider) (Usage, string, error) {
		t, u, err := a.Transcribe(ctx, audio, lang)
		text = t
		return u, p.Modelo, err
	})
	return text, info, err
}

// Embed gera vetores (capacidade embeddings).
func (r *Router) Embed(ctx context.Context, texts []string, meta CallMeta) ([][]float32, CallInfo, error) {
	var vecs [][]float32
	info, err := r.run(ctx, CapEmbeddings, meta, func(ctx context.Context, a Adapter, p Provider) (Usage, string, error) {
		v, u, err := a.Embed(ctx, texts)
		vecs = v
		return u, p.Modelo, err
	})
	return vecs, info, err
}

type callFn func(ctx context.Context, a Adapter, p Provider) (Usage, string, error)

func (r *Router) run(ctx context.Context, c Capability, meta CallMeta, fn callFn) (CallInfo, error) {
	now := r.now()
	reservou := false
	if meta.UsuarioID != nil && !meta.SemCota {
		ok, err := r.store.ReservarCota(ctx, *meta.UsuarioID, now, r.LimiteDiario(ctx))
		if err != nil {
			return CallInfo{}, err
		}
		if !ok {
			return CallInfo{}, ErrLimiteDiario
		}
		reservou = true
	}
	info, err := r.tryChain(ctx, c, meta, fn)
	if err != nil && reservou && !errors.Is(err, ErrBadRequest) && !errors.Is(err, ErrSafety) {
		// Falha nossa ou dos provedores nao consome a cota do usuario.
		if lerr := r.store.LiberarCota(context.WithoutCancel(ctx), *meta.UsuarioID, now); lerr != nil {
			r.logger.Error("falha ao liberar cota de IA", slog.Any("error", lerr))
		}
	}
	return info, err
}

// ehMockDev reconhece o mock de desenvolvimento criado no bootstrap.
func ehMockDev(p Provider) bool { return p.TipoAdaptador == "mock" && p.Nome == NomeMockDev }

func (r *Router) tryChain(ctx context.Context, c Capability, meta CallMeta, fn callFn) (CallInfo, error) {
	chain, err := r.store.Chain(ctx, meta.GranjaID, c)
	if err != nil {
		return CallInfo{}, err
	}
	ativos := chain[:0:0]
	temExterno := false
	for _, p := range chain {
		if p.Ativo && p.HasCapability(c) {
			// O mock de desenvolvimento so responde quando o admin o pos antes
			// de qualquer provedor externo (ex.: suite E2E). Atras de um externo
			// ele nao vira reserva: sem consentimento ou com o externo fora do
			// ar, o usuario recebe o erro real, nunca uma resposta simulada.
			if ehMockDev(p) && temExterno {
				continue
			}
			ativos = append(ativos, p)
			temExterno = temExterno || p.Externo
		}
	}
	if len(ativos) == 0 {
		return CallInfo{}, ErrSemProvedor
	}
	// LGPD (D60): sem consentimento, so provedores internos, sem fallback para fora.
	if temExterno && meta.UsuarioID != nil {
		ok, err := r.consent.Tem(ctx, *meta.UsuarioID, FinalidadeIAExterna)
		if err != nil {
			return CallInfo{}, err
		}
		if !ok {
			internos := ativos[:0:0]
			for _, p := range ativos {
				if !p.Externo {
					internos = append(internos, p)
				}
			}
			if len(internos) == 0 {
				return CallInfo{}, ErrConsentimentoNecessario
			}
			ativos = internos
		}
	}

	var lastErr error
	tentativa := 0
	for _, p := range ativos {
		if p.LimiteCustoMensal != nil {
			custo, err := r.store.CustoMes(ctx, p.ID, r.now())
			if err == nil && custo >= *p.LimiteCustoMensal {
				mes := r.now().UTC().Format("2006-01")
				r.alertar("orcamento:"+p.ID.String()+":"+mes, 31*24*time.Hour, "Orcamento de IA esgotado",
					fmt.Sprintf("O provedor %q atingiu o teto de custo mensal (%.2f %s) em %s e saiu da fila ate o proximo mes.",
						p.Nome, *p.LimiteCustoMensal, p.Moeda, mes))
				lastErr = NewProviderError(ErrQuota, 0, "orcamento mensal esgotado")
				continue
			}
		}
		if !r.breakers.Allow(p.ID) {
			lastErr = NewProviderError(ErrUnavailable, 0, "circuit breaker aberto")
			continue
		}
		tentativa++
		info, err := r.call(ctx, p, c, meta, tentativa, fn)
		if err == nil {
			r.breakers.Success(p.ID)
			return info, nil
		}
		lastErr = err
		if errors.Is(err, ErrAuth) {
			r.alertar("auth:"+p.ID.String(), time.Hour, "Chave de IA recusada",
				fmt.Sprintf("O provedor %q recusou a chave de API. Revise o cadastro.", p.Nome))
		}
		if !Retryable(err) {
			// O provedor respondeu (pedido invalido ou bloqueio): esta saudavel.
			r.breakers.Success(p.ID)
			return CallInfo{}, err
		}
		r.breakers.Failure(p.ID)
	}
	// %w duplo: o chamador distingue tempo esgotado e limite do provedor (D141).
	return CallInfo{}, fmt.Errorf("%w: todos os provedores falharam (ultimo erro: %w)", ErrUnavailable, lastErr)
}

func (r *Router) call(ctx context.Context, p Provider, c Capability, meta CallMeta, tentativa int, fn callFn) (CallInfo, error) {
	inicio := r.now()
	a, err := r.AdapterFor(p)
	var usage Usage
	model := p.Modelo
	if err == nil {
		timeout := time.Duration(p.TimeoutMs) * time.Millisecond
		ctxP, cancel := context.WithTimeout(ctx, timeout)
		var m string
		usage, m, err = fn(ctxP, a, p)
		cancel()
		if m != "" {
			model = m
		}
		if err != nil && ctxP.Err() == context.DeadlineExceeded && !errors.Is(err, ErrTimeout) {
			err = NewProviderError(ErrTimeout, 0, "tempo limite do provedor")
		}
	}
	lat := int(r.now().Sub(inicio) / time.Millisecond)
	custo := 0.0
	if err == nil {
		custo = p.Custo(usage)
	}
	log := &CallLog{
		ProviderID: &p.ID, ProviderNome: p.Nome, Modelo: truncate(model, 120), Capacidade: string(c),
		Finalidade: meta.Finalidade, UsuarioID: meta.UsuarioID, LoteID: meta.LoteID, GranjaID: meta.GranjaID,
		Tentativa: tentativa, Fallback: tentativa > 1, Sucesso: err == nil, LatenciaMs: lat,
		TokensEntrada: usage.InputTokens, TokensSaida: usage.OutputTokens, CustoEstimado: custo,
	}
	if log.Finalidade == "" {
		log.Finalidade = "outra"
	}
	if meta.PromptNome != "" {
		pn, pv := meta.PromptNome, meta.PromptVersao
		log.PromptNome, log.PromptVersao = &pn, &pv
	}
	if err != nil {
		t := ErrorType(err)
		log.ErroTipo = &t
		r.logger.Warn("chamada de IA falhou", slog.String("provedor", p.Nome), slog.String("erro_tipo", t),
			slog.String("detalhe", Sanitize(err.Error())))
	}
	if lerr := r.store.LogCall(context.WithoutCancel(ctx), log); lerr != nil {
		r.logger.Error("falha ao gravar ai_call_log", slog.Any("error", lerr))
	}
	if err != nil {
		return CallInfo{}, err
	}
	return CallInfo{
		ProviderID: p.ID, ProviderNome: p.Nome, Modelo: model, Externo: p.Externo, Tentativas: tentativa,
		Fallback: tentativa > 1, LatenciaMs: lat, CustoEstimado: custo, Usage: usage,
	}, nil
}

// ProvedoresExternos lista os nomes dos provedores externos ativos que a IA
// do escopo pode usar (aviso LGPD ao titular).
func (r *Router) ProvedoresExternos(ctx context.Context, granjaID *uuid.UUID) ([]string, error) {
	seen := map[uuid.UUID]bool{}
	var out []string
	for _, c := range AllCapabilities {
		chain, err := r.store.Chain(ctx, granjaID, c)
		if err != nil {
			return nil, err
		}
		for _, p := range chain {
			if p.Ativo && p.Externo && !seen[p.ID] {
				seen[p.ID] = true
				out = append(out, p.Nome)
			}
		}
	}
	return out, nil
}

// PrecisaConsentimento diz se a proxima consulta de texto do usuario so pode
// ser atendida por um provedor externo e ele ainda nao consentiu (LGPD, D60):
// o app pede o consentimento antes de perguntar.
func (r *Router) PrecisaConsentimento(ctx context.Context, granjaID *uuid.UUID, usuarioID uuid.UUID) bool {
	chain, err := r.store.Chain(ctx, granjaID, CapText)
	if err != nil {
		return false
	}
	primeiroExterno := false
	for _, p := range chain {
		if p.Ativo && p.HasCapability(CapText) {
			primeiroExterno = p.Externo
			break
		}
	}
	if !primeiroExterno {
		return false
	}
	ok, err := r.consent.Tem(ctx, usuarioID, FinalidadeIAExterna)
	return err == nil && !ok
}

// Disponivel informa se ha ao menos um provedor ativo para a capacidade.
func (r *Router) Disponivel(ctx context.Context, granjaID *uuid.UUID, c Capability) bool {
	chain, err := r.store.Chain(ctx, granjaID, c)
	if err != nil {
		return false
	}
	for _, p := range chain {
		if p.Ativo && p.HasCapability(c) {
			return true
		}
	}
	return false
}
