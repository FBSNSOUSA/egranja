package mapa

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/clima"
	"golang.org/x/sync/singleflight"
)

// Grade e o campo do modelo sobre a area da granja: pontos regulares em
// lat/lon com series horarias (passado e previsao). Valores ausentes no
// upstream viram null (nunca sao inventados).
type Grade struct {
	BBox         [4]float64              `json:"bbox"` // sul, oeste, norte, leste
	NX           int                     `json:"nx"`
	NY           int                     `json:"ny"`
	Lats         []float64               `json:"lats"` // sul -> norte
	Lons         []float64               `json:"lons"` // oeste -> leste
	Tempos       []time.Time             `json:"tempos"`
	IndiceAgora  int                     `json:"indice_agora"`
	Variaveis    map[string][][]*float32 `json:"variaveis"` // var -> [tempo][j*nx+i]
	Unidades     map[string]string       `json:"unidades"`
	AtualizadoEm time.Time               `json:"atualizado_em"`
	Stale        bool                    `json:"stale"`
	Fonte        string                  `json:"fonte"`
}

// Variaveis da grade.
const (
	VarTemperatura = "temperatura" // grau C
	VarUmidade     = "umidade"     // %
	VarChuva       = "chuva"       // mm/h
	VarVento       = "vento"       // km/h
	VarU           = "u"           // m/s, para leste
	VarV           = "v"           // m/s, para norte
)

// OpenMeteo consulta a API Open-Meteo (publica em dev; auto-hospedada em
// producao, D44) com cache por celula e single-flight.
type OpenMeteo struct {
	Prov     clima.Provedor
	Timeout  time.Duration
	Now      func() time.Time
	TTL      time.Duration // grade fresca
	MaxIdade time.Duration // grade antiga servida como stale se a fonte cair

	mu    sync.Mutex
	cache map[string]gradeCache
	sf    singleflight.Group
}

type gradeCache struct {
	g  *Grade
	em time.Time
}

// NovoOpenMeteo cria o cliente com o provedor Open-Meteo na URL dada.
func NovoOpenMeteo(baseURL string, timeout time.Duration) *OpenMeteo {
	return NovoOpenMeteoComProvedor(clima.NovoOpenMeteo(clima.Config{BaseURL: baseURL, Timeout: timeout}), timeout, time.Hour)
}

// NovoOpenMeteoComProvedor cria o cliente sobre qualquer provedor (Open-Meteo
// ou fixture). ttl e a validade da grade em cache; vencida, ela so e servida
// (marcada stale) se o provedor falhar.
func NovoOpenMeteoComProvedor(prov clima.Provedor, timeout, ttl time.Duration) *OpenMeteo {
	if timeout <= 0 {
		timeout = 10 * time.Second
	}
	if ttl <= 0 {
		ttl = time.Hour
	}
	return &OpenMeteo{
		Prov: prov, Timeout: timeout,
		Now: time.Now, TTL: ttl, MaxIdade: 12 * time.Hour, cache: map[string]gradeCache{},
	}
}

// ErrGradeIndisponivel indica que nao ha grade real para servir.
var ErrGradeIndisponivel = errors.New("mapa: grade do modelo indisponivel")

// PontosGrade devolve as latitudes e longitudes de uma grade n x n centrada.
func PontosGrade(lat, lon, raioGraus float64, n int) (lats, lons []float64) {
	if n < 2 {
		n = 2
	}
	passo := 2 * raioGraus / float64(n-1)
	for i := 0; i < n; i++ {
		lats = append(lats, arred(lat-raioGraus+float64(i)*passo, 4))
		lons = append(lons, arred(lon-raioGraus+float64(i)*passo, 4))
	}
	return lats, lons
}

