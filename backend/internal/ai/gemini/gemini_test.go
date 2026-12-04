package gemini_test

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
	"github.com/FBSNSOUSA/egranja/backend/internal/ai/gemini"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func novo(t *testing.T, url string) ai.Adapter {
	t.Helper()
	a, err := gemini.New(ai.ProviderConfig{BaseURL: url, Modelo: "gemini-teste"}, "AIzaChaveDeTeste123456", ai.NewHTTPClient(2*time.Second, nil))
	require.NoError(t, err)
	return a
}

func TestChat_GenerateContent(t *testing.T) {
	var got map[string]interface{}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		assert.Equal(t, "/models/gemini-teste:generateContent", r.URL.Path)
		assert.Equal(t, "AIzaChaveDeTeste123456", r.Header.Get("x-goog-api-key"))
		assert.Empty(t, r.URL.Query().Get("key"), "chave nunca na URL")
		require.NoError(t, json.NewDecoder(r.Body).Decode(&got))
		_, _ = io.WriteString(w, `{"candidates":[{"content":{"parts":[{"text":"A "},{"text":"B"}]},"finishReason":"STOP"}],"usageMetadata":{"promptTokenCount":30,"candidatesTokenCount":4},"modelVersion":"gemini-teste-001"}`)
	}))
	defer srv.Close()

	out, err := novo(t, srv.URL).Chat(context.Background(), ai.ChatRequest{
		System:    "sys",
		Messages:  []ai.Message{ai.TextMessage(ai.RoleUser, "oi"), ai.TextMessage(ai.RoleAssistant, "ola"), ai.TextMessage(ai.RoleUser, "e ai")},
		MaxTokens: 100,
	})
	require.NoError(t, err)
	assert.Equal(t, "A B", out.Text, "concatena todas as partes (INT-010)")
	assert.Equal(t, ai.Usage{InputTokens: 30, OutputTokens: 4}, out.Usage)
	assert.Equal(t, "gemini-teste-001", out.Model)

	assert.Equal(t, "sys", got["systemInstruction"].(map[string]interface{})["parts"].([]interface{})[0].(map[string]interface{})["text"])
	contents := got["contents"].([]interface{})
	assert.Equal(t, "model", contents[1].(map[string]interface{})["role"])
	assert.EqualValues(t, 100, got["generationConfig"].(map[string]interface{})["maxOutputTokens"])
}

func TestChat_BloqueioEErros(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = io.WriteString(w, `{"promptFeedback":{"blockReason":"SAFETY"}}`)
	}))
	_, err := novo(t, srv.URL).Chat(context.Background(), ai.ChatRequest{Messages: []ai.Message{ai.TextMessage(ai.RoleUser, "x")}})
	srv.Close()
	assert.True(t, errors.Is(err, ai.ErrSafety))

	casos := []struct {
		status int
		body   string
		want   error
	}{
		{429, `{"error":{"code":429,"message":"quota","status":"RESOURCE_EXHAUSTED"}}`, ai.ErrRateLimited},
		{400, `{"error":{"code":400,"message":"API key not valid","status":"INVALID_ARGUMENT"}}`, ai.ErrAuth},
		{400, `{"error":{"code":400,"message":"bad field","status":"INVALID_ARGUMENT"}}`, ai.ErrBadRequest},
		{503, `{"error":{"code":503,"message":"down","status":"UNAVAILABLE"}}`, ai.ErrUnavailable},
		{403, `{"error":{"code":403,"message":"no","status":"PERMISSION_DENIED"}}`, ai.ErrAuth},
	}
	for _, c := range casos {
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.WriteHeader(c.status)
			_, _ = io.WriteString(w, c.body)
		}))
		_, err := novo(t, srv.URL).Chat(context.Background(), ai.ChatRequest{Messages: []ai.Message{ai.TextMessage(ai.RoleUser, "x")}})
		srv.Close()
		assert.True(t, errors.Is(err, c.want), "%d %s: %v", c.status, c.body, err)
	}
}

func TestTranscribeEEmbed(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/models/gemini-teste:generateContent":
			var body map[string]interface{}
			require.NoError(t, json.NewDecoder(r.Body).Decode(&body))
			parts := body["contents"].([]interface{})[0].(map[string]interface{})["parts"].([]interface{})
			assert.Equal(t, "audio/ogg", parts[1].(map[string]interface{})["inlineData"].(map[string]interface{})["mimeType"])
			_, _ = io.WriteString(w, `{"candidates":[{"content":{"parts":[{"text":" texto falado \n"}]}}]}`)
		case "/models/gemini-teste:batchEmbedContents":
			_, _ = io.WriteString(w, `{"embeddings":[{"values":[0.1,0.2]}]}`)
		default:
			t.Errorf("rota inesperada %s", r.URL.Path)
		}
	}))
	defer srv.Close()
	a := novo(t, srv.URL)
	txt, _, err := a.Transcribe(context.Background(), ai.Part{MIMEType: "audio/ogg", Data: []byte("x")}, "")
	require.NoError(t, err)
	assert.Equal(t, "texto falado", txt)
	v, _, err := a.Embed(context.Background(), []string{"x"})
	require.NoError(t, err)
	assert.Equal(t, [][]float32{{0.1, 0.2}}, v)
}
