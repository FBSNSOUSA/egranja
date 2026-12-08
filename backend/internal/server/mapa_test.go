package server

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/mapa"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// upstreamsMapa sobe tiles base, GIBS e Open-Meteo falsos.
func upstreamsMapa(t *testing.T) (tiles *httptest.Server, gibsHits *atomic.Int32, om *httptest.Server) {
	gibsHits = &atomic.Int32{}
	tiles = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasPrefix(r.URL.Path, "/gibs/") {
			gibsHits.Add(1)
		}
		w.Header().Set("Content-Type", "image/png")
		_, _ = w.Write([]byte("\x89PNG" + r.URL.Path))
	}))
	om = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		n := len(strings.Split(r.URL.Query().Get("latitude"), ","))
		ponto := `{"hourly":{"time":[1764763200,1764766800],"temperature_2m":[25,26],"relative_humidity_2m":[70,72],` +
			`"precipitation":[0,2],"wind_speed_10m":[4,5],"wind_direction_10m":[180,190]}}`
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte("[" + strings.TrimSuffix(strings.Repeat(ponto+",", n), ",") + "]"))
	}))
	t.Cleanup(tiles.Close)
	t.Cleanup(om.Close)
	return tiles, gibsHits, om
}

func newMapaEnv(t *testing.T) (*env, *atomic.Int32) {
	tiles, gibsHits, om := upstreamsMapa(t)
	e := newEnv(t, func(c *config.Config) {
		c.ClimaProvedor = "openmeteo" // upstream falso do teste
		c.OpenMeteoBaseURL = om.URL
		c.Mapa = config.MapaConfig{
			BaseTileURL: tiles.URL + "/osm/{z}/{x}/{y}.png", BaseMaxZoom: 19,
			GIBSURL: tiles.URL + "/gibs", GIBSCamadaGeo: "GEO", GIBSCamadaIR: "IR", GIBSMatrixSet: "L7",
			GIBSLatencia: time.Hour, GIBSIntervalo: 10 * time.Minute, UserAgent: "teste",
			UpstreamTimeout: 2 * time.Second, CacheMemMB: 8, RateLimitPerMin: 100000,
			AlertaRaioKm: 50, AlertaChuvaJanela: 90 * time.Minute, AlertaCalorJanela: 24 * time.Hour,
		}
	})
	return e, gibsHits
}