// Grade devolve a grade da area centrada em lat/lon para o perfil.
func (o *OpenMeteo) Grade(ctx context.Context, lat, lon float64, p Perfil) (*Grade, error) {
	// Celula de 0,25 grau: granjas vizinhas compartilham a mesma grade.
	clat, clon := math.Round(lat*4)/4, math.Round(lon*4)/4
	chave := fmt.Sprintf("grade:%.2f,%.2f,%d,%d,%d,%.2f", clat, clon, p.GradeN, p.HorasPassado, p.HorasPrevisao, p.GradeRaioGraus)
	now := o.Now()
	o.mu.Lock()
	item, tem := o.cache[chave]
	o.mu.Unlock()
	if tem && now.Sub(item.em) < o.TTL {
		return comAgora(item.g, now, false), nil
	}
	v, err, _ := o.sf.Do(chave, func() (interface{}, error) {
		c, cancel := context.WithTimeout(context.WithoutCancel(ctx), o.Timeout)
		defer cancel()
		return o.buscarGrade(c, clat, clon, p)
	})
	if err != nil {
		if tem && now.Sub(item.em) < o.MaxIdade {
			return comAgora(item.g, now, true), nil
		}
		return nil, fmt.Errorf("%w: %v", ErrGradeIndisponivel, err)
	}
	g := v.(*Grade)
	o.mu.Lock()
	o.cache[chave] = gradeCache{g: g, em: g.AtualizadoEm}
	o.mu.Unlock()
	return comAgora(g, now, false), nil
}

// comAgora devolve uma copia rasa com o indice do frame "agora" e o stale.
func comAgora(g *Grade, now time.Time, stale bool) *Grade {
	c := *g
	c.Stale = stale
	c.IndiceAgora = IndiceAgora(g.Tempos, now)
	return &c
}

// IndiceAgora devolve o ultimo instante <= now (0 se todos forem futuros).
func IndiceAgora(tempos []time.Time, now time.Time) int {
	idx := 0
	for i, t := range tempos {
		if !t.After(now) {
			idx = i
		}
	}
	return idx
}

// omPonto e a resposta de um ponto (timeformat=unixtime).
type omPonto struct {
	Latitude  float64 `json:"latitude"`
	Longitude float64 `json:"longitude"`
	Hourly    struct {
		Time []int64    `json:"time"`
		T    []*float64 `json:"temperature_2m"`
		RH   []*float64 `json:"relative_humidity_2m"`
		P    []*float64 `json:"precipitation"`
		WS   []*float64 `json:"wind_speed_10m"`
		WD   []*float64 `json:"wind_direction_10m"`
	} `json:"hourly"`
	Minutely15 struct {
		Time []int64    `json:"time"`
		P    []*float64 `json:"precipitation"`
	} `json:"minutely_15"`
}

func (o *OpenMeteo) consultar(ctx context.Context, lats, lons []float64, params url.Values) ([]omPonto, error) {
	ls, ns := make([]string, len(lats)), make([]string, len(lons))
	for i := range lats {
		ls[i] = fmt.Sprintf("%.4f", lats[i])
		ns[i] = fmt.Sprintf("%.4f", lons[i])
	}
	params.Set("latitude", strings.Join(ls, ","))
	params.Set("longitude", strings.Join(ns, ","))
	params.Set("timezone", "GMT")
	params.Set("timeformat", "unixtime")
	body, err := o.Prov.Consultar(ctx, params)
	if err != nil {
		return nil, err
	}
	var pts []omPonto
	if t := strings.TrimSpace(string(body)); strings.HasPrefix(t, "{") {
		var p omPonto
		if err := json.Unmarshal(body, &p); err != nil {
			return nil, err
		}
		pts = []omPonto{p}
	} else if err := json.Unmarshal(body, &pts); err != nil {
		return nil, err
	}
	if len(pts) != len(lats) {
		return nil, fmt.Errorf("open-meteo devolveu %d pontos, esperados %d", len(pts), len(lats))
	}
	return pts, nil
}

