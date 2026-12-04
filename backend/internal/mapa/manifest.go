package mapa

import (
	"fmt"
	"time"
)

// Parada e um ponto da paleta da legenda (valor na unidade da camada).
type Parada struct {
	Valor float64 `json:"valor"`
	Cor   string  `json:"cor"` // #RRGGBB
}

// Legenda descreve a paleta de uma camada. O app colore a grade com as
// mesmas paradas (fonte unica da paleta).
type Legenda struct {
	Unidade string   `json:"unidade"`
	Paradas []Parada `json:"paradas"`
}

// Frame e um instante de uma camada.
type Frame struct {
	T    time.Time `json:"t"`
	Kind string    `json:"kind"` // obs | prev
	URL  string    `json:"url,omitempty"`
}

// Camada e uma camada do mapa.
type Camada struct {
	ID         string   `json:"id"`
	Titulo     string   `json:"titulo"`
	Tipo       string   `json:"tipo"`  // tiles | grade | particulas
	Grupo      string   `json:"grupo"` // nuvens | campo | vento (uma ativa por grupo raster)
	Variavel   string   `json:"variavel,omitempty"`
	MaxZoom    int      `json:"max_zoom,omitempty"`
	Frames     []Frame  `json:"frames,omitempty"`
	Legenda    *Legenda `json:"legenda,omitempty"`
	Atribuicao string   `json:"atribuicao"`
	Nota       string   `json:"nota,omitempty"`
}

// Local e um marcador (granja ou galpao).
type Local struct {
	ID              string   `json:"id"`
	Nome            string   `json:"nome"`
	Tipo            string   `json:"tipo"` // granja | galpao
	Lat             float64  `json:"lat"`
	Lon             float64  `json:"lon"`
	OrientacaoGraus *int     `json:"orientacao_graus,omitempty"`
	ComprimentoM    *float64 `json:"comprimento_m,omitempty"`
	LarguraM        *float64 `json:"largura_m,omitempty"`
}

// Manifest e a descricao completa do mapa de uma granja.
type Manifest struct {
	GeradoEm   time.Time `json:"gerado_em"`
	Qualidade  Qualidade `json:"qualidade"`
	Granja     Local     `json:"granja"`
	Galpoes    []Local   `json:"galpoes"`
	Base       Camada    `json:"base"`
	Camadas    []Camada  `json:"camadas"`
	GradeURL   string    `json:"grade_url"`
	Animar     bool      `json:"animar"`
	Particulas bool      `json:"particulas"`
	MaxFrames  int       `json:"max_frames_animacao"`
	RaioAlerta float64   `json:"raio_alerta_km"`
	Atribuicao string    `json:"atribuicao"`
}

// Paletas (seguras para daltonismo: chuva em azul-roxo, temperatura divergente).
var (
	LegendaChuva = Legenda{Unidade: "mm/h", Paradas: []Parada{
		{0.2, "#A6D8FF"}, {1, "#4FA3F7"}, {5, "#1E5BD8"}, {10, "#6A3FD1"}, {20, "#B02BC4"}, {50, "#FF3FA0"}}}
	LegendaTemperatura = Legenda{Unidade: "°C", Paradas: []Parada{
		{0, "#313695"}, {10, "#4575B4"}, {18, "#91BFDB"}, {24, "#FFFFBF"}, {28, "#FEE090"},
		{32, "#FC8D59"}, {36, "#D73027"}, {40, "#A50026"}}}
	LegendaUmidade = Legenda{Unidade: "%", Paradas: []Parada{
		{20, "#8C510A"}, {40, "#D8B365"}, {60, "#F6E8C3"}, {75, "#C7EAE5"}, {90, "#5AB4AC"}, {100, "#01665E"}}}
	LegendaVento = Legenda{Unidade: "km/h", Paradas: []Parada{
		{0, "#E0F3F8"}, {10, "#ABD9E9"}, {20, "#74ADD1"}, {40, "#FDAE61"}, {60, "#F46D43"}, {80, "#D73027"}}}
)

// Caminhos (relativos a /api/v1) servidos pelo proxy.
const (
	RotaTileBase   = "/clima/mapa/tiles/base/{z}/{x}/{y}"
	rotaNuvensFmt  = "/clima/mapa/nuvens/%s/%s/{z}/{x}/{y}"
	rotaGradeFmt   = "/granjas/%s/clima/mapa/grade?qualidade=%s"
	AtribuicaoBase = "© OpenStreetMap contributors"
	AtribuicaoGIBS = "NASA GIBS / NOAA GOES-East"
	AtribuicaoOM   = "Open-Meteo (CC BY 4.0)"
)

// MontarManifest monta o manifest (puro: sem rede nem banco).
func MontarManifest(now time.Time, q Qualidade, granja Local, galpoes []Local, intervaloGIBS, latenciaGIBS time.Duration, maxBase int, raioKm float64) Manifest {
	p := PerfilDe(q, intervaloGIBS, maxBase)
	frames := FramesGIBS(now, latenciaGIBS, intervaloGIBS, p.PassoNuvens, p.FramesNuvens)
	nuvens := func(id, sub, titulo, nota string) Camada {
		c := Camada{ID: id, Titulo: titulo, Tipo: "tiles", Grupo: "nuvens", MaxZoom: p.MaxZoomNuvens,
			Atribuicao: AtribuicaoGIBS, Nota: nota}
		for _, t := range frames {
			c.Frames = append(c.Frames, Frame{T: t, Kind: "obs",
				URL: fmt.Sprintf(rotaNuvensFmt, sub, t.UTC().Format(time.RFC3339))})
		}
		return c
	}
	campo := func(id, titulo, variavel string, l Legenda) Camada {
		ll := l
		return Camada{ID: id, Titulo: titulo, Tipo: "grade", Grupo: "campo", Variavel: variavel, Legenda: &ll,
			Atribuicao: AtribuicaoOM, Nota: "Modelo numerico: passado recente e previsao horaria"}
	}
	vento := LegendaVento
	if galpoes == nil {
		galpoes = []Local{}
	}
	return Manifest{
		GeradoEm: now.UTC(), Qualidade: q, Granja: granja, Galpoes: galpoes,
		Base: Camada{ID: "base", Titulo: "Mapa base", Tipo: "tiles", Grupo: "base", MaxZoom: p.MaxZoomBase,
			Frames: []Frame{{T: now.UTC(), Kind: "obs", URL: RotaTileBase}}, Atribuicao: AtribuicaoBase},
		Camadas: []Camada{
			nuvens("nuvens_geocolor", "geocolor", "Nuvens (cor real)", "Satelite GOES-East; a noite mostra luzes e nuvens em IR"),
			nuvens("nuvens_ir", "ir", "Nuvens (infravermelho)", "Topo de nuvem frio = mais claro; util dia e noite"),
			campo("chuva", "Chuva", VarChuva, LegendaChuva),
			campo("temperatura", "Temperatura", VarTemperatura, LegendaTemperatura),
			campo("umidade", "Umidade", VarUmidade, LegendaUmidade),
			{ID: "vento", Titulo: "Vento", Tipo: "particulas", Grupo: "vento", Variavel: VarVento, Legenda: &vento,
				Atribuicao: AtribuicaoOM},
		},
		GradeURL: fmt.Sprintf(rotaGradeFmt, granja.ID, q), Animar: p.Animar, Particulas: p.Particulas,
		MaxFrames: p.MaxFramesAnimar, RaioAlerta: raioKm,
		Atribuicao: AtribuicaoBase + " · " + AtribuicaoGIBS + " · " + AtribuicaoOM,
	}
}
