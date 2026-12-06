package mapa

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

func novoCacheT(t *testing.T, max int64, dir string) *Cache {
	t.Helper()
	c, err := NovoCache(max, dir)
	require.NoError(t, err)
	return c
}

func TestCache_LRUDescartaMaisAntigoPorBytes(t *testing.T) {
	c := novoCacheT(t, 10, "")
	exp := time.Now().Add(time.Hour)
	c.Put("a", Entrada{Corpo: []byte("aaaa"), Expira: exp})
	c.Put("b", Entrada{Corpo: []byte("bbbb"), Expira: exp})
	_, _ = c.Get("a") // a fica mais recente que b
	c.Put("c", Entrada{Corpo: []byte("cccc"), Expira: exp})
	_, okA := c.Get("a")
	_, okB := c.Get("b")
	_, okC := c.Get("c")
	require.True(t, okA)
	require.False(t, okB, "b era o menos usado e deveria sair")
	require.True(t, okC)
	require.LessOrEqual(t, c.Bytes(), int64(10))
}

func TestCache_DiscoSobreviveAoProcesso(t *testing.T) {
	dir := t.TempDir()
	exp := time.Now().Add(time.Hour).Truncate(time.Second)
	c1 := novoCacheT(t, 1<<20, dir)
	c1.Put("base/1/0/0", Entrada{Corpo: []byte{1, 2, 3}, ContentType: "image/png", Expira: exp})

	c2 := novoCacheT(t, 1<<20, dir) // novo processo, memoria vazia
	e, ok := c2.Get("base/1/0/0")
	require.True(t, ok)
	require.Equal(t, []byte{1, 2, 3}, e.Corpo)
	require.Equal(t, "image/png", e.ContentType)
	require.True(t, e.Expira.Equal(exp))
}

type upstream struct {
	srv    *httptest.Server
	hits   atomic.Int32
	falhar atomic.Bool
	ua     atomic.Value
	ct     string
	atraso time.Duration
}

func novoUpstream(t *testing.T, ct string) *upstream {
	u := &upstream{ct: ct}
	u.srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		u.hits.Add(1)
		u.ua.Store(r.Header.Get("User-Agent"))
		if u.atraso > 0 {
			time.Sleep(u.atraso)
		}
		if u.falhar.Load() {
			http.Error(w, "fora", http.StatusServiceUnavailable)
			return
		}
		w.Header().Set("Content-Type", u.ct)
		_, _ = w.Write([]byte("PNG:" + r.URL.Path))
	}))
	t.Cleanup(u.srv.Close)
	return u
}

func TestProxy_MissDepoisHitComUserAgent(t *testing.T) {
	up := novoUpstream(t, "image/png")
	p := NovoProxy(novoCacheT(t, 1<<20, ""), "eGranja-teste/1", time.Second)
	url := URLBase(up.srv.URL+"/{z}/{x}/{y}.png", 3, 2, 1)

	e, o, err := p.Buscar(context.Background(), "base/3/2/1", url, time.Hour)
	require.NoError(t, err)
	require.Equal(t, OrigemMiss, o)
	require.Equal(t, "PNG:/3/2/1.png", string(e.Corpo))
	require.Equal(t, "eGranja-teste/1", up.ua.Load())

	_, o, err = p.Buscar(context.Background(), "base/3/2/1", url, time.Hour)
	require.NoError(t, err)
	require.Equal(t, OrigemHit, o)
	require.EqualValues(t, 1, up.hits.Load(), "o segundo pedido vem do cache")
}

func TestProxy_SingleFlightUmaBuscaParaNClientes(t *testing.T) {
	up := novoUpstream(t, "image/png")
	up.atraso = 100 * time.Millisecond
	p := NovoProxy(novoCacheT(t, 1<<20, ""), "ua", time.Second)
	var wg sync.WaitGroup
	for i := 0; i < 20; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, _, err := p.Buscar(context.Background(), "k", up.srv.URL+"/t.png", time.Hour)
			require.NoError(t, err)
		}()
	}
	wg.Wait()
	require.EqualValues(t, 1, up.hits.Load())
}

func TestProxy_UpstreamForaServeStaleOuErro(t *testing.T) {
	up := novoUpstream(t, "image/png")
	agora := time.Now()
	p := NovoProxy(novoCacheT(t, 1<<20, ""), "ua", time.Second)
	p.Now = func() time.Time { return agora }

	// Sem copia: erro honesto.
	up.falhar.Store(true)
	_, _, err := p.Buscar(context.Background(), "k", up.srv.URL+"/t.png", time.Minute)
	require.True(t, errors.Is(err, ErrUpstream))

	// Com copia vencida: STALE.
	up.falhar.Store(false)
	_, o, err := p.Buscar(context.Background(), "k", up.srv.URL+"/t.png", time.Minute)
	require.NoError(t, err)
	require.Equal(t, OrigemMiss, o)
	agora = agora.Add(2 * time.Minute)
	up.falhar.Store(true)
	e, o, err := p.Buscar(context.Background(), "k", up.srv.URL+"/t.png", time.Minute)
	require.NoError(t, err)
	require.Equal(t, OrigemStale, o)
	require.Equal(t, "PNG:/t.png", string(e.Corpo))
}

