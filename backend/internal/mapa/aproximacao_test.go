package mapa

import (
	"context"
	"math"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

func fp(v float64) *float64 { return &v }

func serie(vs ...float64) []*float64 {
	out := make([]*float64, len(vs))
	for i, v := range vs {
		if v >= 0 {
			out[i] = fp(v)
		}
	}
	return out
}

// tempos15 devolve 8 instantes de 15 em 15 min a partir de now.
func tempos15(now time.Time) []time.Time {
	var ts []time.Time
	for i := 0; i < 8; i++ {
		ts = append(ts, now.Add(time.Duration(i)*15*time.Minute))
	}
	return ts
}

func TestAvaliarChuva_CelulaSeAproximandoDisparaComETA(t *testing.T) {
	now := time.Date(2026, 12, 3, 17, 0, 0, 0, time.UTC)
	cfg := ConfigPadrao()
	// Celula forte a 50 km a sudoeste no inicio, a 25 km 30 min depois.
	am := []AmostraChuva{
		{DistKm: 0, MMh: serie(0, 0, 0, 0, 0, 0, 0, 0)},
		{DistKm: 50, Azimute: 225, MMh: serie(24, 24, 0, 0, 0, 0, 0, 0)},
		{DistKm: 25, Azimute: 225, MMh: serie(0, 0, 22, 0, 0, 0, 0, 0)},
	}
	a := AvaliarChuva(tempos15(now), am, now, cfg)
	require.NotNil(t, a)
	require.Equal(t, 50.0, a.DistKm)
	require.Equal(t, 225.0, a.Azimute)
	require.True(t, a.Forte)
	// 25 km em 30 min (0,833 km/min): chega 30 min depois do ultimo passo => 60 min.
	require.Equal(t, 60*time.Minute, a.ETA)
	require.Contains(t, TextoChuva(a, now, time.UTC), "Chuva forte a ~50 km a sudoeste, chegada estimada em ~60 min")
}

func TestAvaliarChuva_PrevisaoNoPontoDaGranjaUsaETADireto(t *testing.T) {
	now := time.Date(2026, 12, 3, 17, 0, 0, 0, time.UTC)
	am := []AmostraChuva{{DistKm: 0, MMh: serie(0, 0, 0, 8, 8, 0, 0, 0)}}
	a := AvaliarChuva(tempos15(now), am, now, ConfigPadrao())
	require.NotNil(t, a)
	require.Equal(t, 45*time.Minute, a.ETA)
	require.False(t, a.Forte)
	require.False(t, a.JaChovendo)
}

func TestAvaliarChuva_NaoDispara(t *testing.T) {
	now := time.Date(2026, 12, 3, 17, 0, 0, 0, time.UTC)
	cfg := ConfigPadrao()
	casos := map[string][]AmostraChuva{
		"sem chuva": {{DistKm: 0, MMh: serie(0, 0, 0, 0, 0, 0, 0, 0)}, {DistKm: 50, MMh: serie(1, 2, 0, 0, 0, 0, 0, 0)}},
		"se afastando": {
			{DistKm: 25, Azimute: 90, MMh: serie(10, 0, 0, 0, 0, 0, 0, 0)},
			{DistKm: 50, Azimute: 90, MMh: serie(0, 0, 10, 0, 0, 0, 0, 0)},
		},
		"fora do raio":   {{DistKm: 80, MMh: serie(30, 30, 30, 30, 30, 30, 30, 30)}},
		"um instante so": {{DistKm: 50, MMh: serie(0, 0, 0, 9, 0, 0, 0, 0)}},
		"aproxima devagar demais": {
			{DistKm: 50, Azimute: 0, MMh: serie(10, 0, 0, 0, 0, 0, 0, 0)},
			{DistKm: 48, Azimute: 0, MMh: serie(0, 0, 0, 0, 10, 0, 0, 0)},
		},
		"chuva fora da janela de 90 min": {{DistKm: 0, MMh: serie(0, 0, 0, 0, 0, 0, 0, 30)}},
		"valores ausentes":               {{DistKm: 0, MMh: serie(-1, -1, -1, -1, -1, -1, -1, -1)}},
	}
	for nome, am := range casos {
		require.Nil(t, AvaliarChuva(tempos15(now), am, now, cfg), nome)
	}
}

func TestAvaliarChuva_JaChovendoNaGranja(t *testing.T) {
	now := time.Date(2026, 12, 3, 17, 0, 0, 0, time.UTC)
	a := AvaliarChuva(tempos15(now), []AmostraChuva{{DistKm: 0, MMh: serie(25, 25, 0, 0, 0, 0, 0, 0)}}, now, ConfigPadrao())
	require.NotNil(t, a)
	require.True(t, a.JaChovendo)
	require.True(t, a.Forte)
	require.Equal(t, time.Duration(0), a.ETA)
	require.Contains(t, TextoChuva(a, now, time.UTC), "sobre a granja agora (25,0 mm/h)")
}

func TestITUeAvaliarCalor(t *testing.T) {
	require.InDelta(t, 82.6, ITU(32, 60), 0.05)
	require.InDelta(t, 78.2, ITU(30, 50), 0.05)

	now := time.Date(2026, 12, 3, 9, 30, 0, 0, time.UTC)
	horas := []HoraCalor{
		{T: now.Add(-3 * time.Hour).Truncate(time.Hour), Temp: fp(40), UR: fp(80)}, // passado: ignora
		{T: now.Add(2 * time.Hour).Truncate(time.Hour), Temp: fp(28), UR: fp(50)},  // ITU 75,6
		{T: now.Add(4 * time.Hour).Truncate(time.Hour), Temp: fp(31), UR: fp(60)},  // 81,0
		{T: now.Add(5 * time.Hour).Truncate(time.Hour), Temp: fp(34), UR: fp(70)},  // 87,3 critico
		{T: now.Add(6 * time.Hour).Truncate(time.Hour), Temp: nil, UR: fp(70)},     // ausente
		{T: now.Add(30 * time.Hour).Truncate(time.Hour), Temp: fp(45), UR: fp(90)}, // fora das 24 h
	}
	a := AvaliarCalor(horas, now, ConfigPadrao())
	require.NotNil(t, a)
	require.Equal(t, now.Add(4*time.Hour).Truncate(time.Hour), a.Inicio)
	require.Equal(t, now.Add(6*time.Hour).Truncate(time.Hour), a.Fim)
	require.Equal(t, now.Add(5*time.Hour).Truncate(time.Hour), a.Pico)
	require.InDelta(t, 87.3, a.ITUMax, 0.05)
	require.Equal(t, 34.0, a.TempMax)
	require.True(t, a.Critico)
	require.Contains(t, TextoCalor(a, now, time.UTC), "Calor critico previsto hoje a partir das 13:00")

	require.Nil(t, AvaliarCalor(horas[:2], now, ConfigPadrao()))
}

func TestGeodesiaEDirecoes(t *testing.T) {
	la, lo := Destino(-27, -52, 50, 225)
	require.InDelta(t, 50, DistanciaKm(-27, -52, la, lo), 0.01)
	require.Less(t, la, -27.0)
	require.Less(t, lo, -52.0)
	require.Equal(t, "sudoeste", Cardinal(225))
	require.Equal(t, "norte", Cardinal(359))
	require.Equal(t, "leste", Cardinal(80))

	u, v := VentoUV(10, 270) // vento de oeste sopra para leste
	require.InDelta(t, 10, u, 1e-9)
	require.InDelta(t, 0, v, 1e-9)
	u, v = VentoUV(5, 0) // vento norte sopra para sul
	require.InDelta(t, 0, u, 1e-9)
	require.InDelta(t, -5, v, 1e-9)
}

// omFalso devolve uma resposta Open-Meteo multiponto com n pontos.
func omFalso(t *testing.T, corpo func(r *http.Request) string) *httptest.Server {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		require.Equal(t, "/v1/forecast", r.URL.Path)
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(corpo(r)))
	}))
	t.Cleanup(srv.Close)
	return srv
}

