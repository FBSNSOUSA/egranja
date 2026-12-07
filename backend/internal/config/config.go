// Package config carrega e valida a configuracao do backend a partir de
// variaveis de ambiente. Toda variavel nova deve ser documentada em
// backend/.env.example.
package config

import (
	"crypto/rand"
	"encoding/base64"
	"errors"
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/joho/godotenv"
)

// Ambientes aceitos em APP_ENV.
const (
	EnvDevelopment = "development"
	EnvTest        = "test"
	EnvStaging     = "staging"
	EnvProduction  = "production"
)

// MinJWTSecretLen e o tamanho minimo do JWT_SECRET fora de development (D13).
const MinJWTSecretLen = 32

// knownInsecureSecrets sao valores que ja apareceram no codigo, no
// .env.example ou na especificacao e nunca podem ser usados fora de dev.
var knownInsecureSecrets = []string{
	"chave-secreta-desenvolvimento",
	"chave-secreta-segura-trocar-em-producao",
	"changeme",
	"secret",
	"dev-only-insecure-jwt-secret-change-me-0000",
}

// Config armazena todas as configuracoes do backend Granjex.
type Config struct {
	AppEnv string

	// Servidor HTTP
	Port            string
	ShutdownTimeout time.Duration
	MaxBodyBytes    int64
	TrustedProxies  []string
	CORSOrigins     []string

	// Logs
	LogLevel  string
	LogFormat string // json | text

	// Banco de Dados
	DatabaseURL    string
	DBMaxOpenConns int
	DBMaxIdleConns int

	// JWT (D12)
	JWTSecret        string
	JWTIssuer        string
	JWTAudience      string
	JWTAccessExpiry  time.Duration
	JWTRefreshExpiry time.Duration

	// Bcrypt
	BcryptCost int

	// Rate limit (D15), em requisicoes por minuto por IP
	RateLimitGeneral  int
	RateLimitLogin    int
	RateLimitRegister int
	RateLimitRefresh  int
	RateLimitForgot   int
	LoginMaxFailures  int
	LoginLockout      time.Duration

	// Chave mestra de cifragem (D13/D40). Base64 de 32 bytes.
	AIMasterKey string

	// Storage (MinIO/S3)
	StorageEndpoint  string
	StorageAccessKey string
	StorageSecretKey string
	StorageBucket    string
	StorageUseSSL    bool
	StoragePublicURL string

	// Notificacoes push (ntfy, D42; usado pelo P2-C)
	NtfyURL       string
	NtfyPublicURL string
	NtfyUser      string
	NtfyPassword  string

	// Clima (Open-Meteo, D44; usado pelo P2-C/P3-A)
	OpenMeteoBaseURL string        // vazio = API publica (ou comercial, se houver chave)
	OpenMeteoAPIKey  string        // plano comercial (customer-api.open-meteo.com)
	ClimaProvedor    string        // openmeteo (padrao) | fixture (dev/E2E)
	ClimaCacheTTL    time.Duration // validade da previsao em cache
	ClimaGradeTTL    time.Duration // validade da grade do mapa em cache

	// Mapa de tempo (D50, P3-A): proxy de tiles e alerta de aproximacao.
	Mapa MapaConfig
	// Cobranca (D85, D98): Asaas (sandbox) ou gateway fake.
	Cobranca CobrancaConfig

	// URL publica do app (links de notificacao e de redefinicao de senha).
	AppPublicURL string
	// Retencao das leituras IoT brutas (D45/D63) e prazo dos uploads diretos pendentes.
	IoTRetencao      time.Duration
	MidiaPendenteTTL time.Duration

	// Registro de Provedores de IA (D40, P2-D). Os provedores sao cadastrados
	// pelo admin; GEMINI_API_KEY/GEMINI_MODEL so criam um provedor no 1o boot.
	AIMaxCallsPerUserDay  int
	AIAllowedPrivateHosts []string
	GeminiAPIKey          string
	GeminiModel           string

	// WhatsApp Cloud API (D43): desligado por padrao.
	WhatsAppEnabled       bool
	WhatsAppGraphBaseURL  string
	WhatsAppGraphVersion  string
	WhatsAppPhoneNumberID string
	WhatsAppWABAID        string
	WhatsAppAccessToken   string
	WhatsAppAppSecret     string
	WhatsAppVerifyToken   string
	WhatsAppDefaultLang   string
	WhatsAppMaxMPS        int
	WhatsAppAppDeepLink   string

	// LGPD (P2-E): contato do encarregado e retencao em dias (D62, D63).
	// Zero ou negativo = padrao de privacidade.PoliticaPadrao.
	PrivacyContactEmail           string
	RetencaoIoTDias               int
	RetencaoMidiaChatDias         int
	RetencaoAudioIADias           int
	RetencaoVisitantesDias        int
	RetencaoIAInteracoesDias      int
	RetencaoWhatsAppHistoricoDias int
	RetencaoSyncDias              int
	RetencaoIntervalo             time.Duration

	// MQTT (IoT)
	MQTTBrokerURL   string
	MQTTUsername    string
	MQTTPassword    string
	MQTTTopicPrefix string

	// Previsao do Tempo
	WeatherProvider       string
	WeatherFallbackAPIKey string
	WeatherCronSchedule   string

	// SMTP (Email - Reset de Senha)
	SMTPHost string
	SMTPPort int
	SMTPUser string
	SMTPPass string
	SMTPFrom string

	// generatedJWTSecret indica que o segredo foi gerado em memoria (dev).
	generatedJWTSecret bool
}

