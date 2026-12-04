package iacampo

import (
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestNewHTTPClient_SemURLDesligado(t *testing.T) {
	assert.Nil(t, NewHTTPClient(Config{}))
}

func TestLoadConfig(t *testing.T) {
	t.Setenv("INFERENCE_URL", " http://inference:8000/ ")
	t.Setenv("INFERENCE_TIMEOUT", "5s")
	t.Setenv("IA_CAMPO_MARCADOR_CM", "15")
	c := LoadConfig()
	assert.Equal(t, "http://inference:8000", c.InferenceURL)
	assert.Equal(t, 5*time.Second, c.Timeout)
	assert.Equal(t, 15.0, c.LadoMarcadorCM)
	t.Setenv("IA_CAMPO_MARCADOR_CM", "500")
	assert.Equal(t, 20.0, LoadConfig().LadoMarcadorCM, "fora da faixa usa o padrao")
}

func TestHTTPClient_EnviaMultipartComToken(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		assert.Equal(t, "/v1/peso", r.URL.Path)
		assert.Equal(t, "tok", r.Header.Get("X-Inference-Token"))
		require.NoError(t, r.ParseMultipartForm(1<<20))
		assert.Equal(t, "20", r.FormValue("lado_marcador_cm"))
		f, h, err := r.FormFile("arquivo")
		require.NoError(t, err)
		b, _ := io.ReadAll(f)
		assert.Equal(t, "foto", string(b))
		assert.Equal(t, "image/jpeg", h.Header.Get("Content-Type"))
		_, _ = w.Write([]byte(`{"modelo":"heuristica-peso-v1","peso_medio_g":1234.5,"contagem":7,"qualidade":{"ok":true,"motivos":[]},"extra":1}`))
	}))
	defer srv.Close()
	c := NewHTTPClient(Config{InferenceURL: srv.URL, InferenceToken: "tok", Timeout: time.Second})
	r, err := c.Analisar(context.Background(), TipoPeso, []byte("foto"), "f.jpg", "image/jpeg", map[string]string{"lado_marcador_cm": "20"})
	require.NoError(t, err)
	assert.Equal(t, 1234.5, *r.PesoMedioG)
	assert.Equal(t, 7, r.Contagem)
	assert.True(t, r.Qualidade.OK)
	assert.Equal(t, float64(1), r.Bruto["extra"], "campos extras vao para os detalhes")
}

func TestHTTPClient_ErrosClassificados(t *testing.T) {
	status := http.StatusUnprocessableEntity
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(status)
		_, _ = w.Write([]byte(`{"detail":"x"}`))
	}))
	c := NewHTTPClient(Config{InferenceURL: srv.URL, Timeout: time.Second})
	_, err := c.Analisar(context.Background(), TipoCama, []byte("x"), "f", "image/png", nil)
	assert.ErrorIs(t, err, ErrEntradaInvalida)

	status = http.StatusServiceUnavailable
	_, err = c.Analisar(context.Background(), TipoCama, []byte("x"), "f", "image/png", nil)
	assert.ErrorIs(t, err, ErrIndisponivel)
	assert.ErrorIs(t, c.Saude(context.Background()), ErrIndisponivel)

	srv.Close()
	_, err = c.Analisar(context.Background(), TipoCama, []byte("x"), "f", "image/png", nil)
	assert.ErrorIs(t, err, ErrIndisponivel, "servico desligado")
}
