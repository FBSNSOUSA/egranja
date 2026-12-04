package ai

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"strings"
	"time"
)

// Limites de leitura das respostas dos provedores.
const (
	maxRespBytes  = 8 << 20
	maxErrorBytes = 4 << 10
)

// DoJSON envia body (JSON) e decodifica a resposta em out. Erros HTTP e de
// rede viram erros normalizados; extractErr pode extrair a mensagem do corpo
// de erro do provedor (opcional).
func DoJSON(ctx context.Context, hc *http.Client, method, rawURL string, headers map[string]string, body, out interface{}, extractErr func([]byte) (error, string)) error {
	var rdr io.Reader
	if body != nil {
		raw, err := json.Marshal(body)
		if err != nil {
			return NewProviderError(ErrBadRequest, 0, err.Error())
		}
		rdr = bytes.NewReader(raw)
	}
	req, err := http.NewRequestWithContext(ctx, method, rawURL, rdr)
	if err != nil {
		return NewProviderError(ErrBadRequest, 0, err.Error())
	}
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	req.Header.Set("Accept", "application/json")
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	return Do(hc, req, out, extractErr)
}

// Do executa a requisicao ja montada (ex.: multipart).
func Do(hc *http.Client, req *http.Request, out interface{}, extractErr func([]byte) (error, string)) error {
	resp, err := hc.Do(req)
	if err != nil {
		return ClassifyTransport(err)
	}
	defer resp.Body.Close()

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		raw, _ := io.ReadAll(io.LimitReader(resp.Body, maxErrorBytes))
		kind := ClassifyStatus(resp.StatusCode)
		if kind == nil { // 3xx: redirects nao sao seguidos
			kind = ErrUnavailable
		}
		detail := strings.TrimSpace(string(raw))
		if extractErr != nil {
			if k, msg := extractErr(raw); k != nil || msg != "" {
				if k != nil {
					kind = k
				}
				if msg != "" {
					detail = msg
				}
			}
		}
		return NewProviderError(kind, resp.StatusCode, detail)
	}
	if out == nil {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, maxRespBytes))
		return nil
	}
	dec := json.NewDecoder(io.LimitReader(resp.Body, maxRespBytes))
	if err := dec.Decode(out); err != nil {
		if errors.Is(err, context.DeadlineExceeded) {
			return ClassifyTransport(err)
		}
		return NewProviderError(ErrUnavailable, resp.StatusCode, "resposta invalida do provedor: "+err.Error())
	}
	return nil
}

// JoinURL junta a URL base e o caminho sem barras duplicadas.
func JoinURL(base, path string) string {
	return strings.TrimRight(base, "/") + "/" + strings.TrimLeft(path, "/")
}

// NetGuard protege a base_url contra SSRF: so https, salvo hosts da
// allowlist (servicos internos como ollama:11434); IPs privados, loopback,
// link-local e metadados de nuvem sao bloqueados fora da allowlist, tanto
// na validacao do cadastro quanto na hora de discar (anti DNS rebinding).
type NetGuard struct {
	allow map[string]bool // host ou host:porta, minusculo
}

// NewNetGuard cria o guarda com a allowlist (host ou host:porta).
func NewNetGuard(allowHosts []string) *NetGuard {
	g := &NetGuard{allow: map[string]bool{}}
	for _, h := range allowHosts {
		if h = strings.ToLower(strings.TrimSpace(h)); h != "" {
			g.allow[h] = true
		}
	}
	return g
}

func (g *NetGuard) allowed(host, port string) bool {
	if g == nil {
		return false
	}
	host = strings.ToLower(strings.Trim(host, "[]"))
	return g.allow[host] || (port != "" && g.allow[host+":"+port])
}

// ValidateBaseURL valida a URL base informada pelo admin.
func (g *NetGuard) ValidateBaseURL(raw string) error {
	u, err := url.Parse(strings.TrimSpace(raw))
	if err != nil || u.Host == "" {
		return errors.New("URL invalida")
	}
	if u.User != nil {
		return errors.New("a URL nao pode conter usuario ou senha")
	}
	host, port := u.Hostname(), u.Port()
	allowed := g.allowed(host, port)
	switch u.Scheme {
	case "https":
	case "http":
		if !allowed {
			return errors.New("use https (http so para hosts internos da allowlist AI_ALLOWED_PRIVATE_HOSTS)")
		}
	default:
		return errors.New("esquema nao suportado (use https)")
	}
	if allowed {
		return nil
	}
	if strings.EqualFold(host, "localhost") {
		return errors.New("host local bloqueado (adicione a AI_ALLOWED_PRIVATE_HOSTS se for intencional)")
	}
	if ip := net.ParseIP(host); ip != nil && blockedIP(ip) {
		return errors.New("endereco privado ou reservado bloqueado (adicione a AI_ALLOWED_PRIVATE_HOSTS se for intencional)")
	}
	return nil
}

func blockedIP(ip net.IP) bool {
	return ip.IsLoopback() || ip.IsPrivate() || ip.IsLinkLocalUnicast() || ip.IsLinkLocalMulticast() ||
		ip.IsUnspecified() || ip.IsMulticast() || ip.Equal(net.ParseIP("169.254.169.254"))
}

// DialContext disca so para IPs publicos, salvo host da allowlist.
func (g *NetGuard) DialContext(ctx context.Context, network, addr string) (net.Conn, error) {
	d := &net.Dialer{Timeout: 10 * time.Second}
	host, port, err := net.SplitHostPort(addr)
	if err != nil {
		return nil, err
	}
	if g.allowed(host, port) {
		return d.DialContext(ctx, network, addr)
	}
	ips, err := net.DefaultResolver.LookupIPAddr(ctx, host)
	if err != nil {
		return nil, err
	}
	for _, ip := range ips {
		if blockedIP(ip.IP) {
			return nil, fmt.Errorf("destino %s bloqueado (endereco privado)", host)
		}
	}
	if len(ips) == 0 {
		return nil, fmt.Errorf("host %s sem endereco", host)
	}
	return d.DialContext(ctx, network, net.JoinHostPort(ips[0].IP.String(), port))
}

// NewHTTPClient cria o cliente dos adaptadores: sem redirects e com o
// guarda de rede (guard nil = discagem padrao, usado nos testes).
func NewHTTPClient(timeout time.Duration, guard *NetGuard) *http.Client {
	tr := http.DefaultTransport.(*http.Transport).Clone()
	if guard != nil {
		tr.DialContext = guard.DialContext
	}
	tr.Proxy = nil
	return &http.Client{
		Timeout:   timeout,
		Transport: tr,
		CheckRedirect: func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
}
