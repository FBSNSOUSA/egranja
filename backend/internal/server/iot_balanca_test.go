package server

import (
	"net/http"
	"net/url"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Balanca automatica (pesagem Granjex): leituras do sensor "peso" do galpao
// num intervalo, em gramas, com a mesma autorizacao de leitura do galpao.
func TestIoTBalanca_LeiturasDoDiaEmGramas(t *testing.T) {
	e := newEnv(t)
	gal := e.seed.GalpaoA1
	galA := s(gal)
	e.db.Exec("DELETE FROM iot_readings WHERE galpao_id = ? AND sensor_tipo = 'peso'", gal)
	e.db.Exec("DELETE FROM iot_sensores WHERE galpao_id = ? AND tipo = 'peso'", gal)

	agora := time.Now().UTC().Truncate(time.Second)
	de := agora.Add(-2 * time.Hour)
	ate := agora.Add(time.Minute)
	q := "?de=" + url.QueryEscape(de.Format(time.RFC3339)) + "&ate=" + url.QueryEscape(ate.Format(time.RFC3339))
	path := "/api/v1/galpoes/" + galA + "/iot/balanca"

	// Sem balanca cadastrada: sensor nulo e lista vazia.
	r := e.do("GET", path+q, atorA, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	d := r.data(t)
	assert.Nil(t, d["sensor"])
	assert.Empty(t, d["leituras"])

	// Com balanca: leituras em g e em kg viram gramas; outras e fora do intervalo ficam de fora.
	require.NoError(t, e.db.Exec("INSERT INTO iot_sensores (galpao_id, tipo, status) VALUES (?, 'peso', 'online')", gal).Error)
	ins := func(tipo string, valor float64, unidade string, ts time.Time) {
		require.NoError(t, e.db.Exec("INSERT INTO iot_readings (galpao_id, sensor_tipo, valor, unidade, timestamp) VALUES (?, ?, ?, ?, ?)",
			gal, tipo, valor, unidade, ts).Error)
	}
	ins("peso", 2350, "g", agora.Add(-90*time.Minute))
	ins("peso", 2.41, "kg", agora.Add(-60*time.Minute))
	ins("peso", 0, "g", agora.Add(-50*time.Minute)) // leitura vazia (balanca sem ave)
	ins("temperatura", 25, "C", agora.Add(-30*time.Minute))
	ins("peso", 1999, "g", agora.Add(-5*time.Hour)) // fora do intervalo

	r = e.do("GET", path+q, atorA, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	d = r.data(t)
	sensor, _ := d["sensor"].(map[string]interface{})
	require.NotNil(t, sensor)
	assert.Equal(t, "online", sensor["status"])
	leituras, _ := d["leituras"].([]interface{})
	require.Len(t, leituras, 2)
	assert.EqualValues(t, 2350, leituras[0].(map[string]interface{})["peso_g"])
	assert.EqualValues(t, 2410, leituras[1].(map[string]interface{})["peso_g"])
	assert.Equal(t, false, d["truncado"])

	// Autorizacao: quem le o galpao ve; outro produtor nao.
	assert.Equal(t, http.StatusOK, e.do("GET", path+q, atorVis, nil).Code)
	assert.Equal(t, http.StatusOK, e.do("GET", path+q, atorTec, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", path+q, atorB, nil).Code)

	// Parametros invalidos.
	assert.Equal(t, http.StatusBadRequest, e.do("GET", path+"?de=ontem", atorA, nil).Code)
	inv := "?de=" + url.QueryEscape(ate.Format(time.RFC3339)) + "&ate=" + url.QueryEscape(de.Format(time.RFC3339))
	assert.Equal(t, http.StatusBadRequest, e.do("GET", path+inv, atorA, nil).Code)
}