// Load carrega as configuracoes a partir de variaveis de ambiente.
// Tenta carregar .env se existir (sem erro se nao encontrar).
func Load() *Config {
	_ = godotenv.Load()

	appEnv := strings.ToLower(getEnv("APP_ENV", EnvDevelopment))
	dev := appEnv == EnvDevelopment

	defaultDB := ""
	if dev {
		defaultDB = "postgres://egranja:egranja_dev@localhost:5432/egranja?sslmode=disable"
	}

	cfg := &Config{
		AppEnv: appEnv,

		Port:            getEnv("PORT", "8080"),
		ShutdownTimeout: parseDuration("SHUTDOWN_TIMEOUT", 15*time.Second),
		MaxBodyBytes:    int64(getEnvInt("MAX_BODY_BYTES", 1<<20)),
		TrustedProxies:  getEnvList("TRUSTED_PROXIES"),
		CORSOrigins:     getEnvList("CORS_ALLOWED_ORIGINS"),

		LogLevel:  strings.ToLower(getEnv("LOG_LEVEL", "info")),
		LogFormat: strings.ToLower(getEnv("LOG_FORMAT", defaultLogFormat(dev))),

		DatabaseURL:    getEnv("DATABASE_URL", defaultDB),
		DBMaxOpenConns: getEnvInt("DB_MAX_OPEN_CONNS", 25),
		DBMaxIdleConns: getEnvInt("DB_MAX_IDLE_CONNS", 10),

		JWTSecret:        os.Getenv("JWT_SECRET"),
		JWTIssuer:        getEnv("JWT_ISSUER", "egranja"),
		JWTAudience:      getEnv("JWT_AUDIENCE", "egranja-api"),
		JWTAccessExpiry:  parseDuration("JWT_ACCESS_EXPIRY", 30*time.Minute),
		JWTRefreshExpiry: parseDuration("JWT_REFRESH_EXPIRY", 30*24*time.Hour),

		BcryptCost: getEnvInt("BCRYPT_COST", 12),

		RateLimitGeneral:  getEnvInt("RATE_LIMIT_GENERAL_PER_MIN", 300),
		RateLimitLogin:    getEnvInt("RATE_LIMIT_LOGIN_PER_MIN", 10),
		RateLimitRegister: getEnvInt("RATE_LIMIT_REGISTER_PER_MIN", 5),
		RateLimitRefresh:  getEnvInt("RATE_LIMIT_REFRESH_PER_MIN", 30),
		RateLimitForgot:   getEnvInt("RATE_LIMIT_FORGOT_PER_MIN", 3),
		LoginMaxFailures:  getEnvInt("LOGIN_MAX_FAILURES", 5),
		LoginLockout:      parseDuration("LOGIN_LOCKOUT", 15*time.Minute),

		AIMasterKey: os.Getenv("AI_MASTER_KEY"),

		StorageEndpoint:  getEnv("STORAGE_ENDPOINT", "localhost:9000"),
		StorageAccessKey: os.Getenv("STORAGE_ACCESS_KEY"),
		StorageSecretKey: os.Getenv("STORAGE_SECRET_KEY"),
		StorageBucket:    getEnv("STORAGE_BUCKET", "egranja-media"),
		StorageUseSSL:    getEnvBool("STORAGE_USE_SSL", false),
		StoragePublicURL: os.Getenv("STORAGE_PUBLIC_URL"),

		NtfyURL:       os.Getenv("NTFY_URL"),
		NtfyPublicURL: os.Getenv("NTFY_PUBLIC_URL"),
		NtfyUser:      os.Getenv("NTFY_USER"),
		NtfyPassword:  os.Getenv("NTFY_PASSWORD"),

		OpenMeteoBaseURL: getEnv("OPEN_METEO_BASE_URL", ""),
		OpenMeteoAPIKey:  getEnv("OPEN_METEO_API_KEY", ""),
		ClimaProvedor:    getEnv("CLIMA_PROVEDOR", "openmeteo"),
		ClimaCacheTTL:    parseDuration("CLIMA_CACHE_TTL", 30*time.Minute),
		ClimaGradeTTL:    parseDuration("CLIMA_GRADE_TTL", time.Hour),
		Mapa:             loadMapa(),
		Cobranca:         loadCobranca(),

		AppPublicURL:     os.Getenv("APP_PUBLIC_URL"),
		IoTRetencao:      parseDuration("IOT_RETENCAO", 180*24*time.Hour),
		MidiaPendenteTTL: parseDuration("MIDIA_PENDENTE_TTL", 24*time.Hour),

		AIMaxCallsPerUserDay:  getEnvInt("AI_MAX_CALLS_PER_USER_DAY", 100),
		AIAllowedPrivateHosts: getEnvList("AI_ALLOWED_PRIVATE_HOSTS"),
		GeminiAPIKey:          getEnv("GEMINI_API_KEY", ""),
		GeminiModel:           getEnv("GEMINI_MODEL", "gemini-3-flash-preview"),

		WhatsAppEnabled:       getEnvBool("WHATSAPP_ENABLED", false),
		WhatsAppGraphBaseURL:  getEnv("WHATSAPP_GRAPH_BASE_URL", "https://graph.facebook.com"),
		WhatsAppGraphVersion:  getEnv("WHATSAPP_GRAPH_VERSION", "v23.0"),
		WhatsAppPhoneNumberID: os.Getenv("WHATSAPP_PHONE_NUMBER_ID"),
		WhatsAppWABAID:        os.Getenv("WHATSAPP_WABA_ID"),
		WhatsAppAccessToken:   os.Getenv("WHATSAPP_ACCESS_TOKEN"),
		WhatsAppAppSecret:     os.Getenv("WHATSAPP_APP_SECRET"),
		WhatsAppVerifyToken:   os.Getenv("WHATSAPP_VERIFY_TOKEN"),
		WhatsAppDefaultLang:   getEnv("WHATSAPP_DEFAULT_LANG", "pt_BR"),
		WhatsAppMaxMPS:        getEnvInt("WHATSAPP_MAX_MPS", 20),
		WhatsAppAppDeepLink:   os.Getenv("WHATSAPP_APP_DEEP_LINK"),

		MQTTBrokerURL:                 os.Getenv("MQTT_BROKER_URL"),
		PrivacyContactEmail:           getEnv("PRIVACY_CONTACT_EMAIL", "privacidade@egranja.local"),
		RetencaoIoTDias:               getEnvInt("RETENCAO_IOT_DIAS", 180),
		RetencaoMidiaChatDias:         getEnvInt("RETENCAO_MIDIA_CHAT_DIAS", 1825),
		RetencaoAudioIADias:           getEnvInt("RETENCAO_AUDIO_IA_DIAS", 365),
		RetencaoVisitantesDias:        getEnvInt("RETENCAO_VISITANTES_DIAS", 730),
		RetencaoIAInteracoesDias:      getEnvInt("RETENCAO_IA_INTERACOES_DIAS", 365),
		RetencaoWhatsAppHistoricoDias: getEnvInt("RETENCAO_WHATSAPP_HISTORICO_DIAS", 90),
		RetencaoSyncDias:              getEnvInt("RETENCAO_SYNC_DIAS", 90),
		RetencaoIntervalo:             parseDuration("RETENCAO_INTERVALO", 24*time.Hour),

		MQTTUsername:    getEnv("MQTT_USERNAME", ""),
		MQTTPassword:    getEnv("MQTT_PASSWORD", ""),
		MQTTTopicPrefix: getEnv("MQTT_TOPIC_PREFIX", "egranja/"),

		WeatherProvider:       getEnv("WEATHER_PROVIDER", "open-meteo"),
		WeatherFallbackAPIKey: getEnv("WEATHER_FALLBACK_API_KEY", ""),
		WeatherCronSchedule:   getEnv("WEATHER_CRON_SCHEDULE", "0 6,18 * * *"),

		SMTPHost: getEnv("SMTP_HOST", ""),
		SMTPPort: getEnvInt("SMTP_PORT", 587),
		SMTPUser: getEnv("SMTP_USER", ""),
		SMTPPass: getEnv("SMTP_PASS", ""),
		SMTPFrom: getEnv("SMTP_FROM", "noreply@egranja.com.br"),
	}

	if dev {
		if len(cfg.CORSOrigins) == 0 {
			// Flutter web servido em qualquer porta local durante o desenvolvimento.
			cfg.CORSOrigins = []string{"http://localhost:*", "http://127.0.0.1:*"}
		}
		if len(cfg.AIAllowedPrivateHosts) == 0 {
			// Provedores auto-hospedados da rede de desenvolvimento (Ollama etc.).
			cfg.AIAllowedPrivateHosts = []string{"localhost", "127.0.0.1", "ollama", "host.docker.internal"}
		}
		if cfg.JWTSecret == "" {
			// Segredo aleatorio por processo: nenhum valor fixo e conhecido (SEC-003).
			cfg.JWTSecret = randomSecret()
			cfg.generatedJWTSecret = true
		}
	}

	return cfg
}

