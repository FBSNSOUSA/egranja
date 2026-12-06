package server

import (
	"net/http"
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Galpao sem posicao propria usa a da granja; sem nenhuma, 422 com mensagem clara.
func TestClima_GalpaoSemCoordenadasUsaAGranja(t *testing.T) {
	e := newEnv(t)
	url := "/api/v1/galpoes/" + s(e.seed.GalpaoA1) + "/clima/previsao"

	require.NoError(t, e.db.Model(&model.Galpao{}).Where("id = ?", e.seed.GalpaoA1).
		Updates(map[string]interface{}{"latitude": nil, "longitude": nil}).Error)
	require.NoError(t, e.db.Model(&model.Granja{}).Where("id = ?", e.seed.GranjaA).
		Updates(map[string]interface{}{"latitude": -27.1, "longitude": -52.6}).Error)
	res := e.do("GET", url, atorA, nil)
	assert.Equal(t, http.StatusOK, res.Code, res.Body)

	require.NoError(t, e.db.Model(&model.Granja{}).Where("id = ?", e.seed.GranjaA).
		Updates(map[string]interface{}{"latitude": nil, "longitude": nil}).Error)
	res = e.do("GET", url, atorA, nil)
	assert.Equal(t, http.StatusUnprocessableEntity, res.Code, res.Body)
	assert.Equal(t, "SEM_COORDENADAS", res.errCode(t))
}
