package server

import (
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/clima"
	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/stretchr/testify/assert"
)

func TestNovoProvedorClima_SelecaoPorConfig(t *testing.T) {
	log := logging.Discard()
	assert.Equal(t, clima.ProvedorFixture, novoProvedorClima(&config.Config{ClimaProvedor: "fixture"}, log).Nome())
	assert.Equal(t, clima.ProvedorOpenMeteo, novoProvedorClima(&config.Config{ClimaProvedor: "openmeteo"}, log).Nome())
	assert.Equal(t, clima.ProvedorOpenMeteo, novoProvedorClima(&config.Config{}, log).Nome(), "vazio = openmeteo")
	assert.Equal(t, clima.ProvedorOpenMeteo, novoProvedorClima(&config.Config{ClimaProvedor: "xyz"}, log).Nome(), "invalido cai no openmeteo")
}
