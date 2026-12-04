// Package openaicompat implementa o adaptador compativel com a API da OpenAI
// (OpenAI, Azure OpenAI, Groq, OpenRouter, DeepSeek, Ollama, vLLM, LM Studio
// e outros) por HTTP direto: /chat/completions, /audio/transcriptions e
// /embeddings. A base_url ja inclui o prefixo da versao (ex.: .../v1).
//
// Opcoes reconhecidas (ai_providers.opcoes):
//   - "azure_api_version": usa o header api-key e ?api-version= (Azure OpenAI)
//   - "transcricao_modelo": modelo de transcricao (padrao: o modelo do cadastro)
//   - "embeddings_modelo": modelo de embeddings (padrao: o modelo do cadastro)
package openaicompat

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"mime/multipart"
	"net/http"
	"net/url"
	"strings"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
)

// Kind e o identificador do adaptador.
const Kind = "openai_compat"

// Spec descreve o adaptador para o registro.
func Spec() ai.AdapterSpec {
	return ai.AdapterSpec{
		Info: ai.AdapterInfo{
			Kind:         Kind,
			Nome:         "Compativel com OpenAI",
			Capacidades:  []ai.Capability{ai.CapText, ai.CapVision, ai.CapAudio, ai.CapEmbeddings},
			ExigeBaseURL: true,
			Presets: []ai.Preset{
				{Nome: "OpenAI", BaseURL: "https://api.openai.com/v1", Externo: true},
				{Nome: "Azure OpenAI", BaseURL: "https://<recurso>.openai.azure.com/openai/deployments/<deployment>", Externo: true,
					Opcoes: map[string]interface{}{"azure_api_version": "2024-10-21"}},
				{Nome: "Groq", BaseURL: "https://api.groq.com/openai/v1", Externo: true},
				{Nome: "OpenRouter", BaseURL: "https://openrouter.ai/api/v1", Externo: true},
				{Nome: "DeepSeek", BaseURL: "https://api.deepseek.com/v1", Externo: true},
				{Nome: "Ollama (auto-hospedado)", BaseURL: "http://ollama:11434/v1", Externo: false},
				{Nome: "vLLM (auto-hospedado)", BaseURL: "http://vllm:8000/v1", Externo: false},
				{Nome: "LM Studio (local)", BaseURL: "http://host.docker.internal:1234/v1", Externo: false},
			},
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
		return nil, ai.NewProviderError(ai.ErrBadRequest, 0, "base_url obrigatoria")
	}
	return &adapter{cfg: cfg, key: apiKey, hc: hc}, nil
}

func (a *adapter) Kind() string { return Kind }

func (a *adapter) url(path string) string {
	u := ai.JoinURL(a.cfg.BaseURL, path)
	if v := a.cfg.Opcao("azure_api_version"); v != "" {
		u += "?api-version=" + url.QueryEscape(v)
	}
	return u
}

func (a *adapter) headers() map[string]string {
	h := map[string]string{}
	if a.key == "" {
		return h
	}
	if a.cfg.Opcao("azure_api_version") != "" {
		h["api-key"] = a.key
	} else {
		h["Authorization"] = "Bearer " + a.key
	}
	return h
}

type chatMessage struct {
	Role    string      `json:"role"`
	Content interface{} `json:"content"`
}

type contentPart struct {
	Type     string    `json:"type"`
	Text     string    `json:"text,omitempty"`
	ImageURL *imageURL `json:"image_url,omitempty"`
}

type imageURL struct {
	URL string `json:"url"`
}

type chatRequest struct {
	Model       string        `json:"model"`
	Messages    []chatMessage `json:"messages"`
	MaxTokens   int           `json:"max_tokens,omitempty"`
	Temperature *float64      `json:"temperature,omitempty"`
}

type chatResponse struct {
	Model   string `json:"model"`
	Choices []struct {
		Message struct {
			Content string `json:"content"`
		} `json:"message"`
		FinishReason string `json:"finish_reason"`
	} `json:"choices"`
	Usage struct {
		PromptTokens     int `json:"prompt_tokens"`
		CompletionTokens int `json:"completion_tokens"`
	} `json:"usage"`
}

func extractErr(raw []byte) (error, string) {
	var e struct {
		Error struct {
			Message string      `json:"message"`
			Type    string      `json:"type"`
			Code    interface{} `json:"code"`
		} `json:"error"`
	}
	if json.Unmarshal(raw, &e) != nil || e.Error.Message == "" {
		return nil, ""
	}
	var kind error
	code := strings.ToLower(e.Error.Type + " " + toString(e.Error.Code))
	switch {
	case strings.Contains(code, "insufficient_quota"):
		kind = ai.ErrQuota
	case strings.Contains(code, "content_filter"):
		kind = ai.ErrSafety
	case strings.Contains(code, "model_not_found"):
		kind = ai.ErrNotFound
	}
	return kind, e.Error.Message
}

func toString(v interface{}) string {
	if s, ok := v.(string); ok {
		return s
	}
	return ""
}

func (a *adapter) Chat(ctx context.Context, req ai.ChatRequest) (ai.ChatResponse, error) {
	msgs := make([]chatMessage, 0, len(req.Messages)+1)
	if req.System != "" {
		msgs = append(msgs, chatMessage{Role: "system", Content: req.System})
	}
	for _, m := range req.Messages {
		msgs = append(msgs, toChatMessage(m))
	}
	body := chatRequest{Model: a.cfg.Modelo, Messages: msgs, MaxTokens: req.MaxTokens, Temperature: req.Temperature}
	var out chatResponse
	if err := ai.DoJSON(ctx, a.hc, http.MethodPost, a.url("chat/completions"), a.headers(), body, &out, extractErr); err != nil {
		return ai.ChatResponse{}, err
	}
	if len(out.Choices) == 0 {
		return ai.ChatResponse{}, ai.NewProviderError(ai.ErrUnavailable, 200, "resposta sem choices")
	}
	ch := out.Choices[0]
	if ch.FinishReason == "content_filter" && ch.Message.Content == "" {
		return ai.ChatResponse{}, ai.NewProviderError(ai.ErrSafety, 200, "content_filter")
	}
	model := out.Model
	if model == "" {
		model = a.cfg.Modelo
	}
	return ai.ChatResponse{
		Text:         ch.Message.Content,
		FinishReason: ch.FinishReason,
		Usage:        ai.Usage{InputTokens: out.Usage.PromptTokens, OutputTokens: out.Usage.CompletionTokens},
		Model:        model,
	}, nil
}

func toChatMessage(m ai.Message) chatMessage {
	role := string(m.Role)
	hasMedia := false
	for _, p := range m.Parts {
		if len(p.Data) > 0 {
			hasMedia = true
		}
	}
	if !hasMedia {
		var sb strings.Builder
		for i, p := range m.Parts {
			if i > 0 {
				sb.WriteString("\n")
			}
			sb.WriteString(p.Text)
		}
		return chatMessage{Role: role, Content: sb.String()}
	}
	parts := make([]contentPart, 0, len(m.Parts))
	for _, p := range m.Parts {
		if len(p.Data) > 0 {
			uri := "data:" + p.MIMEType + ";base64," + base64.StdEncoding.EncodeToString(p.Data)
			parts = append(parts, contentPart{Type: "image_url", ImageURL: &imageURL{URL: uri}})
		} else if p.Text != "" {
			parts = append(parts, contentPart{Type: "text", Text: p.Text})
		}
	}
	return chatMessage{Role: role, Content: parts}
}

func (a *adapter) Transcribe(ctx context.Context, audio ai.Part, lang string) (string, ai.Usage, error) {
	model := a.cfg.Opcao("transcricao_modelo")
	if model == "" {
		model = a.cfg.Modelo
	}
	var buf bytes.Buffer
	w := multipart.NewWriter(&buf)
	_ = w.WriteField("model", model)
	if lang != "" {
		_ = w.WriteField("language", lang)
	}
	fw, err := w.CreateFormFile("file", "audio"+extFor(audio.MIMEType))
	if err != nil {
		return "", ai.Usage{}, ai.NewProviderError(ai.ErrBadRequest, 0, err.Error())
	}
	_, _ = fw.Write(audio.Data)
	_ = w.Close()

	req, err := http.NewRequestWithContext(ctx, http.MethodPost, a.url("audio/transcriptions"), &buf)
	if err != nil {
		return "", ai.Usage{}, ai.NewProviderError(ai.ErrBadRequest, 0, err.Error())
	}
	req.Header.Set("Content-Type", w.FormDataContentType())
	for k, v := range a.headers() {
		req.Header.Set(k, v)
	}
	var out struct {
		Text string `json:"text"`
	}
	if err := ai.Do(a.hc, req, &out, extractErr); err != nil {
		return "", ai.Usage{}, err
	}
	return out.Text, ai.Usage{}, nil
}

func extFor(mime string) string {
	switch mime {
	case "audio/ogg":
		return ".ogg"
	case "audio/mpeg":
		return ".mp3"
	case "audio/wav", "audio/x-wav":
		return ".wav"
	case "audio/webm":
		return ".webm"
	case "audio/mp4", "audio/m4a":
		return ".m4a"
	}
	return ".bin"
}

func (a *adapter) Embed(ctx context.Context, texts []string) ([][]float32, ai.Usage, error) {
	model := a.cfg.Opcao("embeddings_modelo")
	if model == "" {
		model = a.cfg.Modelo
	}
	var out struct {
		Data []struct {
			Embedding []float32 `json:"embedding"`
			Index     int       `json:"index"`
		} `json:"data"`
		Usage struct {
			PromptTokens int `json:"prompt_tokens"`
		} `json:"usage"`
	}
	body := map[string]interface{}{"model": model, "input": texts}
	if err := ai.DoJSON(ctx, a.hc, http.MethodPost, a.url("embeddings"), a.headers(), body, &out, extractErr); err != nil {
		return nil, ai.Usage{}, err
	}
	vecs := make([][]float32, len(texts))
	for _, d := range out.Data {
		if d.Index >= 0 && d.Index < len(vecs) {
			vecs[d.Index] = d.Embedding
		}
	}
	return vecs, ai.Usage{InputTokens: out.Usage.PromptTokens}, nil
}
