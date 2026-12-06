package mapa

import (
	"errors"
	"log/slog"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/clima"
	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/gin-gonic/gin"
	"gorm.io/gorm"
)

// TTLs do cache dos tiles.
const (
	TTLBase   = 7 * 24 * time.Hour  // politica do OSM: cache minimo de 7 dias
	TTLNuvens = 30 * 24 * time.Hour // frame passado da GIBS e imutavel
)

// Modulo agrupa proxy, grade e handlers do mapa de tempo.
type Modulo struct {
	Cfg    config.MapaConfig
	Proxy  *Proxy
	OM     *OpenMeteo
	DB     *gorm.DB
	Logger *slog.Logger
	Now    func() time.Time
}

// Novo monta o modulo a partir da configuracao.
func Novo(cfg config.MapaConfig, prov clima.Provedor, gradeTTL time.Duration, db *gorm.DB, logger *slog.Logger) (*Modulo, error) {
	cache, err := NovoCache(int64(cfg.CacheMemMB)<<20, cfg.CacheDir)
	if err != nil {
		return nil, err
	}
	if cfg.GIBSIntervalo <= 0 {
		cfg.GIBSIntervalo = 10 * time.Minute
	}
	if cfg.BaseMaxZoom <= 0 {
		cfg.BaseMaxZoom = 19
	}
	return &Modulo{
		Cfg: cfg, Proxy: NovoProxy(cache, cfg.UserAgent, cfg.UpstreamTimeout),
		OM: NovoOpenMeteoComProvedor(prov, 15*time.Second, gradeTTL), DB: db, Logger: logger, Now: time.Now,
	}, nil
}

// ConfigAlerta devolve os limiares do alerta com os valores da configuracao.
func (m *Modulo) ConfigAlerta() ConfigAproximacao {
	c := ConfigPadrao()
	if m.Cfg.AlertaRaioKm > 0 {
		c.RaioKm = m.Cfg.AlertaRaioKm
	}
	if m.Cfg.AlertaChuvaJanela > 0 {
		c.JanelaChuva = m.Cfg.AlertaChuvaJanela
	}
	if m.Cfg.AlertaCalorJanela > 0 {
		c.JanelaCalor = m.Cfg.AlertaCalorJanela
	}
	return c
}

func tileParams(c *gin.Context, maxZoom int) (z, x, y int, ok bool) {
	var e1, e2, e3 error
	z, e1 = strconv.Atoi(c.Param("z"))
	x, e2 = strconv.Atoi(c.Param("x"))
	y, e3 = strconv.Atoi(strings.TrimSuffix(strings.TrimSuffix(c.Param("y"), ".png"), ".jpg"))
	if e1 != nil || e2 != nil || e3 != nil || !TileValido(z, x, y, maxZoom) {
		dto.RespondError(c, http.StatusBadRequest, "TILE_INVALIDO", "Coordenada de tile invalida.")
		return 0, 0, 0, false
	}
	return z, x, y, true
}

func (m *Modulo) servir(c *gin.Context, e Entrada, o Origem, err error, maxAge time.Duration, imutavel bool) {
	if errors.Is(err, ErrTileAusente) {
		dto.RespondError(c, http.StatusNotFound, "TILE_AUSENTE", "Esse quadro do mapa nao existe para este instante.")
		return
	}
	if err != nil {
		if m.Logger != nil {
			m.Logger.Warn("tile do mapa indisponivel", slog.Any("error", err))
		}
		dto.RespondError(c, http.StatusBadGateway, "MAPA_UPSTREAM_INDISPONIVEL", "Camada do mapa indisponivel no momento.")
		return
	}
	cc := "private, max-age=" + strconv.Itoa(int(maxAge.Seconds()))
	if imutavel && o != OrigemStale {
		cc += ", immutable"
	}
	if o == OrigemStale {
		cc = "private, max-age=60"
	}
	c.Header("Cache-Control", cc)
	c.Header("X-Cache", string(o))
	c.Data(http.StatusOK, e.ContentType, e.Corpo)
}

// TileBase serve o tile do mapa base (OSM em dev, tileserver-gl em producao).
func (m *Modulo) TileBase(c *gin.Context) {
	z, x, y, ok := tileParams(c, m.Cfg.BaseMaxZoom)
	if !ok {
		return
	}
	chave := "base/" + strconv.Itoa(z) + "/" + strconv.Itoa(x) + "/" + strconv.Itoa(y)
	e, o, err := m.Proxy.Buscar(c.Request.Context(), chave, URLBase(m.Cfg.BaseTileURL, z, x, y), TTLBase)
	m.servir(c, e, o, err, TTLBase, false)
}

