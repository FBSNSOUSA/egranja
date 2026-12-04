// Package ai e o Registro de Provedores de IA (D40, ADR-011).
//
// O administrador cadastra provedores (compativel-OpenAI, Anthropic, Gemini
// e, so em desenvolvimento, mock) e define a ordem de uso por capacidade. O
// Router resolve a cadeia (granja > global), aplica limite diario por
// usuario, orcamento mensal por provedor, circuit breaker e fallback, e
// registra cada chamada (latencia, tokens, custo estimado) sem guardar o
// texto do prompt (LGPD).
//
// Este pacote nao importa SDK de fornecedor: cada adaptador fala HTTP direto
// e fica num subpacote (openaicompat, anthropic, gemini, mock). Um adaptador
// novo e um Factory registrado no Registry, sem mexer no resto do sistema.
package ai

import (
	"context"
	"fmt"
	"net/http"
	"sort"
	"time"

	"github.com/google/uuid"
)

// Capability e uma capacidade de IA roteavel.
type Capability string

// Capacidades suportadas pelo registro.
const (
	CapText       Capability = "text"       // chat/completion
	CapVision     Capability = "vision"     // imagem + texto
	CapAudio      Capability = "audio"      // transcricao
	CapEmbeddings Capability = "embeddings" // vetores
)

// AllCapabilities lista as capacidades na ordem de exibicao.
var AllCapabilities = []Capability{CapText, CapVision, CapAudio, CapEmbeddings}

// ParseCapability valida o nome da capacidade.
func ParseCapability(s string) (Capability, bool) {
	for _, c := range AllCapabilities {
		if string(c) == s {
			return c, true
		}
	}
	return "", false
}

// Role e o papel de uma mensagem.
type Role string

// Papeis de mensagem.
const (
	RoleUser      Role = "user"
	RoleAssistant Role = "assistant"
)

// Part e um pedaco de mensagem: texto ou midia (imagem/audio em Data).
type Part struct {
	Text     string
	MIMEType string
	Data     []byte
}

// Message e uma mensagem do dialogo.
type Message struct {
	Role  Role
	Parts []Part
}

// TextMessage cria uma mensagem so de texto.
func TextMessage(role Role, text string) Message {
	return Message{Role: role, Parts: []Part{{Text: text}}}
}

// ChatRequest e o pedido neutro de chat.
type ChatRequest struct {
	System      string
	Messages    []Message
	MaxTokens   int
	Temperature *float64
}

// Usage e o consumo de tokens informado pelo provedor.
type Usage struct {
	InputTokens  int
	OutputTokens int
}

// Total soma entrada e saida.
func (u Usage) Total() int { return u.InputTokens + u.OutputTokens }

// ChatResponse e a resposta neutra de chat.
type ChatResponse struct {
	Text         string
	FinishReason string
	Usage        Usage
	Model        string
}

// ProviderConfig e o que o adaptador precisa para falar com o provedor.
type ProviderConfig struct {
	ID           uuid.UUID
	Nome         string
	Kind         string
	BaseURL      string
	Modelo       string
	Capabilities []Capability
	Opcoes       map[string]interface{}
	Timeout      time.Duration
	MaxTokens    int
}

// Opcao devolve uma opcao textual do provedor.
func (c ProviderConfig) Opcao(key string) string {
	if c.Opcoes == nil {
		return ""
	}
	if v, ok := c.Opcoes[key]; ok {
		if s, ok := v.(string); ok {
			return s
		}
		return fmt.Sprint(v)
	}
	return ""
}

// Adapter e implementado por cada tipo de provedor.
type Adapter interface {
	Kind() string
	Chat(ctx context.Context, req ChatRequest) (ChatResponse, error)
	Transcribe(ctx context.Context, audio Part, lang string) (string, Usage, error)
	Embed(ctx context.Context, texts []string) ([][]float32, Usage, error)
}

// Factory cria o adaptador. apiKey ja vem decifrada e so vive em memoria.
type Factory func(cfg ProviderConfig, apiKey string, hc *http.Client) (Adapter, error)

// Preset e um atalho do formulario: preenche URL base e sugere modelos.
// Os modelos sao so sugestoes editaveis; o modelo usado e sempre o salvo.
type Preset struct {
	Nome             string                 `json:"nome"`
	BaseURL          string                 `json:"base_url"`
	ModelosSugeridos []string               `json:"modelos_sugeridos"`
	Externo          bool                   `json:"externo"`
	Opcoes           map[string]interface{} `json:"opcoes,omitempty"`
}

// AdapterInfo descreve um tipo de adaptador para a tela de cadastro.
type AdapterInfo struct {
	Kind              string       `json:"tipo"`
	Nome              string       `json:"nome"`
	Capacidades       []Capability `json:"capacidades"`
	ExigeBaseURL      bool         `json:"exige_base_url"`
	BaseURLPadrao     string       `json:"base_url_padrao,omitempty"`
	ExigeChave        bool         `json:"exige_chave"`
	SoDesenvolvimento bool         `json:"so_desenvolvimento,omitempty"`
	Presets           []Preset     `json:"presets"`
}

// Supports informa se o adaptador suporta a capacidade.
func (i AdapterInfo) Supports(c Capability) bool {
	for _, x := range i.Capacidades {
		if x == c {
			return true
		}
	}
	return false
}

// AdapterSpec junta a descricao e o construtor.
type AdapterSpec struct {
	Info AdapterInfo
	New  Factory
}

// Registry guarda os tipos de adaptador disponiveis.
type Registry struct {
	specs map[string]AdapterSpec
}

// NewRegistry cria um registro vazio.
func NewRegistry() *Registry { return &Registry{specs: map[string]AdapterSpec{}} }

// Register adiciona (ou substitui) um tipo de adaptador.
func (r *Registry) Register(spec AdapterSpec) { r.specs[spec.Info.Kind] = spec }

// Get devolve o tipo de adaptador.
func (r *Registry) Get(kind string) (AdapterSpec, bool) {
	s, ok := r.specs[kind]
	return s, ok
}

// Infos lista os tipos em ordem alfabetica do identificador.
func (r *Registry) Infos() []AdapterInfo {
	out := make([]AdapterInfo, 0, len(r.specs))
	for _, s := range r.specs {
		out = append(out, s.Info)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Kind < out[j].Kind })
	return out
}
