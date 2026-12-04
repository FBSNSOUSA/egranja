package iacampo

import (
	"math"
	"sort"
	"time"
)

// Calculos puros da IA de campo (testados sem banco).

// ParPeso e uma comparacao estimativa x balanca do mesmo lote.
type ParPeso struct {
	Quando  time.Time `json:"quando"`
	BrutoG  float64   `json:"estimado_bruto_g"` // estimativa sem calibracao
	RealG   float64   `json:"real_g"`
	Origem  string    `json:"origem"` // pesagem | rotulo
	Captura string    `json:"captura_id"`
}

// Calibracao e o ajuste do lote e a precisao medida.
type Calibracao struct {
	// Fator multiplica a estimativa bruta (alometria global) para este lote.
	Fator  float64 `json:"fator"`
	NPares int     `json:"n_pares"`
	// MAPEPct e o erro percentual medio absoluto FORA DA AMOSTRA: cada par e
	// estimado so com a calibracao dos pares anteriores. nil com < 2 pares.
	MAPEPct *float64 `json:"mape_pct"`
	// MAPEBrutoPct e o erro sem calibracao (referencia).
	MAPEBrutoPct *float64 `json:"mape_bruto_pct"`
}

// Limites do fator de calibracao (evita que um par absurdo estrague o lote).
const (
	fatorMin = 0.5
	fatorMax = 2.0
)

func mediana(v []float64) float64 {
	if len(v) == 0 {
		return math.NaN()
	}
	s := append([]float64(nil), v...)
	sort.Float64s(s)
	n := len(s)
	if n%2 == 1 {
		return s[n/2]
	}
	return (s[n/2-1] + s[n/2]) / 2
}

func limitar(v, lo, hi float64) float64 { return math.Max(lo, math.Min(hi, v)) }

func fatorDe(pares []ParPeso) float64 {
	var r []float64
	for _, p := range pares {
		if p.BrutoG > 0 && p.RealG > 0 {
			r = append(r, p.RealG/p.BrutoG)
		}
	}
	if len(r) == 0 {
		return 1
	}
	return limitar(mediana(r), fatorMin, fatorMax)
}

func arred(v float64, casas int) float64 {
	p := math.Pow(10, float64(casas))
	return math.Round(v*p) / p
}

// Calibrar calcula o fator do lote (mediana de real/estimado) e o MAPE
// medido fora da amostra, em ordem cronologica.
func Calibrar(pares []ParPeso) Calibracao {
	ps := make([]ParPeso, 0, len(pares))
	for _, p := range pares {
		if p.BrutoG > 0 && p.RealG > 0 {
			ps = append(ps, p)
		}
	}
	sort.SliceStable(ps, func(i, j int) bool { return ps[i].Quando.Before(ps[j].Quando) })
	c := Calibracao{Fator: arred(fatorDe(ps), 4), NPares: len(ps)}
	if len(ps) == 0 {
		return c
	}
	var somaBruto float64
	for _, p := range ps {
		somaBruto += math.Abs(p.BrutoG-p.RealG) / p.RealG
	}
	mb := arred(somaBruto/float64(len(ps))*100, 2)
	c.MAPEBrutoPct = &mb
	if len(ps) < 2 {
		return c
	}
	var soma float64
	for i := 1; i < len(ps); i++ {
		est := ps[i].BrutoG * fatorDe(ps[:i])
		soma += math.Abs(est-ps[i].RealG) / ps[i].RealG
	}
	m := arred(soma/float64(len(ps)-1)*100, 2)
	c.MAPEPct = &m
	return c
}

// ParCama e o escore estimado contra o rotulo humano.
type ParCama struct {
	Estimado float64
	Rotulo   float64
}

// ConcordanciaCama devolve o erro medio absoluto e a % de classes que
// concordam com tolerancia de +-1 ponto (escala 0-4).
func ConcordanciaCama(pares []ParCama) (mae, concordanciaPct *float64) {
	if len(pares) == 0 {
		return nil, nil
	}
	var soma float64
	ok := 0
	for _, p := range pares {
		d := math.Abs(p.Estimado - p.Rotulo)
		soma += d
		if math.Abs(math.Round(p.Estimado)-math.Round(p.Rotulo)) <= 1 {
			ok++
		}
	}
	m := arred(soma/float64(len(pares)), 2)
	c := arred(float64(ok)/float64(len(pares))*100, 1)
	return &m, &c
}