func TestProxy_RejeitaRespostaQueNaoEImagem(t *testing.T) {
	up := novoUpstream(t, "text/html")
	p := NovoProxy(novoCacheT(t, 1<<20, ""), "ua", time.Second)
	_, _, err := p.Buscar(context.Background(), "k", up.srv.URL+"/t.png", time.Minute)
	require.ErrorIs(t, err, ErrUpstream)
	_, ok := p.Cache.Get("k")
	require.False(t, ok, "resposta invalida nao entra no cache")
}

func TestURLGIBSeTileValido(t *testing.T) {
	tm := time.Date(2026, 12, 4, 1, 40, 0, 0, time.UTC)
	require.Equal(t,
		"https://gibs.example/wmts/GOES-East_ABI_GeoColor/default/2026-12-04T01:40:00Z/GoogleMapsCompatible_Level7/4/9/5.png",
		URLGIBS("https://gibs.example/wmts/", "GOES-East_ABI_GeoColor", "GoogleMapsCompatible_Level7", tm, 4, 5, 9))
	require.True(t, TileValido(0, 0, 0, 7))
	require.True(t, TileValido(7, 127, 127, 7))
	require.False(t, TileValido(8, 0, 0, 7))
	require.False(t, TileValido(2, 4, 0, 7))
	require.False(t, TileValido(-1, 0, 0, 7))
}

func TestFramesGIBSeValidacaoDoInstante(t *testing.T) {
	now := time.Date(2026, 12, 4, 2, 37, 12, 0, time.UTC)
	fs := FramesGIBS(now, time.Hour, 10*time.Minute, 10*time.Minute, 3)
	require.Equal(t, []time.Time{
		time.Date(2026, 12, 4, 1, 10, 0, 0, time.UTC),
		time.Date(2026, 12, 4, 1, 20, 0, 0, time.UTC),
		time.Date(2026, 12, 4, 1, 30, 0, 0, time.UTC),
	}, fs)
	baixa := FramesGIBS(now, time.Hour, 10*time.Minute, 30*time.Minute, 2)
	require.Equal(t, 30*time.Minute, baixa[1].Sub(baixa[0]))

	_, err := ValidarTempoGIBS("2026-12-04T01:30:00Z", now, 10*time.Minute)
	require.NoError(t, err)
	for _, s := range []string{"2026-12-04T01:35:00Z", "2026-12-04T03:00:00Z", "2026-12-02T01:30:00Z", "ontem"} {
		_, err := ValidarTempoGIBS(s, now, 10*time.Minute)
		require.ErrorIs(t, err, ErrTempoInvalido, s)
	}
}

func TestManifest_QualidadeBaixaReduzFramesEDesligaAnimacao(t *testing.T) {
	now := time.Date(2026, 12, 4, 2, 37, 0, 0, time.UTC)
	g := Local{ID: "g1", Nome: "Granja", Tipo: "granja", Lat: -27, Lon: -52}
	n := MontarManifest(now, QualidadeNormal, g, nil, 10*time.Minute, time.Hour, 19, 50)
	b := MontarManifest(now, QualidadeBaixa, g, nil, 10*time.Minute, time.Hour, 19, 50)

	require.True(t, n.Animar)
	require.True(t, n.Particulas)
	require.Len(t, n.Camadas[0].Frames, 12)
	require.Equal(t, "/clima/mapa/nuvens/geocolor/2026-12-04T01:30:00Z/{z}/{x}/{y}", n.Camadas[0].Frames[11].URL)
	require.False(t, b.Animar)
	require.False(t, b.Particulas)
	require.Len(t, b.Camadas[0].Frames, 4)
	require.Less(t, b.Camadas[0].MaxZoom, n.Camadas[0].MaxZoom)
	require.Less(t, b.Base.MaxZoom, n.Base.MaxZoom)
	require.Equal(t, "/granjas/g1/clima/mapa/grade?qualidade=baixa", b.GradeURL)
	require.NotNil(t, b.Galpoes)
	ids := map[string]bool{}
	for _, c := range n.Camadas {
		ids[c.ID] = true
	}
	for _, id := range []string{"nuvens_geocolor", "nuvens_ir", "chuva", "temperatura", "umidade", "vento"} {
		require.True(t, ids[id], id)
	}
}

func TestProxy_Upstream404ViraTileAusente(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		http.NotFound(w, nil)
	}))
	t.Cleanup(srv.Close)
	p := NovoProxy(novoCacheT(t, 1<<20, ""), "ua", time.Second)
	_, _, err := p.Buscar(context.Background(), "k404", srv.URL+"/t.png", time.Minute)
	require.True(t, errors.Is(err, ErrTileAusente))
	require.False(t, errors.Is(err, ErrUpstream), "404 nao e queda do provedor")
}
