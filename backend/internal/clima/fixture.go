package clima

import (
	"context"
	"encoding/json"
	"hash/fnv"
	"math"
	"net/url"
	"strconv"
	"strings"
	"time"
)

// Fixture e o provedor deterministico para dev/E2E (CLIMA_PROVEDOR=fixture):
// nao usa rede e devolve, para qualquer coordenada, o mesmo JSON no formato da
// Open-Meteo (horario, diario e minutely_15). Os valores sao funcao apenas da
// coordenada (celula de 0,1 grau) e do instante, entao sao estaveis entre
// chamadas e plausiveis (ciclo diario, chuva de fim de tarde em ~1/3 dos dias).
// Nunca gera valores que disparem alertas meteorologicos.
type Fixture struct {
	Now func() time.Time
}

// NovoFixture cria o fixture; now nil usa o relogio real.
func NovoFixture(now func() time.Time) *Fixture {
	if now == nil {
		now = time.Now
	}
	return &Fixture{Now: now}
}

func (f *Fixture) Nome() string  { return ProvedorFixture }
func (f *Fixture) Fonte() string { return FonteFixture }

// America/Sao_Paulo sem horario de verao (extinto em 2019).
const deslocamentoLocal = -3 * time.Hour

func hash(partes ...int64) uint64 {
	h := fnv.New64a()
	for _, p := range partes {
		var b [8]byte
		for i := 0; i < 8; i++ {
			b[i] = byte(p >> (8 * i))
		}
		_, _ = h.Write(b[:])
	}
	return h.Sum64()
}

type celulaFixture struct{ lat, lon float64 }

func (c celulaFixture) chave() (int64, int64) {
	return int64(math.Round(c.lat * 10)), int64(math.Round(c.lon * 10))
}

// obs sao as variaveis de um instante.
type obs struct {
	temp, umidade, chuva, vento, direcao float64
	probChuva                            float64
}

func arred(v float64, casas int) float64 {
	m := math.Pow(10, float64(casas))
	return math.Round(v*m) / m
}

func limita(v, lo, hi float64) float64 { return math.Max(lo, math.Min(hi, v)) }

// valores calcula as variaveis no instante t (UTC) para a celula.
func (c celulaFixture) valores(t time.Time) obs {
	la := c.lat
	cl, co := c.chave()
	local := t.Add(deslocamentoLocal)
	dia := local.Unix() / 86400
	hora := float64(local.Hour()) + float64(local.Minute())/60

	base := limita(27-(math.Abs(la)-10)*0.2, 20, 27)
	hd := hash(cl, co, dia)
	offDia := float64(hd%16)/10 - 0.75 // -0.75..+0.75
	temp := base + offDia + 3*math.Sin(2*math.Pi*(hora-9)/24)

	// chuva de fim de tarde em ~1/3 dos dias, 3 horas, perfil em sino.
	var chuva, prob float64 = 0, 5
	if hd%3 == 0 {
		inicio := 13 + float64((hd/3)%5)
		intens := 1 + float64((hd/15)%4)*0.8 // 1.0..3.4 mm/h
		perfil := []float64{0.5, 1, 0.5}
		if k := int(math.Floor(hora - inicio)); k >= 0 && k < len(perfil) {
			chuva = arred(intens*perfil[k], 1)
			temp -= 1.5
		}
		if hora >= inicio-2 && hora < inicio+4 {
			prob = 70
		}
	}
	umid := limita(70-2.5*(temp-24), 35, 95)
	if chuva > 0 {
		umid = limita(umid+15, 35, 98)
	}
	ritmo := 8 + 5*math.Sin(2*math.Pi*(hora-6)/24) + float64(hd%7)
	dir := math.Mod(90+40*math.Sin(2*math.Pi*float64(t.Unix())/(36*3600))+float64(hd%40), 360)
	return obs{
		temp: arred(temp, 1), umidade: math.Round(umid), chuva: chuva,
		vento: arred(math.Max(ritmo, 1), 1), direcao: math.Round(dir), probChuva: prob,
	}
}

func lista(s string) []string {
	var out []string
	for _, p := range strings.Split(s, ",") {
		if p = strings.TrimSpace(p); p != "" {
			out = append(out, p)
		}
	}
	return out
}

func inteiro(q url.Values, k string, padrao int) int {
	if v, err := strconv.Atoi(q.Get(k)); err == nil && v >= 0 {
		return v
	}
	return padrao
}

func parseCoords(q url.Values) ([]celulaFixture, error) {
	lats, lons := lista(q.Get("latitude")), lista(q.Get("longitude"))
	if len(lats) == 0 || len(lats) != len(lons) {
		return nil, errCoordenadas
	}
	out := make([]celulaFixture, len(lats))
	for i := range lats {
		la, e1 := strconv.ParseFloat(lats[i], 64)
		lo, e2 := strconv.ParseFloat(lons[i], 64)
		if e1 != nil || e2 != nil {
			return nil, errCoordenadas
		}
		out[i] = celulaFixture{la, lo}
	}
	return out, nil
}

type erroFixture string

func (e erroFixture) Error() string { return string(e) }

const errCoordenadas = erroFixture("fixture: latitude/longitude invalidas")

