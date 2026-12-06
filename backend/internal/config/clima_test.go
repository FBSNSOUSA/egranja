package config

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
)

func TestLoad_ClimaPadraoEEnv(t *testing.T) {
	cleanEnv(t)
	for _, k := range []string{"CLIMA_PROVEDOR", "OPEN_METEO_BASE_URL", "OPEN_METEO_API_KEY", "CLIMA_CACHE_TTL", "CLIMA_GRADE_TTL"} {
		t.Setenv(k, "")
	}
	cfg := Load()
	assert.Equal(t, "openmeteo", cfg.ClimaProvedor, "padrao: openmeteo")
	assert.Empty(t, cfg.OpenMeteoBaseURL)
	assert.Empty(t, cfg.OpenMeteoAPIKey)
	assert.Equal(t, 30*time.Minute, cfg.ClimaCacheTTL)
	assert.Equal(t, time.Hour, cfg.ClimaGradeTTL)

	t.Setenv("CLIMA_PROVEDOR", "fixture")
	t.Setenv("OPEN_METEO_API_KEY", "k")
	t.Setenv("CLIMA_CACHE_TTL", "10m")
	t.Setenv("CLIMA_GRADE_TTL", "2h")
	cfg = Load()
	assert.Equal(t, "fixture", cfg.ClimaProvedor)
	assert.Equal(t, "k", cfg.OpenMeteoAPIKey)
	assert.Equal(t, 10*time.Minute, cfg.ClimaCacheTTL)
	assert.Equal(t, 2*time.Hour, cfg.ClimaGradeTTL)
}
