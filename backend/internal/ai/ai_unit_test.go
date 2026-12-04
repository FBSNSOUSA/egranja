package ai

import (
	"encoding/base64"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestSecretBox_CifraComAADDoProvedor(t *testing.T) {
	key := base64.StdEncoding.EncodeToString([]byte("0123456789abcdef0123456789abcdef"))
	box, err := NewSecretBox(key)
	require.NoError(t, err)
	id1, id2 := uuid.New(), uuid.New()

	ct, err := box.Seal([]byte("sk-minha-chave"), id1[:])
	require.NoError(t, err)
	assert.NotContains(t, string(ct), "sk-minha-chave")

	pt, err := box.Open(ct, id1[:])
	require.NoError(t, err)
	assert.Equal(t, "sk-minha-chave", string(pt))

	_, err = box.Open(ct, id2[:])
	assert.Error(t, err, "ciphertext de outra linha nao abre (AAD)")

	ct2, _ := box.Seal([]byte("sk-minha-chave"), id1[:])
	assert.NotEqual(t, ct, ct2, "nonce aleatorio")

	_, err = NewSecretBox("curta")
	assert.Error(t, err)
	assert.Equal(t, "1234", Last4("abc1234"))
}

func TestBreaker_AbreMeioAbreFecha(t *testing.T) {
	agora := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	abriu := 0
	b := NewBreakerSet(BreakerConfig{Falhas: 3, Aberto: 30 * time.Second}, func(uuid.UUID) { abriu++ })
	b.now = func() time.Time { return agora }
	id := uuid.New()

	for i := 0; i < 2; i++ {
		assert.True(t, b.Allow(id))
		b.Failure(id)
	}
	assert.Equal(t, BreakerFechado, b.State(id))
	b.Failure(id)
	assert.Equal(t, BreakerAberto, b.State(id))
	assert.Equal(t, 1, abriu)
	assert.False(t, b.Allow(id))

	agora = agora.Add(31 * time.Second)
	assert.True(t, b.Allow(id), "meia-abertura libera 1 prova")
	assert.False(t, b.Allow(id), "so uma prova por vez")
	b.Failure(id)
	assert.Equal(t, BreakerAberto, b.State(id), "prova falhou: reabre")
	assert.Equal(t, 2, abriu)

	agora = agora.Add(31 * time.Second)
	assert.True(t, b.Allow(id))
	b.Success(id)
	assert.Equal(t, BreakerFechado, b.State(id))
	assert.True(t, b.Allow(id))

	b.Failure(id)
	b.Reset(id)
	assert.Equal(t, BreakerFechado, b.State(id))
}

func TestNetGuard_ValidaBaseURL(t *testing.T) {
	g := NewNetGuard([]string{"ollama:11434", "vllm"})
	ok := []string{"https://api.openai.com/v1", "http://ollama:11434/v1", "http://vllm:8000/v1", "https://8.8.8.8/v1"}
	for _, u := range ok {
		assert.NoError(t, g.ValidateBaseURL(u), u)
	}
	ruins := []string{
		"http://api.openai.com/v1", "ftp://x", "https://localhost/v1", "https://127.0.0.1/v1",
		"https://169.254.169.254/latest", "https://10.0.0.5/v1", "https://user:pw@api.x.com", "nao-e-url",
		"http://ollama:9999/v1", "https://[::1]/v1",
	}
	for _, u := range ruins {
		assert.Error(t, g.ValidateBaseURL(u), u)
	}
}

func TestClassificacaoDeErros(t *testing.T) {
	assert.ErrorIs(t, ClassifyStatus(401), ErrAuth)
	assert.ErrorIs(t, ClassifyStatus(429), ErrRateLimited)
	assert.ErrorIs(t, ClassifyStatus(502), ErrUnavailable)
	assert.ErrorIs(t, ClassifyStatus(422), ErrBadRequest)
	assert.True(t, Retryable(NewProviderError(ErrRateLimited, 429, "")))
	assert.True(t, Retryable(NewProviderError(ErrAuth, 401, "")), "auth passa ao proximo provedor")
	assert.False(t, Retryable(NewProviderError(ErrBadRequest, 400, "")))
	assert.False(t, Retryable(NewProviderError(ErrSafety, 200, "")))
	assert.Equal(t, "timeout", ErrorType(NewProviderError(ErrTimeout, 0, "")))
	err := NewProviderError(ErrAuth, 401, "Incorrect API key provided: sk-abcdef1234567890 and AIzaSyD-chave-gemini-0000")
	assert.True(t, errors.Is(err, ErrAuth))
	assert.NotContains(t, err.Error(), "sk-abcdef1234567890")
	assert.NotContains(t, err.Error(), "AIzaSyD-chave-gemini-0000")
	assert.True(t, strings.Contains(Sanitize("Authorization: Bearer abcdefghijkl"), "[redacted]"))
}

func TestProviderCusto(t *testing.T) {
	in, out := 3.0, 15.0
	p := Provider{PrecoEntradaPorMTok: &in, PrecoSaidaPorMTok: &out}
	assert.InDelta(t, 0.003+0.0075, p.Custo(Usage{InputTokens: 1000, OutputTokens: 500}), 1e-12)
	assert.Zero(t, Provider{}.Custo(Usage{InputTokens: 1000}))
}

func TestSilentWAV(t *testing.T) {
	w := silentWAV()
	assert.Equal(t, "RIFF", string(w[:4]))
	assert.Equal(t, "WAVE", string(w[8:12]))
	assert.Len(t, w, 44+8000)
}
