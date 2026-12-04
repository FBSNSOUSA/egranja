package openaicompat_test

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
	"github.com/FBSNSOUSA/egranja/backend/internal/ai/openaicompat"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func novo(t *testing.T, srv *httptest.Server, opcoes map[string]interface{}) ai.Adapter {
	t.Helper()
	a, err := openaicompat.New(ai.ProviderConfig{BaseURL: srv.URL + "/v1", Modelo: "gpt-teste", Opcoes: opcoes}, "sk-segredo-123456", ai.NewHTTPClient(2*time.Second, nil))
	require.NoError(t, err)
	return a
}

func TestChat_FormatoEUso(t *testing.T) {
	var got map[string]interface{}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		assert.Equal(t, "/v1/chat/completions", r.URL.Path)
		assert.Equal(t, "Bearer sk-segredo-123456", r.Header.Get("Authorization"))
		require.NoError(t, json.NewDecoder(r.Body).Decode(&got))
		_, _ = io.WriteString(w, `{"model":"gpt-teste-0613","choices":[{"message":{"content":"Tudo certo."},"finish_reason":"stop"}],"usage":{"prompt_tokens":12,"completion_tokens":3}}`)
	}))
	defer srv.Close()

	out, err := novo(t, srv, nil).Chat(context.Background(), ai.ChatRequest{
		System:    "sistema",
		Messages:  []ai.Message{{Role: ai.RoleUser, Parts: []ai.Part{{Text: "veja"}, {MIMEType: "image/png", Data: []byte{1, 2}}}}},
		MaxTokens: 50,
	})
	require.NoError(t, err)
	assert.Equal(t, "Tudo certo.", out.Text)
	assert.Equal(t, ai.Usage{InputTokens: 12, OutputTokens: 3}, out.Usage)
	assert.Equal(t, "gpt-teste-0613", out.Model)

	assert.Equal(t, "gpt-teste", got["model"])
	assert.EqualValues(t, 50, got["max_tokens"])
	msgs := got["messages"].([]interface{})
	require.Len(t, msgs, 2)
	assert.Equal(t, "system", msgs[0].(map[string]interface{})["role"])
	parts := msgs[1].(map[string]interface{})["content"].([]interface{})
	assert.Equal(t, "text", parts[0].(map[string]interface{})["type"])
	img := parts[1].(map[string]interface{})["image_url"].(map[string]interface{})["url"].(string)
	assert.True(t, strings.HasPrefix(img, "data:image/png;base64,"))
}

func TestChat_Azure(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		assert.Equal(t, "2024-10-21", r.URL.Query().Get("api-version"))
		assert.Equal(t, "sk-segredo-123456", r.Header.Get("api-key"))
		assert.Empty(t, r.Header.Get("Authorization"))
		_, _ = io.WriteString(w, `{"choices":[{"message":{"content":"ok"},"finish_reason":"stop"}]}`)
	}))
	defer srv.Close()
	out, err := novo(t, srv, map[string]interface{}{"azure_api_version": "2024-10-21"}).Chat(context.Background(), ai.ChatRequest{Messages: []ai.Message{ai.TextMessage(ai.RoleUser, "oi")}})
	require.NoError(t, err)
	assert.Equal(t, "gpt-teste", out.Model, "sem model na resposta usa o do cadastro")
}

func TestChat_ErrosNormalizados(t *testing.T) {
	casos := []struct {
		status int
		body   string
		want   error
	}{
		{401, `{"error":{"message":"Incorrect API key sk-segredo-123456","type":"invalid_request_error"}}`, ai.ErrAuth},
		{429, `{"error":{"message":"slow down","type":"requests"}}`, ai.ErrRateLimited},
		{429, `{"error":{"message":"quota","type":"insufficient_quota"}}`, ai.ErrQuota},
		{500, `oops`, ai.ErrUnavailable},
		{503, ``, ai.ErrUnavailable},
		{400, `{"error":{"message":"bad","type":"invalid_request_error"}}`, ai.ErrBadRequest},
		{404, `{"error":{"message":"no model","code":"model_not_found"}}`, ai.ErrNotFound},
		{302, ``, ai.ErrUnavailable},
	}
	for _, c := range casos {
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if c.status == 302 {
				w.Header().Set("Location", "http://169.254.169.254/")
			}
			w.WriteHeader(c.status)
			_, _ = io.WriteString(w, c.body)
		}))
		_, err := novo(t, srv, nil).Chat(context.Background(), ai.ChatRequest{Messages: []ai.Message{ai.TextMessage(ai.RoleUser, "x")}})
		srv.Close()
		assert.True(t, errors.Is(err, c.want), "status %d: %v", c.status, err)
		if err != nil {
			assert.NotContains(t, err.Error(), "sk-segredo-123456", "chave nao vaza no erro")
		}
	}
}

func TestChat_Timeout(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		time.Sleep(300 * time.Millisecond)
	}))
	defer srv.Close()
	ctx, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
	defer cancel()
	_, err := novo(t, srv, nil).Chat(ctx, ai.ChatRequest{Messages: []ai.Message{ai.TextMessage(ai.RoleUser, "x")}})
	assert.True(t, errors.Is(err, ai.ErrTimeout), "%v", err)
}

func TestTranscribeEEmbed(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/v1/audio/transcriptions":
			require.NoError(t, r.ParseMultipartForm(1<<20))
			assert.Equal(t, "whisper-1", r.FormValue("model"))
			assert.Equal(t, "pt", r.FormValue("language"))
			_, _ = io.WriteString(w, `{"text":"mortalidade dez aves"}`)
		case "/v1/embeddings":
			_, _ = io.WriteString(w, `{"data":[{"index":1,"embedding":[0.5]},{"index":0,"embedding":[0.25]}],"usage":{"prompt_tokens":4}}`)
		default:
			t.Errorf("rota inesperada %s", r.URL.Path)
		}
	}))
	defer srv.Close()
	a := novo(t, srv, map[string]interface{}{"transcricao_modelo": "whisper-1"})
	txt, _, err := a.Transcribe(context.Background(), ai.Part{MIMEType: "audio/ogg", Data: []byte("ogg")}, "pt")
	require.NoError(t, err)
	assert.Equal(t, "mortalidade dez aves", txt)
	vecs, u, err := a.Embed(context.Background(), []string{"a", "b"})
	require.NoError(t, err)
	assert.Equal(t, [][]float32{{0.25}, {0.5}}, vecs, "ordena pelo index")
	assert.Equal(t, 4, u.InputTokens)
}

func TestNew_ExigeBaseURL(t *testing.T) {
	_, err := openaicompat.New(ai.ProviderConfig{Modelo: "x"}, "", http.DefaultClient)
	assert.Error(t, err)
}