// IsDevelopment indica APP_ENV=development.
func (c *Config) IsDevelopment() bool { return c.AppEnv == EnvDevelopment }

// GeneratedJWTSecret indica que o JWT_SECRET foi gerado em memoria (so em dev).
func (c *Config) GeneratedJWTSecret() bool { return c.generatedJWTSecret }

// GinMode devolve o modo do Gin derivado do ambiente (debug so em dev).
func (c *Config) GinMode() string {
	if c.IsDevelopment() {
		return "debug"
	}
	return "release"
}

// Validate verifica a configuracao. Fora de development, segredos ausentes,
// fracos ou conhecidos impedem a subida do backend (D13, SEC-003).
func (c *Config) Validate() error {
	var errs []error

	switch c.AppEnv {
	case EnvDevelopment, EnvTest, EnvStaging, EnvProduction:
	default:
		errs = append(errs, fmt.Errorf("APP_ENV invalido %q (use development, test, staging ou production)", c.AppEnv))
	}

	if c.DatabaseURL == "" {
		errs = append(errs, errors.New("DATABASE_URL e obrigatorio"))
	}
	if c.JWTAccessExpiry <= 0 || c.JWTRefreshExpiry <= c.JWTAccessExpiry {
		errs = append(errs, errors.New("JWT_ACCESS_EXPIRY deve ser > 0 e menor que JWT_REFRESH_EXPIRY"))
	}
	if c.LogFormat != "json" && c.LogFormat != "text" {
		errs = append(errs, fmt.Errorf("LOG_FORMAT invalido %q (json ou text)", c.LogFormat))
	}

	// Em producao, nada de dado simulado para o usuario: clima de verdade e
	// cobranca no Asaas (o fake gera PIX e boleto ficticios).
	if c.AppEnv == EnvProduction {
		if c.ClimaProvedor == "fixture" {
			errs = append(errs, errors.New("CLIMA_PROVEDOR=fixture (previsao simulada) nao e aceito em production; use openmeteo"))
		}
		if strings.TrimSpace(c.Cobranca.AsaasAPIKey) == "" {
			errs = append(errs, errors.New("ASAAS_API_KEY e obrigatorio em production (sem ela a cobranca usaria o gateway fake)"))
		}
	}

	if !c.IsDevelopment() {
		if err := ValidateJWTSecret(c.JWTSecret); err != nil {
			errs = append(errs, err)
		}
		if err := ValidateMasterKey(c.AIMasterKey); err != nil {
			errs = append(errs, err)
		}
		for _, o := range c.CORSOrigins {
			if o == "*" || strings.Contains(o, "*") {
				errs = append(errs, fmt.Errorf("CORS_ALLOWED_ORIGINS nao aceita curinga fora de development: %q", o))
			}
		}
	}

	return errors.Join(errs...)
}