// Consultar monta a resposta no formato da Open-Meteo para os parametros pedidos.
func (f *Fixture) Consultar(_ context.Context, q url.Values) ([]byte, error) {
	cels, err := parseCoords(q)
	if err != nil {
		return nil, err
	}
	agora := f.Now().UTC()
	unix := q.Get("timeformat") == "unixtime"
	fmtHora := func(t time.Time) interface{} {
		if unix {
			return t.Unix()
		}
		return t.Add(deslocamentoLocal).Format("2006-01-02T15:04")
	}

	// Eixo horario.
	var horas []time.Time
	if q.Has("past_hours") || q.Has("forecast_hours") {
		ini := agora.Truncate(time.Hour).Add(-time.Duration(inteiro(q, "past_hours", 0)) * time.Hour)
		n := inteiro(q, "past_hours", 0) + inteiro(q, "forecast_hours", 0)
		for i := 0; i < n; i++ {
			horas = append(horas, ini.Add(time.Duration(i)*time.Hour))
		}
	} else {
		horas = f.diasLocais(agora, inteiro(q, "forecast_days", 7), 24)
	}

	vento := func(kmh float64) float64 {
		if q.Get("wind_speed_unit") == "ms" {
			return arred(kmh/3.6, 2)
		}
		return kmh
	}

	respostas := make([]map[string]interface{}, len(cels))
	for i, c := range cels {
		r := map[string]interface{}{"latitude": c.lat, "longitude": c.lon, "utc_offset_seconds": 0}

		if vars := lista(q.Get("hourly")); len(vars) > 0 {
			h := map[string]interface{}{}
			tempos := make([]interface{}, len(horas))
			cols := map[string][]float64{}
			for k, t := range horas {
				tempos[k] = fmtHora(t)
				o := c.valores(t)
				for _, v := range vars {
					switch v {
					case "temperature_2m":
						cols[v] = append(cols[v], o.temp)
					case "relative_humidity_2m":
						cols[v] = append(cols[v], o.umidade)
					case "precipitation_probability":
						cols[v] = append(cols[v], o.probChuva)
					case "precipitation":
						cols[v] = append(cols[v], o.chuva)
					case "wind_speed_10m":
						cols[v] = append(cols[v], vento(o.vento))
					case "wind_direction_10m":
						cols[v] = append(cols[v], o.direcao)
					}
				}
			}
			h["time"] = tempos
			for v, c := range cols {
				h[v] = c
			}
			r["hourly"] = h
		}

		if vars := lista(q.Get("daily")); len(vars) > 0 {
			dias := f.diasLocais(agora, inteiro(q, "forecast_days", 7), 1)
			d := map[string]interface{}{}
			tempos := make([]string, len(dias))
			cols := map[string][]float64{}
			for k, ini := range dias {
				tempos[k] = ini.Add(deslocamentoLocal).Format("2006-01-02")
				tmax, tmin, soma, vmax := -100.0, 100.0, 0.0, 0.0
				for hh := 0; hh < 24; hh++ {
					o := c.valores(ini.Add(time.Duration(hh) * time.Hour))
					tmax, tmin = math.Max(tmax, o.temp), math.Min(tmin, o.temp)
					soma += o.chuva
					vmax = math.Max(vmax, o.vento)
				}
				for _, v := range vars {
					switch v {
					case "temperature_2m_max":
						cols[v] = append(cols[v], tmax)
					case "temperature_2m_min":
						cols[v] = append(cols[v], tmin)
					case "precipitation_sum":
						cols[v] = append(cols[v], arred(soma, 1))
					case "wind_speed_10m_max":
						cols[v] = append(cols[v], vmax)
					}
				}
			}
			d["time"] = tempos
			for v, c := range cols {
				d[v] = c
			}
			r["daily"] = d
		}

		if vars := lista(q.Get("minutely_15")); len(vars) > 0 {
			ini := agora.Truncate(15 * time.Minute).Add(-time.Duration(inteiro(q, "past_minutely_15", 0)) * 15 * time.Minute)
			n := inteiro(q, "past_minutely_15", 0) + inteiro(q, "forecast_minutely_15", 0)
			m := map[string]interface{}{}
			tempos := make([]interface{}, n)
			chuva := make([]float64, n)
			for k := 0; k < n; k++ {
				tempos[k] = fmtHora(ini.Add(time.Duration(k) * 15 * time.Minute))
				// Sem chuva nos arredores: o alerta de aproximacao nao dispara em dev.
			}
			m["time"] = tempos
			for _, v := range vars {
				if v == "precipitation" {
					m[v] = chuva
				}
			}
			r["minutely_15"] = m
		}
		respostas[i] = r
	}

	if len(respostas) == 1 {
		return json.Marshal(respostas[0])
	}
	return json.Marshal(respostas)
}

// diasLocais devolve passo-a-passo (24 = horas, 1 = inicios de dia) a partir
// da meia-noite local de hoje, em UTC.
func (f *Fixture) diasLocais(agora time.Time, dias, porDia int) []time.Time {
	local := agora.Add(deslocamentoLocal)
	meiaNoite := time.Date(local.Year(), local.Month(), local.Day(), 0, 0, 0, 0, time.UTC).Add(-deslocamentoLocal)
	var out []time.Time
	if porDia == 1 {
		for d := 0; d < dias; d++ {
			out = append(out, meiaNoite.Add(time.Duration(d)*24*time.Hour))
		}
		return out
	}
	for h := 0; h < dias*24; h++ {
		out = append(out, meiaNoite.Add(time.Duration(h)*time.Hour))
	}
	return out
}
