package service

import (
	"context"
	"net/url"
	"sync/atomic"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/clima"
	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// provFalso conta chamadas, devolve um corpo fixo e pode simular o 429.
type provFalso struct {
	chamadas atomic.Int32
	limite   atomic.Bool
}

func (p *provFalso) Nome() string  { return "falso" }
func (p *provFalso) Fonte() string { return "Fonte falsa" }
func (p *provFalso) Consultar(context.Context, url.Values) ([]byte, error) {
	p.chamadas.Add(1)
	if p.limite.Load() {
		return nil, clima.ErrLimite
	}
	return []byte(openMeteoOK), nil
}

func TestClimaService_CacheHitTTLEStaleEm429(t *testing.T) {
	prov := &provFalso{}
	svc := NewClimaServiceComProvedor(nil, prov, 30*time.Minute, logging.Discard())
	agora := time.Date(2026, 6, 1, 12, 0, 0, 0, time.UTC)
	svc.now = func() time.Time { return agora }
	ctx := context.Background()

	p, err := svc.Previsao(ctx, -23.5, -46.6)
	require.NoError(t, err)
	assert.False(t, p.Stale)
	assert.EqualValues(t, 1, prov.chamadas.Load())

	// hit: dentro do TTL e na mesma celula de 0,1 grau (-23.5/-46.6)
	agora = agora.Add(29 * time.Minute)
	p, err = svc.Previsao(ctx, -23.54, -46.57)
	require.NoError(t, err)
	assert.False(t, p.Stale)
	assert.EqualValues(t, 1, prov.chamadas.Load(), "dentro do TTL nao consulta")

	// outra celula (>= 0,1 grau): consulta de novo
	_, err = svc.Previsao(ctx, -23.7, -46.6)
	require.NoError(t, err)
	assert.EqualValues(t, 2, prov.chamadas.Load())

	// TTL vencido com o provedor respondendo 429: serve o vencido, marcado stale
	agora = agora.Add(2 * time.Minute)
	prov.limite.Store(true)
	p, err = svc.Previsao(ctx, -23.5, -46.6)
	require.NoError(t, err)
	assert.True(t, p.Stale)
	assert.Equal(t, 20.5, p.Previsao.Horaria[0].Temperatura)
	assert.EqualValues(t, 3, prov.chamadas.Load())

	// celula nunca consultada e 429: sem cache, indisponivel
	_, err = svc.Previsao(ctx, -10, -50)
	assert.ErrorIs(t, err, ErrClimaIndisponivel)

	// passou o limite de idade (48 h): nem o vencido e servido
	agora = agora.Add(ClimaCacheMax + time.Hour)
	_, err = svc.Previsao(ctx, -23.5, -46.6)
	assert.ErrorIs(t, err, ErrClimaIndisponivel)

	// provedor volta: dado fresco
	prov.limite.Store(false)
	p, err = svc.Previsao(ctx, -23.5, -46.6)
	require.NoError(t, err)
	assert.False(t, p.Stale)
}

func TestClimaService_FixtureDeterministicoSemAlertas(t *testing.T) {
	svc := NewClimaServiceComProvedor(nil, clima.NovoFixture(nil), 0, logging.Discard())
	assert.Equal(t, clima.FonteFixture, svc.Fonte())
	assert.Equal(t, ClimaCacheTTL, svc.ttl, "ttl zero usa o padrao")

	p, err := svc.Previsao(context.Background(), -27.0964, -52.6183)
	require.NoError(t, err)
	assert.Len(t, p.Previsao.Diaria, 7)
	assert.Len(t, p.Previsao.Horaria, 7*24)
	assert.Empty(t, svc.VerificarAlertasClima(p.Previsao), "o fixture nao dispara alertas")

	outro := NewClimaServiceComProvedor(nil, clima.NovoFixture(nil), 0, logging.Discard())
	q, err := outro.Previsao(context.Background(), -27.0964, -52.6183)
	require.NoError(t, err)
	assert.Equal(t, p.Previsao.Horaria[10], q.Previsao.Horaria[10])
}
