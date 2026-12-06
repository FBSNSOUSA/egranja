package clima

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func relogioFixo() time.Time { return time.Date(2026, 6, 1, 15, 30, 0, 0, time.UTC) }

func consultaPrevisao(lat, lon string) url.Values {
	q := url.Values{}
	q.Set("latitude", lat)
	q.Set("longitude", lon)
	q.Set("hourly", "temperature_2m,relative_humidity_2m,precipitation_probability,precipitation,wind_speed_10m,wind_direction_10m")
	q.Set("daily", "temperature_2m_max,temperature_2m_min,precipitation_sum,wind_speed_10m_max")
	q.Set("forecast_days", "7")
	return q
}

func TestFixture_PrevisaoDeterministicaEPlausivel(t *testing.T) {
	f := NovoFixture(relogioFixo)
	a, err := f.Consultar(context.Background(), consultaPrevisao("-23.5000", "-46.6000"))
	require.NoError(t, err)
	b, err := f.Consultar(context.Background(), consultaPrevisao("-23.5000", "-46.6000"))
	require.NoError(t, err)
	assert.Equal(t, string(a), string(b), "mesma entrada, mesma saida")

	var r struct {
		Hourly struct {
			Time []string  `json:"time"`
			T    []float64 `json:"temperature_2m"`
			RH   []float64 `json:"relative_humidity_2m"`
			PP   []float64 `json:"precipitation_probability"`
			P    []float64 `json:"precipitation"`
			WS   []float64 `json:"wind_speed_10m"`
			WD   []float64 `json:"wind_direction_10m"`
		} `json:"hourly"`
		Daily struct {
			Time []string  `json:"time"`
			Max  []float64 `json:"temperature_2m_max"`
			Min  []float64 `json:"temperature_2m_min"`
			P    []float64 `json:"precipitation_sum"`
			WS   []float64 `json:"wind_speed_10m_max"`
		} `json:"daily"`
	}
	require.NoError(t, json.Unmarshal(a, &r))
	assert.Len(t, r.Hourly.Time, 7*24)
	assert.Len(t, r.Hourly.T, 7*24)
	assert.Len(t, r.Hourly.WD, 7*24)
	assert.Equal(t, "2026-06-01T00:00", r.Hourly.Time[0])
	require.Len(t, r.Daily.Time, 7)
	assert.Equal(t, "2026-06-01", r.Daily.Time[0])
	for i := range r.Hourly.T {
		assert.InDelta(t, 25, r.Hourly.T[i], 10)
		assert.GreaterOrEqual(t, r.Hourly.RH[i], 30.0)
		assert.LessOrEqual(t, r.Hourly.RH[i], 100.0)
		assert.GreaterOrEqual(t, r.Hourly.P[i], 0.0)
	}
	for i := range r.Daily.Max {
		// nunca dispara alerta de calor/frio/vento/chuva (limiares do servico)
		assert.Less(t, r.Daily.Max[i], 35.0)
		assert.Greater(t, r.Daily.Min[i], 10.0)
		assert.Less(t, r.Daily.WS[i], 60.0)
		assert.Less(t, r.Daily.P[i], 50.0)
	}
}

func TestFixture_CoordenadasDiferemEGradeMultiponto(t *testing.T) {
	f := NovoFixture(relogioFixo)
	q := url.Values{}
	q.Set("latitude", "-27.1,-27.2,-27.3")
	q.Set("longitude", "-52.6,-52.7,-52.8")
	q.Set("hourly", "temperature_2m,wind_speed_10m,wind_direction_10m,precipitation,relative_humidity_2m")
	q.Set("wind_speed_unit", "ms")
	q.Set("timeformat", "unixtime")
	q.Set("timezone", "GMT")
	q.Set("past_hours", "6")
	q.Set("forecast_hours", "12")
	corpo, err := f.Consultar(context.Background(), q)
	require.NoError(t, err)
	var pts []struct {
		Hourly struct {
			Time []int64   `json:"time"`
			WS   []float64 `json:"wind_speed_10m"`
		} `json:"hourly"`
	}
	require.NoError(t, json.Unmarshal(corpo, &pts), "varios pontos viram array, como a Open-Meteo")
	require.Len(t, pts, 3)
	assert.Len(t, pts[0].Hourly.Time, 18)
	assert.Equal(t, relogioFixo().Truncate(time.Hour).Add(-6*time.Hour).Unix(), pts[0].Hourly.Time[0])
	assert.Less(t, pts[0].Hourly.WS[0], 10.0, "m/s: ~km/h dividido por 3,6")
}

func TestFixture_Minutely15SemChuvaProxima(t *testing.T) {
	f := NovoFixture(relogioFixo)
	q := url.Values{}
	q.Set("latitude", "-27.1")
	q.Set("longitude", "-52.6")
	q.Set("minutely_15", "precipitation")
	q.Set("past_minutely_15", "1")
	q.Set("forecast_minutely_15", "8")
	q.Set("timeformat", "unixtime")
	corpo, err := f.Consultar(context.Background(), q)
	require.NoError(t, err)
	var r struct {
		M struct {
			Time []int64   `json:"time"`
			P    []float64 `json:"precipitation"`
		} `json:"minutely_15"`
	}
	require.NoError(t, json.Unmarshal(corpo, &r))
	assert.Len(t, r.M.Time, 9)
	assert.Len(t, r.M.P, 9)
}

