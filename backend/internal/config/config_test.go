package config

import (
	"encoding/base64"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

var envKeys = []string{
	"APP_ENV", "PORT", "DATABASE_URL", "JWT_SECRET", "JWT_ACCESS_EXPIRY", "JWT_REFRESH_EXPIRY",
	"BCRYPT_COST", "STORAGE_ACCESS_KEY", "STORAGE_SECRET_KEY", "STORAGE_USE_SSL",
	"AI_MAX_CALLS_PER_USER_DAY", "AI_ALLOWED_PRIVATE_HOSTS", "WHATSAPP_ENABLED", "CORS_ALLOWED_ORIGINS", "TRUSTED_PROXIES", "AI_MASTER_KEY",
	"LOG_FORMAT", "LOG_LEVEL",
}

// cleanEnv zera as variaveis usadas pelo Load durante o teste.
func cleanEnv(t *testing.T) {
	t.Helper()
	for _, k := range envKeys {
		t.Setenv(k, "")
	}
}

func validMasterKey() string {
	return base64.StdEncoding.EncodeToString([]byte(strings.Repeat("k", 32)))
}

func TestLoad_DevelopmentDefaults(t *testing.T) {
	cleanEnv(t)
	cfg := Load()

	assert.Equal(t, EnvDevelopment, cfg.AppEnv)
	assert.Equal(t, "8080", cfg.Port)
	assert.Equal(t, "debug", cfg.GinMode())
	assert.Equal(t, 30*time.Minute, cfg.JWTAccessExpiry, "D12: access de 30 min")
	assert.Equal(t, 30*24*time.Hour, cfg.JWTRefreshExpiry, "D12: refresh de 30 dias")
	assert.Equal(t, "text", cfg.LogFormat)
	assert.NotEmpty(t, cfg.DatabaseURL)
	// SEC-003: em dev sem JWT_SECRET, o segredo e aleatorio (nenhum default fixo).
	assert.True(t, cfg.GeneratedJWTSecret())
	assert.GreaterOrEqual(t, len(cfg.JWTSecret), MinJWTSecretLen)
	assert.NotEqual(t, cfg.JWTSecret, Load().JWTSecret, "cada processo gera um segredo diferente")
	// SEC-008: sem credencial padrao de storage.
	assert.Empty(t, cfg.StorageAccessKey)
	assert.Empty(t, cfg.StorageSecretKey)
	assert.Equal(t, []string{"http://localhost:*", "http://127.0.0.1:*"}, cfg.CORSOrigins)
	require.NoError(t, cfg.Validate())
}

func TestLoad_FromEnv(t *testing.T) {
	cleanEnv(t)
	t.Setenv("PORT", "3000")
	t.Setenv("JWT_ACCESS_EXPIRY", "15m")
	t.Setenv("JWT_REFRESH_EXPIRY", "168h")
	t.Setenv("BCRYPT_COST", "14")
	t.Setenv("STORAGE_USE_SSL", "true")
	t.Setenv("CORS_ALLOWED_ORIGINS", "https://app.egranja.com.br, https://admin.egranja.com.br ,")
	t.Setenv("TRUSTED_PROXIES", "10.0.0.1,10.0.0.2")

	cfg := Load()
	assert.Equal(t, "3000", cfg.Port)
	assert.Equal(t, 15*time.Minute, cfg.JWTAccessExpiry)
	assert.Equal(t, 168*time.Hour, cfg.JWTRefreshExpiry)
	assert.Equal(t, 14, cfg.BcryptCost)
	assert.True(t, cfg.StorageUseSSL)
	assert.Equal(t, []string{"https://app.egranja.com.br", "https://admin.egranja.com.br"}, cfg.CORSOrigins)
	assert.Equal(t, []string{"10.0.0.1", "10.0.0.2"}, cfg.TrustedProxies)
}

func TestValidate_ProductionRequiresSecrets(t *testing.T) {
	cleanEnv(t)
	t.Setenv("APP_ENV", "production")
	cfg := Load()

	err := cfg.Validate()
	require.Error(t, err)
	assert.Contains(t, err.Error(), "JWT_SECRET")
	assert.Contains(t, err.Error(), "DATABASE_URL")
	assert.Contains(t, err.Error(), "AI_MASTER_KEY")
	assert.Equal(t, "release", cfg.GinMode())
	assert.Equal(t, "json", cfg.LogFormat)
	assert.False(t, cfg.GeneratedJWTSecret())
}

func TestValidate_ProductionOK(t *testing.T) {
	cleanEnv(t)
	t.Setenv("APP_ENV", "production")
	t.Setenv("DATABASE_URL", "postgres://u:p@db:5432/egranja")
	t.Setenv("JWT_SECRET", strings.Repeat("x", 48))
	t.Setenv("AI_MASTER_KEY", validMasterKey())
	t.Setenv("CORS_ALLOWED_ORIGINS", "https://app.egranja.com.br")
	t.Setenv("ASAAS_API_KEY", "chave-de-teste")

	require.NoError(t, Load().Validate())
}

func TestValidate_ProductionRecusaDadoSimulado(t *testing.T) {
	cleanEnv(t)
	t.Setenv("APP_ENV", "production")
	t.Setenv("CLIMA_PROVEDOR", "fixture")
	err := Load().Validate()
	require.Error(t, err)
	assert.Contains(t, err.Error(), "CLIMA_PROVEDOR=fixture")
	assert.Contains(t, err.Error(), "ASAAS_API_KEY")
}

func TestValidate_RejectsWildcardCORSOutsideDev(t *testing.T) {
	cleanEnv(t)
	t.Setenv("APP_ENV", "staging")
	t.Setenv("DATABASE_URL", "postgres://u:p@db:5432/egranja")
	t.Setenv("JWT_SECRET", strings.Repeat("x", 48))
	t.Setenv("AI_MASTER_KEY", validMasterKey())
	t.Setenv("CORS_ALLOWED_ORIGINS", "*")

	err := Load().Validate()
	require.Error(t, err)
	assert.Contains(t, err.Error(), "CORS_ALLOWED_ORIGINS")
}

func TestValidate_InvalidAppEnv(t *testing.T) {
	cleanEnv(t)
	t.Setenv("APP_ENV", "prod")
	err := Load().Validate()
	require.Error(t, err)
	assert.Contains(t, err.Error(), "APP_ENV")
}

func TestValidateJWTSecret(t *testing.T) {
	cases := map[string]bool{
		"":                              false,
		"curto":                         false,
		"chave-secreta-desenvolvimento": false,
		"chave-secreta-segura-trocar-em-producao": false,
		strings.Repeat("a", 31):                   false,
		strings.Repeat("a", 32):                   true,
	}
	for secret, ok := range cases {
		err := ValidateJWTSecret(secret)
		if ok {
			assert.NoError(t, err, "segredo %q deveria passar", secret)
		} else {
			assert.Error(t, err, "segredo %q deveria falhar", secret)
		}
	}
}

func TestValidateMasterKey(t *testing.T) {
	assert.NoError(t, ValidateMasterKey(validMasterKey()))
	assert.Error(t, ValidateMasterKey(""))
	assert.Error(t, ValidateMasterKey("nao-e-base64!!"))
	assert.Error(t, ValidateMasterKey(base64.StdEncoding.EncodeToString([]byte("16-bytes-apenas!"))))
}

func TestEnvParsersFallback(t *testing.T) {
	t.Setenv("TEST_INT", "abc")
	t.Setenv("TEST_BOOL", "nao")
	t.Setenv("TEST_DUR", "invalido")
	assert.Equal(t, 42, getEnvInt("TEST_INT", 42))
	assert.True(t, getEnvBool("TEST_BOOL", true))
	assert.Equal(t, 5*time.Minute, parseDuration("TEST_DUR", 5*time.Minute))
}
