package mapa

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"

	"golang.org/x/sync/singleflight"
)

// MaxTileBytes limita o tamanho de um tile aceito do upstream.
const MaxTileBytes = 4 << 20

// ErrUpstream indica que o upstream falhou e nao ha copia em cache.
var ErrUpstream = errors.New("mapa: upstream indisponivel")

// ErrTileAusente indica que o upstream respondeu 404: o tile (ou o quadro) nao existe, o que
// nao e queda do provedor.
var ErrTileAusente = errors.New("mapa: tile inexistente no upstream")

// Origem diz de onde veio o tile servido.
type Origem string

// Origens possiveis (vao no header X-Cache).
const (
	OrigemHit   Origem = "HIT"
	OrigemMiss  Origem = "MISS"
	OrigemStale Origem = "STALE"
)

// Proxy busca tiles nos upstreams com cache e single-flight: N clientes
// pedindo o mesmo tile geram uma unica busca externa.
type Proxy struct {
	Client    *http.Client
	UserAgent string
	Cache     *Cache
	Now       func() time.Time
	sf        singleflight.Group
}

// NovoProxy cria o proxy.
func NovoProxy(cache *Cache, userAgent string, timeout time.Duration) *Proxy {
	if timeout <= 0 {
		timeout = 8 * time.Second
	}
	return &Proxy{Client: &http.Client{Timeout: timeout}, UserAgent: userAgent, Cache: cache, Now: time.Now}
}

// Buscar devolve o tile da chave, buscando url no upstream se o cache nao
// tiver copia fresca. Em falha do upstream, serve a copia vencida (STALE).
func (p *Proxy) Buscar(ctx context.Context, chave, url string, ttl time.Duration) (Entrada, Origem, error) {
	now := p.Now()
	antigo, temAntigo := p.Cache.Get(chave)
	if temAntigo && antigo.Fresca(now) {
		return antigo, OrigemHit, nil
	}
	v, err, _ := p.sf.Do(chave, func() (interface{}, error) {
		// Contexto proprio: o cancelamento de um cliente nao derruba a busca dos outros.
		c, cancel := context.WithTimeout(context.WithoutCancel(ctx), p.Client.Timeout)
		defer cancel()
		e, err := p.baixar(c, url)
		if err != nil {
			return nil, err
		}
		e.Expira = p.Now().Add(ttl)
		p.Cache.Put(chave, e)
		return e, nil
	})
	if err != nil {
		if temAntigo {
			return antigo, OrigemStale, nil
		}
		if errors.Is(err, ErrTileAusente) {
			return Entrada{}, "", err
		}
		return Entrada{}, "", fmt.Errorf("%w: %v", ErrUpstream, err)
	}
	return v.(Entrada), OrigemMiss, nil
}

func (p *Proxy) baixar(ctx context.Context, url string) (Entrada, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return Entrada{}, err
	}
	if p.UserAgent != "" {
		req.Header.Set("User-Agent", p.UserAgent)
	}
	req.Header.Set("Accept", "image/png,image/jpeg,image/*")
	resp, err := p.Client.Do(req)
	if err != nil {
		return Entrada{}, err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return Entrada{}, ErrTileAusente
	}
	if resp.StatusCode != http.StatusOK {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return Entrada{}, fmt.Errorf("status %d", resp.StatusCode)
	}
	ct := resp.Header.Get("Content-Type")
	if !strings.HasPrefix(ct, "image/") {
		return Entrada{}, fmt.Errorf("content-type inesperado %q", ct)
	}
	corpo, err := io.ReadAll(io.LimitReader(resp.Body, MaxTileBytes+1))
	if err != nil {
		return Entrada{}, err
	}
	if len(corpo) > MaxTileBytes {
		return Entrada{}, errors.New("tile acima do limite")
	}
	return Entrada{Corpo: corpo, ContentType: ct}, nil
}

// URLBase monta a URL do tile base a partir do template {z}/{x}/{y}.
func URLBase(template string, z, x, y int) string {
	r := strings.NewReplacer("{z}", fmt.Sprint(z), "{x}", fmt.Sprint(x), "{y}", fmt.Sprint(y))
	return r.Replace(template)
}

// URLGIBS monta a URL WMTS REST da GIBS (linha = y, coluna = x).
func URLGIBS(base, camada, matrixSet string, t time.Time, z, x, y int) string {
	return fmt.Sprintf("%s/%s/default/%s/%s/%d/%d/%d.png",
		strings.TrimRight(base, "/"), camada, t.UTC().Format(time.RFC3339), matrixSet, z, y, x)
}

// TileValido verifica z/x/y dentro da piramide Web Mercator ate maxZoom.
func TileValido(z, x, y, maxZoom int) bool {
	if z < 0 || z > maxZoom || z > 22 {
		return false
	}
	n := 1 << uint(z)
	return x >= 0 && y >= 0 && x < n && y < n
}