// TileNuvens serve o tile de satelite da GIBS (geocolor ou ir) do instante :t.
func (m *Modulo) TileNuvens(c *gin.Context) {
	camada := ""
	switch c.Param("camada") {
	case "geocolor":
		camada = m.Cfg.GIBSCamadaGeo
	case "ir":
		camada = m.Cfg.GIBSCamadaIR
	default:
		dto.RespondError(c, http.StatusNotFound, dto.CodeNotFound, "Camada desconhecida.")
		return
	}
	t, err := ValidarTempoGIBS(c.Param("t"), m.Now(), m.Cfg.GIBSIntervalo)
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, "TEMPO_INVALIDO", "Instante fora da janela do satelite.")
		return
	}
	z, x, y, ok := tileParams(c, 7)
	if !ok {
		return
	}
	chave := "gibs/" + camada + "/" + t.Format(time.RFC3339) + "/" + strconv.Itoa(z) + "/" + strconv.Itoa(x) + "/" + strconv.Itoa(y)
	url := URLGIBS(m.Cfg.GIBSURL, camada, m.Cfg.GIBSMatrixSet, t, z, x, y)
	e, o, err := m.Proxy.Buscar(c.Request.Context(), chave, url, TTLNuvens)
	m.servir(c, e, o, err, 24*time.Hour, true)
}

// centro devolve o marcador da granja (coordenada propria ou do 1o galpao) e os galpoes.
func (m *Modulo) centro(c *gin.Context) (Local, []Local, bool) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return Local{}, nil, false
	}
	var gps []struct {
		ID              string
		Nome            string
		Latitude        float64
		Longitude       float64
		OrientacaoGraus *int
		ComprimentoM    *float64
		LarguraM        *float64
	}
	if err := m.DB.WithContext(c.Request.Context()).Raw(`
		SELECT id::text AS id, nome, latitude::float8 AS latitude, longitude::float8 AS longitude,
		       orientacao_graus, comprimento_m::float8 AS comprimento_m, largura_m::float8 AS largura_m
		  FROM galpaos WHERE granja_id = ? AND latitude IS NOT NULL AND longitude IS NOT NULL
		 ORDER BY created_at`, g.ID).Scan(&gps).Error; err != nil {
		dto.RespondInternalError(c, "Erro ao carregar os galpoes.")
		return Local{}, nil, false
	}
	galpoes := make([]Local, 0, len(gps))
	for _, p := range gps {
		galpoes = append(galpoes, Local{ID: p.ID, Nome: p.Nome, Tipo: "galpao", Lat: p.Latitude, Lon: p.Longitude,
			OrientacaoGraus: p.OrientacaoGraus, ComprimentoM: p.ComprimentoM, LarguraM: p.LarguraM})
	}
	loc := Local{ID: g.ID.String(), Nome: g.Nome, Tipo: "granja"}
	switch {
	case g.Latitude != nil && g.Longitude != nil:
		loc.Lat, loc.Lon = *g.Latitude, *g.Longitude
	case len(galpoes) > 0:
		loc.Lat, loc.Lon = galpoes[0].Lat, galpoes[0].Lon
	default:
		dto.RespondError(c, http.StatusUnprocessableEntity, "GRANJA_SEM_LOCALIZACAO",
			"Cadastre a localizacao da granja ou de um galpao para ver o mapa de tempo.")
		return Local{}, nil, false
	}
	return loc, galpoes, true
}

// Manifest descreve camadas, frames, legendas e marcadores da granja.
func (m *Modulo) Manifest(c *gin.Context) {
	granja, galpoes, ok := m.centro(c)
	if !ok {
		return
	}
	q := ParseQualidade(c.Query("qualidade"))
	man := MontarManifest(m.Now(), q, granja, galpoes, m.Cfg.GIBSIntervalo, m.Cfg.GIBSLatencia, m.Cfg.BaseMaxZoom, m.ConfigAlerta().RaioKm)
	man = comFonte(man, m.OM.Fonte())
	c.Header("Cache-Control", "private, max-age=60")
	dto.RespondSuccess(c, http.StatusOK, man)
}

// Grade devolve a grade Open-Meteo (U/V, chuva, temperatura e umidade).
func (m *Modulo) Grade(c *gin.Context) {
	granja, _, ok := m.centro(c)
	if !ok {
		return
	}
	p := PerfilDe(ParseQualidade(c.Query("qualidade")), m.Cfg.GIBSIntervalo, m.Cfg.BaseMaxZoom)
	g, err := m.OM.Grade(c.Request.Context(), granja.Lat, granja.Lon, p)
	if err != nil {
		if m.Logger != nil {
			m.Logger.Warn("grade do mapa indisponivel", slog.Any("error", err))
		}
		if errors.Is(err, ErrGradeIndisponivel) {
			dto.RespondError(c, http.StatusServiceUnavailable, "CLIMA_INDISPONIVEL", "Dados do modelo indisponiveis no momento.")
			return
		}
		dto.RespondInternalError(c, "Erro ao montar a grade.")
		return
	}
	c.Header("Cache-Control", "private, max-age=300")
	dto.RespondSuccess(c, http.StatusOK, g)
}

// Aproximacao lista os alertas de aproximacao vigentes da granja.
func (m *Modulo) Aproximacao(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	lista, err := AlertasAtivos(c.Request.Context(), m.DB, g.ID, m.Now())
	if err != nil {
		dto.RespondInternalError(c, "Erro ao carregar os alertas.")
		return
	}
	c.Header("Cache-Control", "private, max-age=60")
	dto.RespondSuccess(c, http.StatusOK, gin.H{"alertas": lista, "raio_km": m.ConfigAlerta().RaioKm,
		"janela_chuva_min": int(m.ConfigAlerta().JanelaChuva.Minutes()), "janela_calor_h": int(m.ConfigAlerta().JanelaCalor.Hours())})
}