// ValidateJWTSecret rejeita segredo vazio, curto ou conhecido.
func ValidateJWTSecret(secret string) error {
	if secret == "" {
		return errors.New("JWT_SECRET e obrigatorio fora de APP_ENV=development (gere com: openssl rand -base64 48)")
	}
	if len(secret) < MinJWTSecretLen {
		return fmt.Errorf("JWT_SECRET deve ter no minimo %d bytes", MinJWTSecretLen)
	}
	for _, k := range knownInsecureSecrets {
		if strings.EqualFold(secret, k) {
			return errors.New("JWT_SECRET usa um valor publico conhecido; gere um novo")
		}
	}
	return nil
}

// ValidateMasterKey exige base64 de exatamente 32 bytes (AES-256-GCM).
func ValidateMasterKey(key string) error {
	if key == "" {
		return errors.New("AI_MASTER_KEY e obrigatoria fora de APP_ENV=development (gere com: openssl rand -base64 32)")
	}
	raw, err := base64.StdEncoding.DecodeString(key)
	if err != nil || len(raw) != 32 {
		return errors.New("AI_MASTER_KEY deve ser base64 de 32 bytes")
	}
	return nil
}

func defaultLogFormat(dev bool) string {
	if dev {
		return "text"
	}
	return "json"
}

func randomSecret() string {
	b := make([]byte, 48)
	if _, err := rand.Read(b); err != nil {
		panic("falha ao gerar segredo aleatorio: " + err.Error())
	}
	return base64.RawURLEncoding.EncodeToString(b)
}

func getEnv(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

func getEnvInt(key string, fallback int) int {
	if v := os.Getenv(key); v != "" {
		if i, err := strconv.Atoi(v); err == nil {
			return i
		}
	}
	return fallback
}

func getEnvBool(key string, fallback bool) bool {
	if v := os.Getenv(key); v != "" {
		if b, err := strconv.ParseBool(v); err == nil {
			return b
		}
	}
	return fallback
}

// getEnvList le uma lista separada por virgula, ignorando itens vazios.
func getEnvList(key string) []string {
	v := os.Getenv(key)
	if v == "" {
		return nil
	}
	var out []string
	for _, p := range strings.Split(v, ",") {
		if p = strings.TrimSpace(p); p != "" {
			out = append(out, p)
		}
	}
	return out
}

func parseDuration(key string, fallback time.Duration) time.Duration {
	if v := os.Getenv(key); v != "" {
		if d, err := time.ParseDuration(v); err == nil {
			return d
		}
	}
	return fallback
}
