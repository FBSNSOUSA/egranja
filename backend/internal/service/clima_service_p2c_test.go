package service

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// INT-013: vento so alerta acima de 60 km/h (especificacao §4.20).
func TestVerificarAlertasClima_Vento50NaoAlerta(t *testing.T) {
	svc := &ClimaService{}
	al := svc.VerificarAlertasClima(&PrevisaoTempo{Diaria: []PrevisaoDiaria{{Data: "2026-03-10", TemperaturaMax: 28, TemperaturaMin: 18, VentoMaxKmh: 50}}})
	assert.Empty(t, al)
}

func horas(temps []float64, ur float64) []PrevisaoHoraria {
	out := make([]PrevisaoHoraria, len(temps))
	base := time.Date(2026, 6, 1, 0, 0, 0, 0, time.UTC)
	for i, t := range temps {
		out[i] = PrevisaoHoraria{Hora: base.Add(time.Duration(i) * time.Hour).Format("2006-01-02T15:04"), Temperatura: t, Umidade: ur}
	}
	return out
}

// INT-013: queda > 10 °C em 24 h gera alerta; 9 °C nao.
func TestVerificarAlertasClima_QuedaBrusca(t *testing.T) {
	svc := &ClimaService{}
	temps := make([]float64, 30)
	for i := range temps {
		temps[i] = 25
	}
	temps[20] = 13.5 // queda de 11,5 °C a partir das 00h do dia 1
	al := svc.VerificarAlertasClima(&PrevisaoTempo{Horaria: horas(temps, 60)})
	require.Len(t, al, 1)
	assert.Equal(t, "queda_temperatura", al[0].Tipo)
	assert.Equal(t, "media", al[0].Severidade)
	assert.InDelta(t, 11.5, al[0].Valor, 0.001)
	assert.Equal(t, "2026-06-01", al[0].Data)

	temps[20] = 16 // queda de 9 °C
	assert.Empty(t, svc.VerificarAlertasClima(&PrevisaoTempo{Horaria: horas(temps, 60)}))
}

// INT-013: UR < 30 % gera alerta (um por dia, com a menor UR).
func TestVerificarAlertasClima_UmidadeBaixa(t *testing.T) {
	svc := &ClimaService{}
	h := horas([]float64{25, 25, 25}, 40)
	h[1].Umidade = 25
	h[2].Umidade = 18
	al := svc.VerificarAlertasClima(&PrevisaoTempo{Horaria: h})
	require.Len(t, al, 1)
	assert.Equal(t, "umidade_baixa", al[0].Tipo)
	assert.Equal(t, "alta", al[0].Severidade)
	assert.Equal(t, 18.0, al[0].Valor)
}

const openMeteoOK = `{"latitude":-23.5,"longitude":-46.6,
 "hourly":{"time":["2026-06-01T00:00"],"temperature_2m":[20.5],"relative_humidity_2m":[70],"precipitation_probability":[10],"precipitation":[0],"wind_speed_10m":[5],"wind_direction_10m":[90]},
 "daily":{"time":["2026-06-01"],"temperature_2m_max":[27],"temperature_2m_min":[15],"precipitation_sum":[0],"wind_speed_10m_max":[12]}}`

// D44 + INT-011 + MET-001: URL configuravel, cache por celula, e quando a API
// falha serve o ultimo dado REAL marcado stale; sem cache, erro (nunca inventa).
func TestClimaService_CacheEStale(t *testing.T) {
	var chamadas atomic.Int32
	var falhar atomic.Bool
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		chamadas.Add(1)
		if falhar.Load() {
			http.Error(w, "fora do ar", http.StatusBadGateway)
			return
		}
		assert.Equal(t, "/v1/forecast", r.URL.Path)
		fmt.Fprint(w, openMeteoOK)
	}))
	defer srv.Close()

	svc := NewClimaService(nil, srv.URL, logging.Discard())
	agora := time.Date(2026, 6, 1, 12, 0, 0, 0, time.UTC)
	svc.now = func() time.Time { return agora }
	ctx := context.Background()

	// Sem cache e com a API fora: erro, nunca previsao simulada.
	falhar.Store(true)
	_, err := svc.Previsao(ctx, -23.5, -46.6)
	require.ErrorIs(t, err, ErrClimaIndisponivel)

	falhar.Store(false)
	p, err := svc.Previsao(ctx, -23.5, -46.6)
	require.NoError(t, err)
	assert.False(t, p.Stale)
	assert.Equal(t, 20.5, p.Previsao.Horaria[0].Temperatura)
	n := chamadas.Load()

	// Galpao vizinho (mesma celula) dentro do TTL: sem nova chamada.
	_, err = svc.Previsao(ctx, -23.501, -46.601)
	require.NoError(t, err)
	assert.Equal(t, n, chamadas.Load())

	// Depois do TTL, com a API fora: serve o dado real antigo, marcado stale.
	agora = agora.Add(4 * time.Hour)
	falhar.Store(true)
	p, err = svc.Previsao(ctx, -23.5, -46.6)
	require.NoError(t, err)
	assert.True(t, p.Stale)
	assert.Equal(t, time.Date(2026, 6, 1, 12, 0, 0, 0, time.UTC), p.AtualizadoEm)
}

// Mensagens em pt-BR: vírgula decimal, data DD/MM e acentos.
func TestVerificarAlertasClima_MensagemPtBR(t *testing.T) {
	svc := &ClimaService{}
	al := svc.VerificarAlertasClima(&PrevisaoTempo{Diaria: []PrevisaoDiaria{{Data: "2026-03-10", TemperaturaMax: 36.4, TemperaturaMin: 20}}})
	require.Len(t, al, 1)
	assert.Equal(t, "Onda de calor: máxima prevista de 36,4 °C em 10/03. Verifique nebulização, ventilação e água.", al[0].Mensagem)
}