func (o *OpenMeteo) buscarGrade(ctx context.Context, lat, lon float64, p Perfil) (*Grade, error) {
	glats, glons := PontosGrade(lat, lon, p.GradeRaioGraus, p.GradeN)
	n := len(glats)
	var lats, lons []float64 // ordem: linha j (sul->norte), coluna i (oeste->leste)
	for j := 0; j < n; j++ {
		for i := 0; i < n; i++ {
			lats = append(lats, glats[j])
			lons = append(lons, glons[i])
		}
	}
	q := url.Values{}
	q.Set("hourly", "temperature_2m,relative_humidity_2m,precipitation,wind_speed_10m,wind_direction_10m")
	q.Set("wind_speed_unit", "ms")
	q.Set("past_hours", fmt.Sprint(p.HorasPassado))
	q.Set("forecast_hours", fmt.Sprint(p.HorasPrevisao))
	pts, err := o.consultar(ctx, lats, lons, q)
	if err != nil {
		return nil, err
	}
	g, err := montarGrade(pts, glats, glons, o.Now())
	if err != nil {
		return nil, err
	}
	g.Fonte = o.Prov.Fonte()
	return g, nil
}

// Fonte e a atribuicao do provedor, para o manifest.
func (o *OpenMeteo) Fonte() string { return o.Prov.Fonte() }

// montarGrade converte os pontos da Open-Meteo na Grade (U/V a partir de
// velocidade e direcao meteorologica).
func montarGrade(pts []omPonto, glats, glons []float64, now time.Time) (*Grade, error) {
	if len(pts) == 0 || len(pts[0].Hourly.Time) == 0 {
		return nil, errors.New("open-meteo sem dados horarios")
	}
	nt := len(pts[0].Hourly.Time)
	g := &Grade{
		NX: len(glons), NY: len(glats), Lats: glats, Lons: glons,
		BBox:      [4]float64{glats[0], glons[0], glats[len(glats)-1], glons[len(glons)-1]},
		Variaveis: map[string][][]*float32{},
		Unidades: map[string]string{VarTemperatura: "°C", VarUmidade: "%", VarChuva: "mm/h",
			VarVento: "km/h", VarU: "m/s", VarV: "m/s"},
		AtualizadoEm: now, Fonte: "Open-Meteo (CC BY 4.0)",
	}
	for _, t := range pts[0].Hourly.Time {
		g.Tempos = append(g.Tempos, time.Unix(t, 0).UTC())
	}
	for _, v := range []string{VarTemperatura, VarUmidade, VarChuva, VarVento, VarU, VarV} {
		m := make([][]*float32, nt)
		for k := range m {
			m[k] = make([]*float32, len(pts))
		}
		g.Variaveis[v] = m
	}
	for idx, pt := range pts {
		h := pt.Hourly
		for k := 0; k < nt; k++ {
			g.Variaveis[VarTemperatura][k][idx] = f32(at(h.T, k), 1)
			g.Variaveis[VarUmidade][k][idx] = f32(at(h.RH, k), 0)
			g.Variaveis[VarChuva][k][idx] = f32(at(h.P, k), 1)
			ws, wd := at(h.WS, k), at(h.WD, k)
			if ws != nil {
				kmh := *ws * 3.6
				g.Variaveis[VarVento][k][idx] = f32(&kmh, 0)
			}
			if ws != nil && wd != nil {
				u, v := VentoUV(*ws, *wd)
				g.Variaveis[VarU][k][idx] = f32(&u, 1)
				g.Variaveis[VarV][k][idx] = f32(&v, 1)
			}
		}
	}
	g.IndiceAgora = IndiceAgora(g.Tempos, now)
	return g, nil
}

// VentoUV converte velocidade e direcao meteorologica (de onde o vento vem,
// graus a partir do norte) em componentes u (leste) e v (norte).
func VentoUV(vel, dirGraus float64) (u, v float64) {
	r := dirGraus * math.Pi / 180
	return -vel * math.Sin(r), -vel * math.Cos(r)
}

func at(s []*float64, i int) *float64 {
	if i < len(s) {
		return s[i]
	}
	return nil
}

func f32(v *float64, casas int) *float32 {
	if v == nil || math.IsNaN(*v) {
		return nil
	}
	r := float32(arred(*v, casas))
	return &r
}

func arred(v float64, casas int) float64 {
	m := math.Pow(10, float64(casas))
	return math.Round(v*m) / m
}