func TestFixture_CoordenadaInvalida(t *testing.T) {
	_, err := NovoFixture(nil).Consultar(context.Background(), url.Values{"latitude": {"x"}, "longitude": {"1"}})
	assert.Error(t, err)
}

func TestNovo_SelecaoPorNome(t *testing.T) {
	p, err := Novo(Config{})
	require.NoError(t, err)
	assert.Equal(t, ProvedorOpenMeteo, p.Nome(), "padrao e openmeteo")
	assert.Equal(t, FonteOpenMeteo, p.Fonte())

	p, err = Novo(Config{Provedor: "Fixture"})
	require.NoError(t, err)
	assert.Equal(t, ProvedorFixture, p.Nome())
	assert.Equal(t, FonteFixture, p.Fonte())

	_, err = Novo(Config{Provedor: "outro"})
	assert.Error(t, err)
}

func TestOpenMeteo_URLBaseEChave(t *testing.T) {
	assert.Equal(t, baseURLPublica, NovoOpenMeteo(Config{}).BaseURL())
	assert.Equal(t, baseURLComercial, NovoOpenMeteo(Config{APIKey: "k"}).BaseURL())
	assert.Equal(t, "http://om:8080", NovoOpenMeteo(Config{BaseURL: "http://om:8080/", APIKey: "k"}).BaseURL())

	var recebida string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		assert.Equal(t, "/v1/forecast", r.URL.Path)
		recebida = r.URL.Query().Get("apikey")
		_, _ = w.Write([]byte(`{}`))
	}))
	defer srv.Close()
	_, err := NovoOpenMeteo(Config{BaseURL: srv.URL, APIKey: "segredo"}).Consultar(context.Background(), url.Values{"latitude": {"1"}})
	require.NoError(t, err)
	assert.Equal(t, "segredo", recebida)
}

func TestOpenMeteo_429BackoffEQuarentena(t *testing.T) {
	var chamadas atomic.Int32
	var limitado atomic.Bool
	limitado.Store(true)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		chamadas.Add(1)
		if limitado.Load() {
			http.Error(w, `{"error":true,"reason":"Too many concurrent requests"}`, http.StatusTooManyRequests)
			return
		}
		_, _ = w.Write([]byte(`{"ok":true}`))
	}))
	defer srv.Close()

	agora := relogioFixo()
	var esperas []time.Duration
	o := NovoOpenMeteo(Config{BaseURL: srv.URL, Quarentena: 5 * time.Minute})
	o.Now = func() time.Time { return agora }
	o.Dormir = func(_ context.Context, d time.Duration) error { esperas = append(esperas, d); return nil }

	_, err := o.Consultar(context.Background(), url.Values{})
	require.ErrorIs(t, err, ErrLimite)
	assert.EqualValues(t, tentativas429, chamadas.Load())
	assert.Equal(t, []time.Duration{500 * time.Millisecond, time.Second}, esperas, "backoff exponencial")

	// Em quarentena: nao toca a rede.
	_, err = o.Consultar(context.Background(), url.Values{})
	require.ErrorIs(t, err, ErrLimite)
	assert.EqualValues(t, tentativas429, chamadas.Load())

	// Passada a quarentena e liberado o limite, volta a funcionar.
	agora = agora.Add(6 * time.Minute)
	limitado.Store(false)
	corpo, err := o.Consultar(context.Background(), url.Values{})
	require.NoError(t, err)
	assert.JSONEq(t, `{"ok":true}`, string(corpo))
}

func TestOpenMeteo_LimiteDiarioNaoInsisteEBloqueiaPorMaisTempo(t *testing.T) {
	var chamadas atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		chamadas.Add(1)
		http.Error(w, `{"error":true,"reason":"Daily API request limit exceeded. Please try again tomorrow."}`, http.StatusTooManyRequests)
	}))
	defer srv.Close()
	agora := relogioFixo()
	o := NovoOpenMeteo(Config{BaseURL: srv.URL})
	o.Now = func() time.Time { return agora }
	o.Dormir = func(context.Context, time.Duration) error { t.Fatal("nao deveria dormir"); return nil }

	_, err := o.Consultar(context.Background(), url.Values{})
	require.ErrorIs(t, err, ErrLimite)
	assert.EqualValues(t, 1, chamadas.Load())

	agora = agora.Add(30 * time.Minute) // ainda dentro de 1 h
	_, err = o.Consultar(context.Background(), url.Values{})
	require.ErrorIs(t, err, ErrLimite)
	assert.EqualValues(t, 1, chamadas.Load())
}

func TestOpenMeteo_OutroErroNaoViraLimite(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Error(w, "fora do ar", http.StatusBadGateway)
	}))
	defer srv.Close()
	_, err := NovoOpenMeteo(Config{BaseURL: srv.URL}).Consultar(context.Background(), url.Values{})
	require.Error(t, err)
	assert.NotErrorIs(t, err, ErrLimite)
	assert.Contains(t, err.Error(), "502")
}