func TestOpenMeteo_GradeComUVeCache(t *testing.T) {
	var chamadas int
	srv := omFalso(t, func(r *http.Request) string {
		chamadas++
		n := len(strings.Split(r.URL.Query().Get("latitude"), ","))
		require.Equal(t, "ms", r.URL.Query().Get("wind_speed_unit"))
		require.Equal(t, "6", r.URL.Query().Get("past_hours"))
		ponto := `{"latitude":0,"longitude":0,"hourly":{"time":[1764763200,1764766800],` +
			`"temperature_2m":[25.04,26.0],"relative_humidity_2m":[70,null],"precipitation":[0,1.25],` +
			`"wind_speed_10m":[10,5],"wind_direction_10m":[270,0]}}`
		return "[" + strings.TrimSuffix(strings.Repeat(ponto+",", n), ",") + "]"
	})
	om := NovoOpenMeteo(srv.URL, time.Second)
	agora := time.Unix(1764766800+600, 0)
	om.Now = func() time.Time { return agora }
	p := PerfilDe(QualidadeNormal, 10*time.Minute, 19)

	g, err := om.Grade(context.Background(), -27.0964, -52.6183, p)
	require.NoError(t, err)
	require.Equal(t, 7, g.NX)
	require.Equal(t, 7, g.NY)
	require.Len(t, g.Tempos, 2)
	require.Equal(t, 1, g.IndiceAgora)
	require.Len(t, g.Variaveis[VarU][0], 49)
	require.InDelta(t, 10, float64(*g.Variaveis[VarU][0][0]), 1e-6)
	require.InDelta(t, -5, float64(*g.Variaveis[VarV][1][0]), 1e-6)
	require.InDelta(t, 36, float64(*g.Variaveis[VarVento][0][0]), 1e-6)
	require.InDelta(t, 25.0, float64(*g.Variaveis[VarTemperatura][0][0]), 1e-6)
	require.Nil(t, g.Variaveis[VarUmidade][1][0], "ausente continua ausente")
	require.False(t, g.Stale)
	require.True(t, g.BBox[0] < g.BBox[2] && g.BBox[1] < g.BBox[3])

	// Mesma celula de 0,25 grau: cache, sem nova chamada.
	_, err = om.Grade(context.Background(), -27.05, -52.55, p)
	require.NoError(t, err)
	require.Equal(t, 1, chamadas)
}

