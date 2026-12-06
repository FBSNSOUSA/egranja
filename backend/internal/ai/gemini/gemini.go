// Package gemini implementa o adaptador do Google Gemini (Generative
// Language API v1beta) por HTTP direto, sem o SDK genai:
// models/{modelo}:generateContent e models/{modelo}:batchEmbedContents, com
// a chave no header x-goog-api-key. Capacidades: texto, visao, audio (o
// audio vai como inlineData com um pedido de transcricao) e embeddings.
//
// Opcoes reconhecidas: "embeddings_modelo" (padrao: o modelo do cadastro).
package gemini

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"strings"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
)

// Kind e o identificador do adaptador.
const Kind = "gemini"

// DefaultBaseURL e a URL publica da API.
const DefaultBaseURL = "https://generativelanguage.googleapis.com/v1beta"

// Spec descreve o adaptador para o registro.
func Spec() ai.AdapterSpec {
	return ai.AdapterSpec{
		Info: ai.AdapterInfo{
			Kind:          Kind,
			Nome:          "Google Gemini",
			Capacidades:   []ai.Capability{ai.CapText, ai.CapVision, ai.CapAudio, ai.CapEmbeddings},
			BaseURLPadrao: DefaultBaseURL,
			ExigeChave:    true,
			Presets: []ai.Preset{{
				Nome: "Google Gemini", BaseURL: DefaultBaseURL, Externo: true,
				ModelosSugeridos: []string{"gemini-3-flash-preview", "gemini-3.5-flash-lite", "gemini-3.1-flash-lite", "gemini-3.1-pro-preview"},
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

type inlineData struct {
	MimeType string `json:"mimeType"`
	Data     string `json:"data"`
}

type part struct {
	Text       string      `json:"text,omitempty"`
	InlineData *inlineData `json:"inlineData,omitempty"`
}

type content struct {
	Role  string `json:"role,omitempty"`
	Parts []part `json:"parts"`
}

type genConfig struct {
	MaxOutputTokens int      `json:"maxOutputTokens,omitempty"`
	Temperature     *float64 `json:"temperature,omitempty"`
}

type genRequest struct {
	SystemInstruction *content  `json:"systemInstruction,omitempty"`
	Contents          []content `json:"contents"`
	GenerationConfig  genConfig `json:"generationConfig"`
}

type genResponse struct {
	Candidates []struct {
		Content struct {
			Parts []struct {
				Text string `json:"text"`
			} `json:"parts"`
		} `json:"content"`
		FinishReason string `json:"finishReason"`
	} `json:"candidates"`
	PromptFeedback struct {
		BlockReason string `json:"blockReason"`
	} `json:"promptFeedback"`
	UsageMetadata struct {
		PromptTokenCount     int `json:"promptTokenCount"`
		CandidatesTokenCount int `json:"candidatesTokenCount"`
	} `json:"usageMetadata"`
	ModelVersion string `json:"modelVersion"`
}

func extractErr(raw []byte) (error, string) {
	var e struct {
		Error struct {
			Code    int    `json:"code"`
			Message string `json:"message"`
			Status  string `json:"status"`
		} `json:"error"`
	}
	if json.Unmarshal(raw, &e) != nil || e.Error.Status == "" {
		return nil, ""
	}
	var kind error
	switch e.Error.Status {
	case "RESOURCE_EXHAUSTED":
		kind = ai.ErrRateLimited
	case "UNAVAILABLE", "INTERNAL":
		kind = ai.ErrUnavailable
	case "DEADLINE_EXCEEDED":
		kind = ai.ErrTimeout
	case "PERMISSION_DENIED", "UNAUTHENTICATED":
		kind = ai.ErrAuth
	case "NOT_FOUND":
		kind = ai.ErrNotFound
	case "INVALID_ARGUMENT", "FAILED_PRECONDITION":
		kind = ai.ErrBadRequest
		if strings.Contains(strings.ToLower(e.Error.Message), "api key") {
			kind = ai.ErrAuth
		}
	}
	return kind, e.Error.Status + ": " + e.Error.Message
}

func (a *adapter) headers() map[string]string {
	return map[string]string{"x-goog-api-key": a.key}
}

func (a *adapter) generate(ctx context.Context, body genRequest) (ai.ChatResponse, error) {
	u := ai.JoinURL(a.cfg.BaseURL, "models/"+a.cfg.Modelo+":generateContent")
	var out genResponse
	if err := ai.DoJSON(ctx, a.hc, http.MethodPost, u, a.headers(), body, &out, extractErr); err != nil {
		return ai.ChatResponse{}, err
	}
	if out.PromptFeedback.BlockReason != "" {
		return ai.ChatResponse{}, ai.NewProviderError(ai.ErrSafety, 200, "blockReason="+out.PromptFeedback.BlockReason)
	}
	if len(out.Candidates) == 0 {
		return ai.ChatResponse{}, ai.NewProviderError(ai.ErrUnavailable, 200, "resposta sem candidates")
	}
	c := out.Candidates[0]
	var sb strings.Builder
	for _, p := range c.Content.Parts {
		sb.WriteString(p.Text) // concatena todas as partes (INT-010)
	}
	if sb.Len() == 0 && (c.FinishReason == "SAFETY" || c.FinishReason == "PROHIBITED_CONTENT") {
		return ai.ChatResponse{}, ai.NewProviderError(ai.ErrSafety, 200, "finishReason="+c.FinishReason)
	}
	model := out.ModelVersion
	if model == "" {
		model = a.cfg.Modelo
	}
	return ai.ChatResponse{
		Text:         sb.String(),
		FinishReason: strings.ToLower(c.FinishReason),
		Usage:        ai.Usage{InputTokens: out.UsageMetadata.PromptTokenCount, OutputTokens: out.UsageMetadata.CandidatesTokenCount},
		Model:        model,
	}, nil
}

func toParts(ps []ai.Part) []part {
	out := make([]part, 0, len(ps))
	for _, p := range ps {
		if len(p.Data) > 0 {
			out = append(out, part{InlineData: &inlineData{MimeType: p.MIMEType, Data: base64.StdEncoding.EncodeToString(p.Data)}})
		} else if p.Text != "" {
			out = append(out, part{Text: p.Text})
		}
	}
	return out
}

func (a *adapter) Chat(ctx context.Context, req ai.ChatRequest) (ai.ChatResponse, error) {
	body := genRequest{GenerationConfig: genConfig{MaxOutputTokens: req.MaxTokens, Temperature: req.Temperature}}
	if req.System != "" {
		body.SystemInstruction = &content{Parts: []part{{Text: req.System}}}
	}
	for _, m := range req.Messages {
		role := "user"
		if m.Role == ai.RoleAssistant {
			role = "model"
		}
		body.Contents = append(body.Contents, content{Role: role, Parts: toParts(m.Parts)})
	}
	return a.generate(ctx, body)
}

func (a *adapter) Transcribe(ctx context.Context, audio ai.Part, lang string) (string, ai.Usage, error) {
	if lang == "" {
		lang = "pt-BR"
	}
	body := genRequest{Contents: []content{{Role: "user", Parts: []part{
		{Text: "Transcreva o audio a seguir no idioma " + lang + ". Responda apenas com a transcricao."},
		{InlineData: &inlineData{MimeType: audio.MIMEType, Data: base64.StdEncoding.EncodeToString(audio.Data)}},
	}}}}
	resp, err := a.generate(ctx, body)
	if err != nil {
		return "", ai.Usage{}, err
	}
	return strings.TrimSpace(resp.Text), resp.Usage, nil
}

func (a *adapter) Embed(ctx context.Context, texts []string) ([][]float32, ai.Usage, error) {
	model := a.cfg.Opcao("embeddings_modelo")
	if model == "" {
		model = a.cfg.Modelo
	}
	type embReq struct {
		Model   string  `json:"model"`
		Content content `json:"content"`
	}
	reqs := make([]embReq, 0, len(texts))
	for _, t := range texts {
		reqs = append(reqs, embReq{Model: "models/" + model, Content: content{Parts: []part{{Text: t}}}})
	}
	var out struct {
		Embeddings []struct {
			Values []float32 `json:"values"`
		} `json:"embeddings"`
	}
	u := ai.JoinURL(a.cfg.BaseURL, "models/"+model+":batchEmbedContents")
	if err := ai.DoJSON(ctx, a.hc, http.MethodPost, u, a.headers(), map[string]interface{}{"requests": reqs}, &out, extractErr); err != nil {
		return nil, ai.Usage{}, err
	}
	vecs := make([][]float32, 0, len(out.Embeddings))
	for _, e := range out.Embeddings {
		vecs = append(vecs, e.Values)
	}
	return vecs, ai.Usage{}, nil
}
