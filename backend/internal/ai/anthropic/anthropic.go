// Package anthropic implementa o adaptador da Anthropic Messages API
// (POST {base}/v1/messages, headers x-api-key e anthropic-version) por HTTP
// direto. Capacidades: texto e visao. Audio e embeddings: ErrUnsupported.
//
// Opcoes reconhecidas: "anthropic_version" (padrao 2026-10-21). Nessa
// versao a API rejeita temperature/top_p/top_k, entao o adaptador nao envia
// parametros de amostragem.
package anthropic

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"strings"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
)

// Kind e o identificador do adaptador.
const Kind = "anthropic"

// DefaultBaseURL e a URL publica da API.
const DefaultBaseURL = "https://api.anthropic.com"

// DefaultVersion e o header anthropic-version usado quando nao configurado.
const DefaultVersion = "2026-10-21"

// Spec descreve o adaptador para o registro.
func Spec() ai.AdapterSpec {
	return ai.AdapterSpec{
		Info: ai.AdapterInfo{
			Kind:          Kind,
			Nome:          "Anthropic (Claude)",
			Capacidades:   []ai.Capability{ai.CapText, ai.CapVision},
			BaseURLPadrao: DefaultBaseURL,
			ExigeChave:    true,
			Presets: []ai.Preset{{
				Nome: "Anthropic", BaseURL: DefaultBaseURL, Externo: true,
				ModelosSugeridos: []string{"claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"},
			}},
		},
		New: New,
	}
}

type adapter struct {
	cfg ai.ProviderConfig
	key string
	hc  *http.Client
}

// New cria o adaptador.
func New(cfg ai.ProviderConfig, apiKey string, hc *http.Client) (ai.Adapter, error) {
	if cfg.BaseURL == "" {
		cfg.BaseURL = DefaultBaseURL
	}
	return &adapter{cfg: cfg, key: apiKey, hc: hc}, nil
}

func (a *adapter) Kind() string { return Kind }

type source struct {
	Type      string `json:"type"`
	MediaType string `json:"media_type"`
	Data      string `json:"data"`
}

type block struct {
	Type   string  `json:"type"`
	Text   string  `json:"text,omitempty"`
	Source *source `json:"source,omitempty"`
}

type message struct {
	Role    string  `json:"role"`
	Content []block `json:"content"`
}

type request struct {
	Model     string    `json:"model"`
	MaxTokens int       `json:"max_tokens"`
	System    string    `json:"system,omitempty"`
	Messages  []message `json:"messages"`
}

type response struct {
	Model      string `json:"model"`
	StopReason string `json:"stop_reason"`
	Content    []struct {
		Type string `json:"type"`
		Text string `json:"text"`
	} `json:"content"`
	Usage struct {
		InputTokens  int `json:"input_tokens"`
		OutputTokens int `json:"output_tokens"`
	} `json:"usage"`
}

func extractErr(raw []byte) (error, string) {
	var e struct {
		Error struct {
			Type    string `json:"type"`
			Message string `json:"message"`
		} `json:"error"`
	}
	if json.Unmarshal(raw, &e) != nil || e.Error.Type == "" {
		return nil, ""
	}
	var kind error
	switch e.Error.Type {
	case "overloaded_error", "api_error":
		kind = ai.ErrUnavailable
	case "rate_limit_error":
		kind = ai.ErrRateLimited
	case "authentication_error", "permission_error":
		kind = ai.ErrAuth
	case "billing_error":
		kind = ai.ErrQuota
	case "not_found_error":
		kind = ai.ErrNotFound
	case "invalid_request_error", "request_too_large":
		kind = ai.ErrBadRequest
	}
	return kind, e.Error.Type + ": " + e.Error.Message
}

func (a *adapter) Chat(ctx context.Context, req ai.ChatRequest) (ai.ChatResponse, error) {
	maxTokens := req.MaxTokens
	if maxTokens <= 0 {
		maxTokens = a.cfg.MaxTokens
	}
	if maxTokens <= 0 {
		maxTokens = 1024
	}
	body := request{Model: a.cfg.Modelo, MaxTokens: maxTokens, System: req.System}
	for _, m := range req.Messages {
		msg := message{Role: string(m.Role)}
		for _, p := range m.Parts {
			if len(p.Data) > 0 {
				msg.Content = append(msg.Content, block{Type: "image", Source: &source{
					Type: "base64", MediaType: p.MIMEType, Data: base64.StdEncoding.EncodeToString(p.Data),
				}})
			} else if p.Text != "" {
				msg.Content = append(msg.Content, block{Type: "text", Text: p.Text})
			}
		}
		body.Messages = append(body.Messages, msg)
	}
	version := a.cfg.Opcao("anthropic_version")
	if version == "" {
		version = DefaultVersion
	}
	headers := map[string]string{"x-api-key": a.key, "anthropic-version": version}

	var out response
	if err := ai.DoJSON(ctx, a.hc, http.MethodPost, ai.JoinURL(a.cfg.BaseURL, "v1/messages"), headers, body, &out, extractErr); err != nil {
		return ai.ChatResponse{}, err
	}
	if out.StopReason == "refusal" {
		return ai.ChatResponse{}, ai.NewProviderError(ai.ErrSafety, 200, "stop_reason=refusal")
	}
	var sb strings.Builder
	for _, c := range out.Content {
		if c.Type == "text" {
			sb.WriteString(c.Text)
		}
	}
	model := out.Model
	if model == "" {
		model = a.cfg.Modelo
	}
	return ai.ChatResponse{
		Text:         sb.String(),
		FinishReason: out.StopReason,
		Usage:        ai.Usage{InputTokens: out.Usage.InputTokens, OutputTokens: out.Usage.OutputTokens},
		Model:        model,
	}, nil
}

func (a *adapter) Transcribe(context.Context, ai.Part, string) (string, ai.Usage, error) {
	return "", ai.Usage{}, ai.NewProviderError(ai.ErrUnsupported, 0, "anthropic nao transcreve audio")
}

func (a *adapter) Embed(context.Context, []string) ([][]float32, ai.Usage, error) {
	return nil, ai.Usage{}, ai.NewProviderError(ai.ErrUnsupported, 0, "anthropic nao gera embeddings")
}