func TestMapa_ManifestGradeEAuthz(t *testing.T) {
	e, _ := newMapaEnv(t)
	gA := s(e.seed.GranjaA)

	r := e.do("GET", "/api/v1/granjas/"+gA+"/clima/mapa/manifest?qualidade=baixa", atorA, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	d := r.data(t)
	assert.Equal(t, "baixa", d["qualidade"])
	assert.Equal(t, false, d["animar"])
	assert.InDelta(t, -27.0412, d["granja"].(map[string]interface{})["lat"], 1e-6)
	assert.NotEmpty(t, d["galpoes"], "galpoes da granja viram marcadores")
	assert.Equal(t, mapa.RotaTileBase, d["base"].(map[string]interface{})["frames"].([]interface{})[0].(map[string]interface{})["url"])

	// Colaboradora visualizadora le; outro produtor nao ve a granja; sem token, 401.
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/granjas/"+gA+"/clima/mapa/manifest", atorVis, nil).Code)
	rb := e.do("GET", "/api/v1/granjas/"+gA+"/clima/mapa/manifest", atorB, nil)
	assert.Contains(t, []int{http.StatusForbidden, http.StatusNotFound}, rb.Code)
	assert.Equal(t, http.StatusUnauthorized, e.do("GET", "/api/v1/granjas/"+gA+"/clima/mapa/grade", "", nil).Code)

	g := e.do("GET", "/api/v1/granjas/"+gA+"/clima/mapa/grade", atorA, nil)
	require.Equal(t, http.StatusOK, g.Code, string(g.Body))
	gd := g.data(t)
	assert.EqualValues(t, 7, gd["nx"])
	vars := gd["variaveis"].(map[string]interface{})
	for _, v := range []string{"u", "v", "chuva", "temperatura", "umidade", "vento"} {
		assert.Contains(t, vars, v)
	}
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/granjas/"+gA+"/clima/mapa/aproximacao", atorA, nil).Code)
	rb = e.do("GET", "/api/v1/granjas/"+gA+"/clima/mapa/aproximacao", atorB, nil)
	assert.Contains(t, []int{http.StatusForbidden, http.StatusNotFound}, rb.Code)
}

func TestMapa_ProxyDeTilesAutenticadoComCache(t *testing.T) {
	e, gibsHits := newMapaEnv(t)

	assert.Equal(t, http.StatusUnauthorized, e.do("GET", "/api/v1/clima/mapa/tiles/base/3/2/1", "", nil).Code)

	r1 := e.doRaw("/api/v1/clima/mapa/tiles/base/3/2/1", atorA)
	require.Equal(t, http.StatusOK, r1.Code, r1.Body.String())
	assert.Equal(t, "image/png", r1.Header().Get("Content-Type"))
	assert.Equal(t, "MISS", r1.Header().Get("X-Cache"))
	assert.Contains(t, r1.Body.String(), "/osm/3/2/1.png")
	r2 := e.doRaw("/api/v1/clima/mapa/tiles/base/3/2/1", atorB)
	assert.Equal(t, "HIT", r2.Header().Get("X-Cache"))
	assert.Contains(t, r2.Header().Get("Cache-Control"), "private")

	assert.Equal(t, http.StatusBadRequest, e.doRaw("/api/v1/clima/mapa/tiles/base/3/9/1", atorA).Code)
	assert.Equal(t, http.StatusBadRequest, e.doRaw("/api/v1/clima/mapa/tiles/base/25/0/0", atorA).Code)

	tm := time.Now().UTC().Add(-2 * time.Hour).Truncate(10 * time.Minute).Format(time.RFC3339)
	n := e.doRaw("/api/v1/clima/mapa/nuvens/geocolor/"+tm+"/4/5/9", atorA)
	require.Equal(t, http.StatusOK, n.Code, n.Body.String())
	assert.Contains(t, n.Body.String(), "/gibs/GEO/default/"+tm+"/L7/4/9/5.png")
	assert.Contains(t, n.Header().Get("Cache-Control"), "immutable")
	e.doRaw("/api/v1/clima/mapa/nuvens/geocolor/"+tm+"/4/5/9", atorA)
	assert.EqualValues(t, 1, gibsHits.Load(), "frame passado vem do cache")

	futuro := time.Now().UTC().Add(time.Hour).Truncate(10 * time.Minute).Format(time.RFC3339)
	assert.Equal(t, http.StatusBadRequest, e.doRaw("/api/v1/clima/mapa/nuvens/geocolor/"+futuro+"/4/5/9", atorA).Code)
	assert.Equal(t, http.StatusNotFound, e.doRaw("/api/v1/clima/mapa/nuvens/radar/"+tm+"/4/5/9", atorA).Code)
	assert.Equal(t, http.StatusBadRequest, e.doRaw("/api/v1/clima/mapa/nuvens/ir/"+tm+"/8/0/0", atorA).Code)
}

// fonteChuva simula uma celula forte vindo de sudoeste para todas as granjas.
type fonteChuva struct{ now time.Time }

func (f fonteChuva) DadosAproximacao(_ context.Context, _, _, _ float64) (*mapa.DadosAproximacao, error) {
	v := func(x float64) *float64 { return &x }
	var ts []time.Time
	for i := 0; i < 8; i++ {
		ts = append(ts, f.now.Add(time.Duration(i)*15*time.Minute))
	}
	return &mapa.DadosAproximacao{
		Tempos: ts,
		Amostras: []mapa.AmostraChuva{
			{DistKm: 0, MMh: []*float64{v(0), v(0), v(0), v(0), v(0), v(0), v(0), v(0)}},
			{DistKm: 50, Azimute: 225, MMh: []*float64{v(30), v(30), v(0), v(0), v(0), v(0), v(0), v(0)}},
			{DistKm: 25, Azimute: 225, MMh: []*float64{v(0), v(0), v(25), v(0), v(0), v(0), v(0), v(0)}},
		},
		Horas: []mapa.HoraCalor{{T: f.now.Add(3 * time.Hour).Truncate(time.Hour), Temp: v(33), UR: v(65)}},
	}, nil
}

func TestMapa_JobAproximacaoDedupENotifica(t *testing.T) {
	e, _ := newMapaEnv(t)
	now := time.Now().UTC()
	job := &mapa.AlertaJob{DB: e.db, Fonte: fonteChuva{now: now}, Notif: e.srv.Notificacoes,
		Cfg: e.srv.mapa.ConfigAlerta(), Now: func() time.Time { return now }}

	require.NoError(t, job.Run(context.Background()))
	require.NoError(t, job.Run(context.Background())) // mesma janela: atualiza, nao duplica

	var linhas int64
	require.NoError(t, e.db.Raw(`SELECT count(*) FROM clima_alertas_aproximacao WHERE granja_id = ?`, e.seed.GranjaA).Scan(&linhas).Error)
	assert.EqualValues(t, 2, linhas, "um alerta de chuva e um de calor")
	var naoNotificados int64
	require.NoError(t, e.db.Raw(`SELECT count(*) FROM clima_alertas_aproximacao WHERE notificado_em IS NULL`).Scan(&naoNotificados).Error)
	assert.Zero(t, naoNotificados)

	r := e.do("GET", "/api/v1/granjas/"+s(e.seed.GranjaA)+"/clima/mapa/aproximacao", atorA, nil)
	require.Equal(t, http.StatusOK, r.Code)
	alertas := r.data(t)["alertas"].([]interface{})
	require.Len(t, alertas, 2)
	primeiro := alertas[0].(map[string]interface{})
	assert.Equal(t, "alta", primeiro["severidade"])
	tipos := map[string]bool{}
	for _, a := range alertas {
		tipos[a.(map[string]interface{})["tipo"].(string)] = true
	}
	assert.True(t, tipos["chuva"] && tipos["calor"])

	// A notificacao chegou uma unica vez por alerta ao dono da granja.
	n := e.do("GET", "/api/v1/notificacoes", atorA, nil)
	require.Equal(t, http.StatusOK, n.Code)
	var aprox int
	for _, it := range n.json(t)["data"].([]interface{}) {
		m := it.(map[string]interface{})
		if m["tipo"] == "alerta_clima" && strings.Contains(m["titulo"].(string), "Granja Boa Vista") {
			aprox++
		}
	}
	assert.Equal(t, 2, aprox)
}

// doRaw devolve o recorder (headers e corpo binario).
func (e *env) doRaw(path, ator string) *httptest.ResponseRecorder {
	e.t.Helper()
	req := httptest.NewRequest("GET", path, nil)
	req.RemoteAddr = "192.0.2.10:4000"
	if ator != "" {
		req.Header.Set("Authorization", "Bearer "+e.tokens[ator])
	}
	w := httptest.NewRecorder()
	e.srv.Router.ServeHTTP(w, req)
	return w
}
