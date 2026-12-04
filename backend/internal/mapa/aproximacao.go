package mapa

import (
	"context"
	"errors"
	"fmt"
	"math"
	"net/url"
	"time"
)

// RaioTerraKm e o raio medio da Terra.
const RaioTerraKm = 6371.0

// ConfigAproximacao sao os limiares do alerta (D50: chuva em 50 km / 90 min,
// calor em 24 h). Valores a validar pelo Zootecnista e pelo Veterinario.
type ConfigAproximacao struct {
	RaioKm      float64       // raio monitorado ao redor da granja
	JanelaChuva time.Duration // antecedencia maxima do alerta de chuva
	LimiarMMh   float64       // chuva moderada (dispara)
	ForteMMh    float64       // chuva forte (severidade alta)
	JanelaCalor time.Duration
	LimiarITU   float64 // alerta de calor
	CriticoITU  float64 // calor critico
}

// ConfigPadrao devolve os limiares padrao.
func ConfigPadrao() ConfigAproximacao {
	return ConfigAproximacao{
		RaioKm: 50, JanelaChuva: 90 * time.Minute, LimiarMMh: 5, ForteMMh: 20,
		JanelaCalor: 24 * time.Hour, LimiarITU: 78, CriticoITU: 84,
	}
}

// AmostraChuva e a serie de chuva (mm/h) prevista num ponto do anel ao redor
// da granja. DistKm = 0 e o proprio ponto da granja.
type AmostraChuva struct {
	DistKm  float64
	Azimute float64 // graus a partir do norte, sentido horario
	MMh     []*float64
}

// AlertaChuva e o resultado da avaliacao de aproximacao de chuva.
type AlertaChuva struct {
	DistKm         float64
	Azimute        float64
	ETA            time.Duration
	IntensidadeMMh float64
	Forte          bool
	JaChovendo     bool
}

// AvaliarChuva decide se ha chuva se aproximando da granja.
//
// tempos sao os instantes da serie (comuns a todas as amostras). Considera
// so os instantes entre now e now+JanelaChuva. Dispara se: (a) a previsao
// no ponto da granja passa do limiar dentro da janela; ou (b) ha chuva acima
// do limiar dentro do raio e a distancia da celula mais proxima diminui com o
// tempo, com chegada estimada (distancia / velocidade) dentro da janela.
func AvaliarChuva(tempos []time.Time, amostras []AmostraChuva, now time.Time, cfg ConfigAproximacao) *AlertaChuva {
	type passo struct {
		eta  time.Duration
		dist float64
		az   float64
		ok   bool
	}
	var passos []passo
	var maxMMh float64
	etaCentro := time.Duration(-1)
	for k, t := range tempos {
		eta := t.Sub(now)
		if eta < -15*time.Minute || eta > cfg.JanelaChuva {
			continue
		}
		if eta < 0 {
			eta = 0
		}
		p := passo{eta: eta, dist: math.Inf(1)}
		for _, a := range amostras {
			if a.DistKm > cfg.RaioKm || k >= len(a.MMh) || a.MMh[k] == nil || *a.MMh[k] < cfg.LimiarMMh {
				continue
			}
			v := *a.MMh[k]
			if v > maxMMh {
				maxMMh = v
			}
			if a.DistKm == 0 && etaCentro < 0 {
				etaCentro = eta
			}
			if a.DistKm < p.dist {
				p.dist, p.az, p.ok = a.DistKm, a.Azimute, true
			}
		}
		passos = append(passos, p)
	}
	var primeiro, ultimo = -1, -1
	for i, p := range passos {
		if p.ok {
			if primeiro < 0 {
				primeiro = i
			}
			ultimo = i
		}
	}
	if primeiro < 0 {
		return nil
	}
	ref := passos[primeiro]
	al := &AlertaChuva{DistKm: ref.dist, Azimute: ref.az, IntensidadeMMh: maxMMh, Forte: maxMMh >= cfg.ForteMMh}
	if etaCentro >= 0 {
		al.ETA = etaCentro
		al.JaChovendo = ref.dist == 0 && ref.eta == 0
		if al.JaChovendo {
			// Distancia/direcao da chuva mais proxima fora do ponto, se houver.
			al.Azimute = 0
		}
		return al
	}
	if ultimo == primeiro {
		return nil // um unico instante com chuva: sem tendencia, sem alerta
	}
	fim := passos[ultimo]
	aprox := ref.dist - fim.dist
	dt := fim.eta - ref.eta
	if aprox <= 0 || dt <= 0 {
		return nil // a chuva nao se aproxima
	}
	velKmMin := aprox / dt.Minutes()
	eta := fim.eta + time.Duration(fim.dist/velKmMin*float64(time.Minute))
	if eta > cfg.JanelaChuva {
		return nil
	}
	al.ETA = eta.Round(time.Minute)
	return al
}

// HoraCalor e a previsao horaria no ponto da granja.
type HoraCalor struct {
	T    time.Time
	Temp *float64
	UR   *float64
}

// AlertaCalor e o resultado da avaliacao de calor.
type AlertaCalor struct {
	Inicio  time.Time
	Fim     time.Time
	Pico    time.Time
	ITUMax  float64
	TempMax float64
	Critico bool
}

// ITU e o indice de temperatura e umidade (Thom): T em grau C, UR em %.
func ITU(t, ur float64) float64 {
	return 0.8*t + (ur/100)*(t-14.4) + 46.4
}

