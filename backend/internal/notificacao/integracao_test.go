package notificacao_test

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"os"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Integracao com o ntfy real em deny-all. Variaveis: NTFY_TEST_URL,
// NTFY_TEST_USER e NTFY_TEST_PASSWORD (usuario publicador, papel admin).
func TestNtfy_LeitorPorUsuarioEmDenyAll(t *testing.T) {
	base := os.Getenv("NTFY_TEST_URL")
	if base == "" {
		t.Skip("NTFY_TEST_URL nao definido: integracao com o ntfy pulada")
	}
	c := notificacao.NewNtfyClient(base, os.Getenv("NTFY_TEST_USER"), os.Getenv("NTFY_TEST_PASSWORD"))
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	user := "egr-u-test" + uuid.NewString()[:8]
	topico := "egr-test-" + uuid.NewString()[:12]
	token, expira, err := c.CriarLeitor(ctx, user, topico, time.Hour)
	require.NoError(t, err)
	require.True(t, strings.HasPrefix(token, "tk_"))
	require.WithinDuration(t, time.Now().Add(time.Hour), expira, time.Minute)
	t.Cleanup(func() { _ = c.RemoverLeitor(context.Background(), user) })

	require.NoError(t, c.Publicar(ctx, topico, notificacao.PushMsg{Titulo: "Alerta de sensor", Corpo: "Temperatura 35 C", Prioridade: "critica"}))

	get := func(path, tok string) (int, string) {
		req, _ := http.NewRequest(http.MethodGet, base+path, nil)
		if tok != "" {
			req.Header.Set("Authorization", "Bearer "+tok)
		}
		resp, err := http.DefaultClient.Do(req)
		require.NoError(t, err)
		defer resp.Body.Close()
		b, _ := io.ReadAll(resp.Body)
		return resp.StatusCode, string(b)
	}
	// O token le o proprio topico...
	code, body := get("/"+topico+"/json?poll=1", token)
	require.Equal(t, http.StatusOK, code, body)
	var ev struct {
		Title    string `json:"title"`
		Message  string `json:"message"`
		Priority int    `json:"priority"`
	}
	require.NoError(t, json.Unmarshal([]byte(strings.SplitN(strings.TrimSpace(body), "\n", 2)[0]), &ev))
	assert.Equal(t, "Alerta de sensor", ev.Title)
	assert.Equal(t, 5, ev.Priority)

	// ...nao le topico alheio, sem token nao le nada (deny-all) e nao publica.
	code, _ = get("/egr-outro-"+uuid.NewString()[:8]+"/json?poll=1", token)
	assert.Equal(t, http.StatusForbidden, code)
	code, _ = get("/"+topico+"/json?poll=1", "")
	assert.Equal(t, http.StatusForbidden, code)
	req, _ := http.NewRequest(http.MethodPost, base+"/"+topico, strings.NewReader("falso"))
	req.Header.Set("Authorization", "Bearer "+token)
	resp, err := http.DefaultClient.Do(req)
	require.NoError(t, err)
	resp.Body.Close()
	assert.Equal(t, http.StatusForbidden, resp.StatusCode)

	// Rotacao: o token antigo deixa de valer.
	novo, _, err := c.CriarLeitor(ctx, user, topico, time.Hour)
	require.NoError(t, err)
	code, _ = get("/"+topico+"/json?poll=1", token)
	assert.Equal(t, http.StatusUnauthorized, code)
	code, _ = get("/"+topico+"/json?poll=1", novo)
	assert.Equal(t, http.StatusOK, code)
}

// Integracao com SMTP real (Mailpit). Variaveis: SMTP_TEST_HOST, SMTP_TEST_PORT
// e MAILPIT_TEST_API (ex.: http://mailpit:8025).
func TestSMTP_EnviaParaMailpit(t *testing.T) {
	host := os.Getenv("SMTP_TEST_HOST")
	if host == "" {
		t.Skip("SMTP_TEST_HOST nao definido: integracao com SMTP pulada")
	}
	port, _ := strconv.Atoi(os.Getenv("SMTP_TEST_PORT"))
	m := notificacao.NewSMTPMailer(notificacao.SMTPConfig{Host: host, Port: port, From: "noreply@egranja.local"})
	para := "teste+" + uuid.NewString()[:8] + "@egranja.dev"
	assunto, corpo := notificacao.TextoRedefinicaoSenha("http://localhost:18000", "codigo-123")
	require.NoError(t, m.EnviarEmail(context.Background(), para, assunto, corpo))

	api := os.Getenv("MAILPIT_TEST_API")
	resp, err := http.Get(api + "/api/v1/search?query=to:" + para)
	require.NoError(t, err)
	defer resp.Body.Close()
	var r struct {
		Total    int `json:"messages_count"`
		Messages []struct {
			Subject string `json:"Subject"`
		} `json:"messages"`
	}
	require.NoError(t, json.NewDecoder(resp.Body).Decode(&r))
	require.Len(t, r.Messages, 1)
	assert.Equal(t, "[eGranja] Redefinicao de senha", r.Messages[0].Subject)
}
