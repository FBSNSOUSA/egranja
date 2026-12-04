package config

import "time"

// MapaConfig configura o mapa de tempo (D50, P3-A): upstreams dos tiles,
// cache, limite de requisicoes e o alerta de aproximacao. Todas as variaveis
// estao documentadas em backend/.env.example.
type MapaConfig struct {
	BaseTileURL string // template com {z} {x} {y}
	BaseMaxZoom int

	GIBSURL           string
	GIBSCamadaGeo     string
	GIBSCamadaIR      string
	GIBSMatrixSet     string
	GIBSLatencia      time.Duration
	GIBSIntervalo     time.Duration
	UserAgent         string
	UpstreamTimeout   time.Duration
	CacheMemMB        int
	CacheDir          string
	RateLimitPerMin   int
	AlertaCron        string
	AlertaRaioKm      float64
	AlertaChuvaJanela time.Duration
	AlertaCalorJanela time.Duration
}

func loadMapa() MapaConfig {
	return MapaConfig{
		BaseTileURL:       getEnv("MAPA_BASE_TILE_URL", "https://tile.openstreetmap.org/{z}/{x}/{y}.png"),
		BaseMaxZoom:       getEnvInt("MAPA_BASE_MAX_ZOOM", 19),
		GIBSURL:           getEnv("MAPA_GIBS_URL", "https://gibs.earthdata.nasa.gov/wmts/epsg3857/best"),
		GIBSCamadaGeo:     getEnv("MAPA_GIBS_CAMADA_GEOCOLOR", "GOES-East_ABI_GeoColor"),
		GIBSCamadaIR:      getEnv("MAPA_GIBS_CAMADA_IR", "GOES-East_ABI_Band13_Clean_Infrared"),
		GIBSMatrixSet:     getEnv("MAPA_GIBS_MATRIX_SET", "GoogleMapsCompatible_Level7"),
		GIBSLatencia:      parseDuration("MAPA_GIBS_LATENCIA", time.Hour),
		GIBSIntervalo:     parseDuration("MAPA_GIBS_INTERVALO", 10*time.Minute),
		UserAgent:         getEnv("MAPA_USER_AGENT", "eGranja/2.0 (mapa de tempo)"),
		UpstreamTimeout:   parseDuration("MAPA_UPSTREAM_TIMEOUT", 8*time.Second),
		CacheMemMB:        getEnvInt("MAPA_CACHE_MEM_MB", 128),
		CacheDir:          getEnv("MAPA_CACHE_DIR", ""),
		RateLimitPerMin:   getEnvInt("MAPA_RATE_LIMIT_PER_MIN", 1200),
		AlertaCron:        getEnv("ALERTA_APROX_CRON", "*/15 * * * *"),
		AlertaRaioKm:      float64(getEnvInt("ALERTA_APROX_RAIO_KM", 50)),
		AlertaChuvaJanela: time.Duration(getEnvInt("ALERTA_APROX_CHUVA_MIN", 90)) * time.Minute,
		AlertaCalorJanela: time.Duration(getEnvInt("ALERTA_APROX_CALOR_HORAS", 24)) * time.Hour,
	}
}