// Ponto e uma leitura do indice sonoro.
type Ponto struct {
	Em    time.Time `json:"em"`
	Valor float64   `json:"valor"`
}

// Estados da tendencia.
const (
	EstadoSemDados = "sem_dados"
	EstadoNormal   = "normal"
	EstadoAtencao  = "atencao"
)

// Limiares do alerta acustico (a validar pelo veterinario, 16-C).
const (
	ZAlerta            = 2.0  // ~p97 da linha de base, em 2 leituras seguidas
	InclinacaoAlerta   = 15.0 // pontos/dia em 48 h...
	AcimaBaseAlerta    = 10.0 // ...com o ultimo valor 10 pontos acima da base
	DesvioMinimo       = 5.0  // evita z enorme com base muito estavel
	PontosLinhaBaseMin = 4
)

// Tendencia e a serie do indice por galpao com linha de base e inclinacao.
type Tendencia struct {
	Pontos        []Ponto  `json:"pontos"`
	LinhaBase     *float64 `json:"linha_base"`
	Desvio        *float64 `json:"desvio"`
	Ultimo        *float64 `json:"ultimo"`
	ZUltimo       *float64 `json:"z_ultimo"`
	Inclinacao48h *float64 `json:"inclinacao_48h_dia"`
	Estado        string   `json:"estado"`
	Motivo        string   `json:"motivo,omitempty"`
}

// CalcularTendencia compara as leituras recentes (ultimas 48 h) com a linha
// de base do proprio galpao (leituras anteriores): mediana e MAD.
func CalcularTendencia(pontos []Ponto) Tendencia {
	ps := append([]Ponto(nil), pontos...)
	sort.SliceStable(ps, func(i, j int) bool { return ps[i].Em.Before(ps[j].Em) })
	t := Tendencia{Pontos: ps, Estado: EstadoSemDados}
	if len(ps) == 0 {
		return t
	}
	ult := ps[len(ps)-1]
	u := ult.Valor
	t.Ultimo = &u
	t.Estado = EstadoNormal
	corte := ult.Em.Add(-48 * time.Hour)

	var base, recentes []Ponto
	for _, p := range ps {
		if p.Em.Before(corte) {
			base = append(base, p)
		} else {
			recentes = append(recentes, p)
		}
	}
	if len(recentes) >= 2 {
		if incl, ok := inclinacaoPorDia(recentes); ok {
			i := arred(incl, 2)
			t.Inclinacao48h = &i
		}
	}
	if len(base) < PontosLinhaBaseMin {
		return t
	}
	vals := make([]float64, len(base))
	for i, p := range base {
		vals[i] = p.Valor
	}
	med := mediana(vals)
	desv := make([]float64, len(vals))
	for i, v := range vals {
		desv[i] = math.Abs(v - med)
	}
	sd := math.Max(1.4826*mediana(desv), DesvioMinimo)
	b, d := arred(med, 2), arred(sd, 2)
	t.LinhaBase, t.Desvio = &b, &d
	z := func(v float64) float64 { return (v - med) / sd }
	zu := arred(z(u), 2)
	t.ZUltimo = &zu

	if len(recentes) >= 2 && z(recentes[len(recentes)-1].Valor) >= ZAlerta && z(recentes[len(recentes)-2].Valor) >= ZAlerta {
		t.Estado, t.Motivo = EstadoAtencao, "duas leituras seguidas bem acima da linha de base do galpao"
	} else if t.Inclinacao48h != nil && *t.Inclinacao48h >= InclinacaoAlerta && u-med >= AcimaBaseAlerta {
		t.Estado, t.Motivo = EstadoAtencao, "subida rapida nas ultimas 48 h"
	}
	return t
}

// inclinacaoPorDia e a regressao linear simples (pontos/dia).
func inclinacaoPorDia(ps []Ponto) (float64, bool) {
	t0 := ps[0].Em
	var sx, sy, sxx, sxy float64
	n := float64(len(ps))
	for _, p := range ps {
		x := p.Em.Sub(t0).Hours() / 24
		sx += x
		sy += p.Valor
		sxx += x * x
		sxy += x * p.Valor
	}
	den := n*sxx - sx*sx
	if den == 0 {
		return 0, false
	}
	return (n*sxy - sx*sy) / den, true
}
