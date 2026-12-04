package notificacao

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"
)

// PushMsg e o conteudo de um push.
type PushMsg struct {
	Titulo     string
	Corpo      string
	Prioridade string
	Tags       []string
	Click      string // deep link aberto ao tocar
}

// Pusher publica push num topico. Implementado pelo NtfyClient.
type Pusher interface {
	Publicar(ctx context.Context, topico string, m PushMsg) error
}

// Assinante cria e revoga credenciais so-leitura de um topico.
type Assinante interface {
	// CriarLeitor (re)cria o usuario ntfy so-leitura do topico e devolve um token.
	// Recriar revoga os tokens anteriores.
	CriarLeitor(ctx context.Context, usuario, topico string, validade time.Duration) (token string, expira time.Time, err error)
	RemoverLeitor(ctx context.Context, usuario string) error
}

// NtfyClient fala com o ntfy auto-hospedado (Apache-2.0/GPL-2.0) com o
// usuario publicador (papel admin), unico que publica e administra
// usuarios num servidor em deny-all.
type NtfyClient struct {
	baseURL  string
	user     string
	password string
	http     *http.Client
}

// NewNtfyClient cria o cliente. baseURL e o endereco interno (NTFY_URL).
func NewNtfyClient(baseURL, user, password string) *NtfyClient {
	return &NtfyClient{
		baseURL:  strings.TrimRight(baseURL, "/"),
		user:     user,
		password: password,
		http:     &http.Client{Timeout: 10 * time.Second},
	}
}

func ntfyPrioridade(p string) int {
	switch p {
	case PrioridadeCritica:
		return 5
	case PrioridadeAlta:
		return 4
	case PrioridadeBaixa:
		return 2
	}
	return 3
}

// Publicar envia a mensagem ao topico (POST JSON na raiz).
func (c *NtfyClient) Publicar(ctx context.Context, topico string, m PushMsg) error {
	body := map[string]interface{}{
		"topic":    topico,
		"title":    m.Titulo,
		"message":  m.Corpo,
		"priority": ntfyPrioridade(m.Prioridade),
	}
	if len(m.Tags) > 0 {
		body["tags"] = m.Tags
	}
	if m.Click != "" {
		body["click"] = m.Click
	}
	return c.do(ctx, http.MethodPost, "/", body, c.user, c.password, nil)
}

// CriarLeitor implementa Assinante usando a API de administracao do ntfy.
func (c *NtfyClient) CriarLeitor(ctx context.Context, usuario, topico string, validade time.Duration) (string, time.Time, error) {
	_ = c.RemoverLeitor(ctx, usuario) // rotacao: apaga o usuario e seus tokens
	senha, err := randomString(24)
	if err != nil {
		return "", time.Time{}, err
	}
	if err := c.do(ctx, http.MethodPost, "/v1/users",
		map[string]string{"username": usuario, "password": senha}, c.user, c.password, nil); err != nil {
		return "", time.Time{}, fmt.Errorf("ntfy: criar usuario: %w", err)
	}
	if err := c.do(ctx, http.MethodPut, "/v1/users/access",
		map[string]string{"username": usuario, "topic": topico, "permission": "read-only"}, c.user, c.password, nil); err != nil {
		return "", time.Time{}, fmt.Errorf("ntfy: conceder leitura: %w", err)
	}
	expira := time.Now().Add(validade).Truncate(time.Second)
	var out struct {
		Token string `json:"token"`
	}
	if err := c.do(ctx, http.MethodPost, "/v1/account/token",
		map[string]interface{}{"label": "egranja-app", "expires": expira.Unix()}, usuario, senha, &out); err != nil {
		return "", time.Time{}, fmt.Errorf("ntfy: emitir token: %w", err)
	}
	if out.Token == "" {
		return "", time.Time{}, errors.New("ntfy: token vazio")
	}
	return out.Token, expira, nil
}

// RemoverLeitor apaga o usuario ntfy (e com ele os tokens).
func (c *NtfyClient) RemoverLeitor(ctx context.Context, usuario string) error {
	return c.do(ctx, http.MethodDelete, "/v1/users", map[string]string{"username": usuario}, c.user, c.password, nil)
}

func (c *NtfyClient) do(ctx context.Context, method, path string, body interface{}, user, pass string, out interface{}) error {
	raw, err := json.Marshal(body)
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, method, c.baseURL+path, bytes.NewReader(raw))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	if user != "" {
		req.SetBasicAuth(user, pass)
	}
	resp, err := c.http.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode/100 != 2 {
		msg, _ := io.ReadAll(io.LimitReader(resp.Body, 512))
		return fmt.Errorf("ntfy %s %s: status %d: %s", method, path, resp.StatusCode, strings.TrimSpace(string(msg)))
	}
	if out != nil {
		return json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(out)
	}
	return nil
}

func randomString(n int) (string, error) {
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return strings.ToLower(base64.RawURLEncoding.EncodeToString(b))[:n], nil
}
