package anthropic_test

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
	"github.com/FBSNSOUSA/egranja/backend/internal/ai/anthropic"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func novo(t *testing.T, url string) ai.Adapter {
	t.Helper()
	a, err := anthropic.New(ai.ProviderConfig{BaseURL: url, Modelo: "claude-haiku-5-5", MaxTokens: 700}, "chave-anthropic-xyz", ai.NewHTTPClient(2*time.Second, nil))
	require.NoError(t, err)
	return a
}

func TestChat_FormatoMessagesAPI(t *testing.T) {
	var got map[string]interface{}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		assert.Equal(t, "/v1/messages", r.URL.Path)
		assert.Equal(t, "chave-anthropic-xyz", r.Header.Get("x-api-key"))
		assert.Equal(t, anthropic.DefaultVersion, r.Header.Get("anthropic-version"))
		require.NoError(t, json.NewDecoder(r.Body).Decode(&got))
		_, _ = io.WriteString(w, `{"model":"claude-haiku-5-5","stop_reason":"end_turn","content":[{"type":"text","text":"Parte 1. "},{"type":"text","text":"Parte 2."}],"usage":{"input_tokens":20,"output_tokens":7}}`)
	}))
	defer srv.Close()

	temp := 0.3
	out, err := novo(t, srv.URL).Chat(context.Background(), ai.ChatRequest{
		System:      "regras",
		Messages:    []ai.Message{{Role: ai.RoleUser, Parts: []ai.Part{{Text: "foto"}, {MIMEType: "image/jpeg", Data: []byte{9}}}}},
		Temperature: &temp,
	})
	require.NoError(t, err)
	assert.Equal(t, "Parte 1. Parte 2.", out.Text)
	assert.Equal(t, ai.Usage{InputTokens: 20, OutputTokens: 7}, out.Usage)

	assert.Equal(t, "claude-haiku-5-5", got["model"])
	assert.Equal(t, "regras", got["system"])
	assert.EqualValues(t, 700, got["max_tokens"], "usa max_tokens do cadastro quando o pedido nao define")
	_, temOk := got["temperature"]
	assert.False(t, temOk, "nao envia temperature (rejeitado na versao atual da API)")
	content := got["messages"].([]interface{})[0].(map[string]interface{})["content"].([]interface{})
	img := content[1].(map[string]interface{})
	assert.Equal(t, "image", img["type"])
	assert.Equal(t, "base64", img["source"].(map[string]interface{})["type"])
}

func TestChat_Erros(t *testing.T) {
	casos := []struct {
		status int
		body   string
		want   error
	}{
		{529, `{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}`, ai.ErrUnavailable},
		{429, `{"type":"error","error":{"type":"rate_limit_error","message":"slow"}}`, ai.ErrRateLimited},
		{401, `{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}`, ai.ErrAuth},
		{400, `{"type":"error","error":{"type":"invalid_request_error","message":"bad"}}`, ai.ErrBadRequest},
		{404, `{"type":"error","error":{"type":"not_found_error","message":"model"}}`, ai.ErrNotFound},
	}
	for _, c := range casos {
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.WriteHeader(c.status)
			_, _ = io.WriteString(w, c.body)
		}))
		_, err := novo(t, srv.URL).Chat(context.Background(), ai.ChatRequest{Messages: []ai.Message{ai.TextMessage(ai.RoleUser, "x")}})
		srv.Close()
		assert.True(t, errors.Is(err, c.want), "status %d: %v", c.status, err)
	}
}

func TestChat_RecusaViraErrSafety(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = io.WriteString(w, `{"stop_reason":"refusal","content":[],"usage":{"input_tokens":5,"output_tokens":0}}`)
	}))
	defer srv.Close()
	_, err := novo(t, srv.URL).Chat(context.Background(), ai.ChatRequest{Messages: []ai.Message{ai.TextMessage(ai.RoleUser, "x")}})
	assert.True(t, errors.Is(err, ai.ErrSafety))
}

func TestSemAudioNemEmbeddings(t *testing.T) {
	a := novo(t, "http://nao-usado")
	_, _, err := a.Transcribe(context.Background(), ai.Part{}, "pt")
	assert.True(t, errors.Is(err, ai.ErrUnsupported))
	_, _, err = a.Embed(context.Background(), []string{"x"})
	assert.True(t, errors.Is(err, ai.ErrUnsupported))
	assert.False(t, anthropic.Spec().Info.Supports(ai.CapAudio))
	assert.Contains(t, anthropic.Spec().Info.Presets[0].ModelosSugeridos, "claude-sonnet-5-5")
}
