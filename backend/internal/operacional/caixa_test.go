package operacional

import (
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestCalcularRateio(t *testing.T) {
	a, b, c := uuid.New(), uuid.New(), uuid.New()
	// R$ 100,00 em 3 partes iguais: 33,33 + 33,33 + 33,34 (a ultima absorve o centavo).
	v, err := CalcularRateio(100, []RateioInput{{a, 33.33}, {b, 33.33}, {c, 33.34}})
	require.NoError(t, err)
	assert.Equal(t, []float64{33.33, 33.33, 33.34}, v)

	// R$ 1.000,00 em 60% / 40%.
	v, err = CalcularRateio(1000, []RateioInput{{a, 60}, {b, 40}})
	require.NoError(t, err)
	assert.Equal(t, []float64{600, 400}, v)

	// Soma sempre fecha no valor, mesmo com dizima.
	v, _ = CalcularRateio(0.10, []RateioInput{{a, 33.33}, {b, 33.33}, {c, 33.34}})
	assert.InDelta(t, 0.10, v[0]+v[1]+v[2], 0.0001)

	_, err = CalcularRateio(100, []RateioInput{{a, 50}, {b, 40}})
	assert.Error(t, err, "soma diferente de 100")
	_, err = CalcularRateio(100, []RateioInput{{a, 50}, {a, 50}})
	assert.Error(t, err, "lote repetido")
	v, err = CalcularRateio(100, nil)
	assert.NoError(t, err)
	assert.Nil(t, v)
}