func TestOpenMeteo_FalhaServeStaleOuErro(t *testing.T) {
	falhar := false
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if falhar {
			http.Error(w, "fora", http.StatusBadGateway)
			return
		}
		n := len(strings.Split(r.URL.Query().Get("latitude"), ","))
		ponto := `{"hourly":{"time":[1764763200],"temperature_2m":[20],"relative_humidity_2m":[50],"precipitation":[0],"wind_speed_10m":[1],"wind_direction_10m":[90]}}`
		_, _ = w.Write([]byte("[" + strings.TrimSuffix(strings.Repeat(ponto+",", n), ",") + "]"))
	}))
	defer srv.Close()
	om := NovoOpenMeteo(srv.URL, time.Second)
	agora := time.Unix(1764763200, 0)
	om.Now = func() time.Time { return agora }
	p := PerfilDe(QualidadeBaixa, 10*time.Minute, 19)

	falhar = true
	_, err := om.Grade(context.Background(), -27, -52, p)
	require.ErrorIs(t, err, ErrGradeIndisponivel)

	falhar = false
	_, err = om.Grade(context.Background(), -27, -52, p)
	require.NoError(t, err)
	agora = agora.Add(2 * time.Hour)
	falhar = true
	g, err := om.Grade(context.Background(), -27, -52, p)
	require.NoError(t, err)
	require.True(t, g.Stale)
	require.Equal(t, 5, g.NX)
}

func TestOpenMeteo_DadosAproximacaoAnelEmMMh(t *testing.T) {
	srv := omFalso(t, func(r *http.Request) string {
		lats := strings.Split(r.URL.Query().Get("latitude"), ",")
		require.Len(t, lats, 17) // granja + 8 direcoes x 2 distancias
		require.Equal(t, "precipitation", r.URL.Query().Get("minutely_15"))
		ponto := `{"minutely_15":{"time":[1764781200,1764782100],"precipitation":[0.5,null]},` +
			`"hourly":{"time":[1764781200],"temperature_2m":[30],"relative_humidity_2m":[60]}}`
		return "[" + strings.TrimSuffix(strings.Repeat(ponto+",", len(lats)), ",") + "]"
	})
	om := NovoOpenMeteo(srv.URL, time.Second)
	d, err := om.DadosAproximacao(context.Background(), -27, -52, 50)
	require.NoError(t, err)
	require.Len(t, d.Amostras, 17)
	require.Equal(t, 0.0, d.Amostras[0].DistKm)
	require.Equal(t, 25.0, d.Amostras[1].DistKm)
	require.Equal(t, 50.0, d.Amostras[16].DistKm)
	require.InDelta(t, 2.0, *d.Amostras[3].MMh[0], 1e-9, "0,5 mm em 15 min = 2 mm/h")
	require.Nil(t, d.Amostras[3].MMh[1])
	require.Len(t, d.Horas, 1)
	require.False(t, math.IsNaN(*d.Horas[0].Temp))
}