// AvaliarCalor procura horas com ITU >= limiar entre now e now+JanelaCalor.
func AvaliarCalor(horas []HoraCalor, now time.Time, cfg ConfigAproximacao) *AlertaCalor {
	var al *AlertaCalor
	for _, h := range horas {
		if h.Temp == nil || h.UR == nil || h.T.Before(now.Truncate(time.Hour)) || h.T.Sub(now) > cfg.JanelaCalor {
			continue
		}
		itu := ITU(*h.Temp, *h.UR)
		if itu < cfg.LimiarITU {
			continue
		}
		if al == nil {
			al = &AlertaCalor{Inicio: h.T}
		}
		al.Fim = h.T.Add(time.Hour)
		if itu > al.ITUMax {
			al.ITUMax, al.Pico = itu, h.T
		}
		if *h.Temp > al.TempMax {
			al.TempMax = *h.Temp
		}
	}
	if al != nil {
		al.ITUMax = arred(al.ITUMax, 1)
		al.Critico = al.ITUMax >= cfg.CriticoITU
	}
	return al
}

// Destino devolve o ponto a distKm do ponto de partida no azimute (graus).
func Destino(lat, lon, distKm, azimute float64) (float64, float64) {
	d := distKm / RaioTerraKm
	b := azimute * math.Pi / 180
	p1, l1 := lat*math.Pi/180, lon*math.Pi/180
	p2 := math.Asin(math.Sin(p1)*math.Cos(d) + math.Cos(p1)*math.Sin(d)*math.Cos(b))
	l2 := l1 + math.Atan2(math.Sin(b)*math.Sin(d)*math.Cos(p1), math.Cos(d)-math.Sin(p1)*math.Sin(p2))
	return p2 * 180 / math.Pi, l2 * 180 / math.Pi
}

// DistanciaKm e a distancia haversine entre dois pontos.
func DistanciaKm(lat1, lon1, lat2, lon2 float64) float64 {
	p1, p2 := lat1*math.Pi/180, lat2*math.Pi/180
	dp, dl := p2-p1, (lon2-lon1)*math.Pi/180
	a := math.Sin(dp/2)*math.Sin(dp/2) + math.Cos(p1)*math.Cos(p2)*math.Sin(dl/2)*math.Sin(dl/2)
	return 2 * RaioTerraKm * math.Asin(math.Sqrt(a))
}

// Cardinal devolve o ponto cardeal em pt-BR (8 direcoes).
func Cardinal(az float64) string {
	nomes := []string{"norte", "nordeste", "leste", "sudeste", "sul", "sudoeste", "oeste", "noroeste"}
	i := int(math.Mod(math.Round(math.Mod(az+360, 360)/45), 8))
	return nomes[i]
}

// DadosAproximacao sao as entradas do alerta de uma granja.
type DadosAproximacao struct {
	Tempos   []time.Time
	Amostras []AmostraChuva
	Horas    []HoraCalor
}

// FonteAproximacao fornece os dados do alerta (Open-Meteo; mock nos testes).
type FonteAproximacao interface {
	DadosAproximacao(ctx context.Context, lat, lon, raioKm float64) (*DadosAproximacao, error)
}

// AzimutesAnel sao as direcoes amostradas ao redor da granja.
var AzimutesAnel = []float64{0, 45, 90, 135, 180, 225, 270, 315}

// DadosAproximacao consulta a chuva de 15 em 15 min num anel (metade do raio
// e raio inteiro, 8 direcoes, mais o ponto da granja) e a previsao horaria
// de temperatura e umidade no ponto da granja.
func (o *OpenMeteo) DadosAproximacao(ctx context.Context, lat, lon, raioKm float64) (*DadosAproximacao, error) {
	if raioKm <= 0 {
		return nil, errors.New("raio invalido")
	}
	type ponto struct{ lat, lon, dist, az float64 }
	pts := []ponto{{lat, lon, 0, 0}}
	for _, d := range []float64{raioKm / 2, raioKm} {
		for _, az := range AzimutesAnel {
			la, lo := Destino(lat, lon, d, az)
			pts = append(pts, ponto{la, lo, d, az})
		}
	}
	lats, lons := make([]float64, len(pts)), make([]float64, len(pts))
	for i, p := range pts {
		lats[i], lons[i] = p.lat, p.lon
	}
	q := url.Values{}
	q.Set("minutely_15", "precipitation")
	q.Set("forecast_minutely_15", "8")
	q.Set("past_minutely_15", "1")
	q.Set("hourly", "temperature_2m,relative_humidity_2m")
	q.Set("forecast_hours", "25")
	res, err := o.consultar(ctx, lats, lons, q)
	if err != nil {
		return nil, err
	}
	out := &DadosAproximacao{}
	for _, t := range res[0].Minutely15.Time {
		out.Tempos = append(out.Tempos, time.Unix(t, 0).UTC())
	}
	for i, r := range res {
		mmh := make([]*float64, len(r.Minutely15.P))
		for k, v := range r.Minutely15.P {
			if v != nil {
				x := *v * 4 // mm em 15 min -> mm/h
				mmh[k] = &x
			}
		}
		out.Amostras = append(out.Amostras, AmostraChuva{DistKm: pts[i].dist, Azimute: pts[i].az, MMh: mmh})
	}
	h := res[0].Hourly
	for k, t := range h.Time {
		out.Horas = append(out.Horas, HoraCalor{T: time.Unix(t, 0).UTC(), Temp: at(h.T, k), UR: at(h.RH, k)})
	}
	if len(out.Tempos) == 0 && len(out.Horas) == 0 {
		return nil, fmt.Errorf("open-meteo sem dados para a aproximacao")
	}
	return out, nil
}
