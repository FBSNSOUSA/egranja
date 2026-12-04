// Package benchmark guarda as curvas de referencia das linhagens e as tabelas
// zootecnicas da especificacao (secoes 5.2 a 5.6).
//
// D23: as curvas sao semanais (dias 0, 7, ..., 49) e o valor de um dia
// intermediario e interpolado de forma geometrica (log-linear), porque o
// crescimento na fase inicial e convexo e a corda linear superestima o padrao
// (DOM-008). Ainda nao ha tabelas por sexo: a curva "mista" vale para machos,
// femeas e mistos, com o rotulo "curva mista" (DOM-007). A fonte esta marcada
// como "a validar" ate a conferencia com os manuais oficiais.
package benchmark

import (
	"math"
	"sort"
	"strings"
)

// BenchmarkEntry representa uma entrada de benchmark para um dia especifico.
type BenchmarkEntry struct {
	Dia          int
	PesoG        float64
	GPDG         float64
	ConsumoAcumG float64
	CA           float64
}

// Curva descreve uma curva de referencia de linhagem.
type Curva struct {
	Linhagem string
	Sexo     string // "misto" enquanto nao houver tabelas por sexo (D23)
	Rotulo   string
	Fonte    string
	Status   string // "a validar"
	Pontos   []BenchmarkEntry
}

// StatusAValidar marca as tabelas ainda nao conferidas com o manual oficial.
const StatusAValidar = "a validar"

// DiaMaximo e o ultimo dia para o qual o padrao e estimado (extrapolacao
// linear curta apos o dia 49, so para lotes que passam da idade de abate).
const DiaMaximo = 56

// Cobb500 contem os dados de referencia da linhagem Cobb 500 (Misto - 2022).
// Fonte: Cobb 500 Performance & Nutrition Supplement 2022
var Cobb500 = []BenchmarkEntry{
	{Dia: 0, PesoG: 42, GPDG: 0, ConsumoAcumG: 0, CA: 0},
	{Dia: 7, PesoG: 202, GPDG: 22.9, ConsumoAcumG: 180, CA: 0.891},
	{Dia: 14, PesoG: 570, GPDG: 37.7, ConsumoAcumG: 588, CA: 1.029},
	{Dia: 21, PesoG: 1116, GPDG: 51.1, ConsumoAcumG: 1320, CA: 1.182},
	{Dia: 28, PesoG: 1656, GPDG: 57.6, ConsumoAcumG: 2359, CA: 1.322},
	{Dia: 35, PesoG: 2348, GPDG: 65.9, ConsumoAcumG: 3448, CA: 1.469},
	{Dia: 42, PesoG: 2857, GPDG: 67.0, ConsumoAcumG: 4430, CA: 1.550},
	{Dia: 49, PesoG: 3414, GPDG: 68.8, ConsumoAcumG: 5600, CA: 1.640},
}

// Ross308 contem os dados de referencia da linhagem Ross 308 (Misto - 2022).
// Fonte: Aviagen Ross 308 Performance Objectives 2022
var Ross308 = []BenchmarkEntry{
	{Dia: 0, PesoG: 42, GPDG: 0, ConsumoAcumG: 0, CA: 0},
	{Dia: 7, PesoG: 197, GPDG: 22.1, ConsumoAcumG: 177, CA: 0.900},
	{Dia: 14, PesoG: 545, GPDG: 36.0, ConsumoAcumG: 568, CA: 1.042},
	{Dia: 21, PesoG: 1070, GPDG: 48.9, ConsumoAcumG: 1274, CA: 1.191},
	{Dia: 28, PesoG: 1728, GPDG: 60.2, ConsumoAcumG: 2292, CA: 1.326},
	{Dia: 35, PesoG: 2464, GPDG: 68.9, ConsumoAcumG: 3592, CA: 1.458},
	{Dia: 42, PesoG: 3203, GPDG: 75.3, ConsumoAcumG: 5106, CA: 1.594},
	{Dia: 49, PesoG: 3900, GPDG: 78.7, ConsumoAcumG: 6798, CA: 1.743},
}

var curvas = map[string]Curva{
	"Cobb 500": {
		Linhagem: "Cobb 500", Sexo: "misto", Rotulo: "Cobb 500 - curva mista",
		Fonte: "Cobb 500 Performance & Nutrition Supplement 2022", Status: StatusAValidar, Pontos: Cobb500,
	},
	"Ross 308": {
		Linhagem: "Ross 308", Sexo: "misto", Rotulo: "Ross 308 - curva mista",
		Fonte: "Aviagen Ross 308 Performance Objectives 2022", Status: StatusAValidar, Pontos: Ross308,
	},
}

// normalizar aceita variacoes de grafia ("cobb500", "COBB 500").
func normalizar(s string) string {
	return strings.ToLower(strings.ReplaceAll(strings.TrimSpace(s), " ", ""))
}

// GetCurva devolve a curva da linhagem (nil se nao houver referencia).
// O sexo do lote ainda nao muda a curva (D23); o parametro existe para quando
// as tabelas por sexo chegarem.
func GetCurva(linhagem, _ string) *Curva {
	n := normalizar(linhagem)
	for k, c := range curvas {
		if normalizar(k) == n {
			cc := c
			return &cc
		}
	}
	return nil
}

// GetBenchmarkData retorna os pontos semanais de uma linhagem.
func GetBenchmarkData(linhagem string) []BenchmarkEntry {
	c := GetCurva(linhagem, "")
	if c == nil {
		return nil
	}
	return c.Pontos
}

// interpolarGeometrico calcula y(dia) entre dois pontos de forma log-linear.
// Se algum extremo for zero (consumo no dia 0), usa a interpolacao linear.
func interpolarGeometrico(d0, d1 int, y0, y1 float64, dia int) float64 {
	f := float64(dia-d0) / float64(d1-d0)
	if y0 <= 0 || y1 <= 0 {
		return y0 + f*(y1-y0)
	}
	return y0 * math.Pow(y1/y0, f)
}

func valor(pontos []BenchmarkEntry, dia int, campo func(BenchmarkEntry) float64, geometrico bool) *float64 {
	if len(pontos) == 0 || dia < 0 || dia > DiaMaximo {
		return nil
	}
	for i := range pontos {
		if pontos[i].Dia == dia {
			v := campo(pontos[i])
			return &v
		}
	}
	n := len(pontos)
	if dia > pontos[n-1].Dia {
		// Extrapolacao linear curta pela inclinacao da ultima semana.
		a, b := pontos[n-2], pontos[n-1]
		inc := (campo(b) - campo(a)) / float64(b.Dia-a.Dia)
		v := campo(b) + inc*float64(dia-b.Dia)
		return &v
	}
	for i := 0; i < n-1; i++ {
		a, b := pontos[i], pontos[i+1]
		if dia > a.Dia && dia < b.Dia {
			var v float64
			if geometrico {
				v = interpolarGeometrico(a.Dia, b.Dia, campo(a), campo(b), dia)
			} else {
				f := float64(dia-a.Dia) / float64(b.Dia-a.Dia)
				v = campo(a) + f*(campo(b)-campo(a))
			}
			return &v
		}
	}
	return nil
}

// GetPesoPadrao retorna o peso padrao (g) da linhagem na idade, com
// interpolacao geometrica entre as semanas (D23). Sem arredondamento.
func GetPesoPadrao(linhagem string, dia int) *float64 {
	return valor(GetBenchmarkData(linhagem), dia, func(e BenchmarkEntry) float64 { return e.PesoG }, true)
}

// GetConsumoAcumPadrao retorna o consumo acumulado padrao (g/ave) na idade.
// Tambem geometrico, exceto na primeira semana (o dia 0 vale zero).
func GetConsumoAcumPadrao(linhagem string, dia int) *float64 {
	return valor(GetBenchmarkData(linhagem), dia, func(e BenchmarkEntry) float64 { return e.ConsumoAcumG }, true)
}

// GetCAPadrao retorna a conversao alimentar padrao na idade (linear: a CA
// varia de forma quase linear entre as semanas). Antes do dia 7 nao ha CA.
func GetCAPadrao(linhagem string, dia int) *float64 {
	if dia < 7 {
		return nil
	}
	return valor(GetBenchmarkData(linhagem), dia, func(e BenchmarkEntry) float64 { return e.CA }, false)
}

// PontoDiario e um ponto da curva diaria interpolada (para graficos).
type PontoDiario struct {
	Dia          int      `json:"dia"`
	PesoG        float64  `json:"peso_g"`
	ConsumoAcumG float64  `json:"consumo_acum_g"`
	CA           *float64 `json:"ca,omitempty"`
}

// CurvaDiaria devolve a curva dia a dia, de 0 ate ateDia (limitado a DiaMaximo).
func CurvaDiaria(linhagem string, ateDia int) []PontoDiario {
	if GetBenchmarkData(linhagem) == nil {
		return nil
	}
	if ateDia > DiaMaximo {
		ateDia = DiaMaximo
	}
	out := make([]PontoDiario, 0, ateDia+1)
	for d := 0; d <= ateDia; d++ {
		p := PontoDiario{Dia: d}
		if v := GetPesoPadrao(linhagem, d); v != nil {
			p.PesoG = math.Round(*v*10) / 10
		}
		if v := GetConsumoAcumPadrao(linhagem, d); v != nil {
			p.ConsumoAcumG = math.Round(*v*10) / 10
		}
		if v := GetCAPadrao(linhagem, d); v != nil {
			ca := math.Round(*v*1000) / 1000
			p.CA = &ca
		}
		out = append(out, p)
	}
	return out
}

// ListLinhagens retorna a lista de linhagens disponiveis, em ordem.
func ListLinhagens() []string {
	result := make([]string, 0, len(curvas))
	for k := range curvas {
		result = append(result, k)
	}
	sort.Strings(result)
	return result
}

// ── Tabelas da especificacao 5.5 e 5.6 ────────────────────────────────────

// FaixaAmbiente e a faixa ideal de temperatura e umidade de uma idade (5.5).
type FaixaAmbiente struct {
	IdadeMin, IdadeMax int
	TempMinC, TempMaxC float64
	UmidMin, UmidMax   float64
}

var faixasAmbiente = []FaixaAmbiente{
	{1, 3, 32, 33, 60, 70},
	{4, 7, 30, 31, 60, 70},
	{8, 14, 28, 29, 60, 70},
	{15, 21, 25, 27, 50, 60},
	{22, 28, 22, 24, 50, 60},
	{29, 35, 20, 22, 50, 60},
	{36, 42, 18, 21, 50, 60},
}

// FaixaAmbientePorIdade devolve a faixa ideal da tabela 5.5. O dia 0 usa a
// faixa de 1-3 dias e depois do dia 42 vale a ultima faixa. Interface para o
// alerta de sensores por idade (DOM-014, aplicado pelo dono do mqtt_service).
func FaixaAmbientePorIdade(idade int) FaixaAmbiente {
	if idade < 1 {
		return faixasAmbiente[0]
	}
	for _, f := range faixasAmbiente {
		if idade >= f.IdadeMin && idade <= f.IdadeMax {
			return f
		}
	}
	return faixasAmbiente[len(faixasAmbiente)-1]
}

// mortalidadeSemanal: limite semanal e acumulado (%) por semana (5.6).
var mortalidadeSemanal = []struct{ semanal, acumulada float64 }{
	{0.8, 0.8}, {0.5, 1.3}, {0.5, 1.8}, {0.5, 2.3}, {0.5, 2.8}, {0.5, 3.3},
}

// SemanaDeVida converte a idade em semana (dias 1-7 = semana 1). O dia 0
// conta como semana 1.
func SemanaDeVida(idade int) int {
	if idade <= 0 {
		return 1
	}
	return (idade-1)/7 + 1
}

// MortalidadeAceitavel devolve os limites (%) da semana pela tabela 5.6.
// Depois da 6a semana vale +0,5% por semana sobre o acumulado.
func MortalidadeAceitavel(semana int) (semanal, acumulada float64) {
	if semana < 1 {
		semana = 1
	}
	if semana <= len(mortalidadeSemanal) {
		m := mortalidadeSemanal[semana-1]
		return m.semanal, m.acumulada
	}
	ult := mortalidadeSemanal[len(mortalidadeSemanal)-1]
	extra := float64(semana - len(mortalidadeSemanal))
	return 0.5, math.Round((ult.acumulada+0.5*extra)*10) / 10
}

// LimiteNotificacaoSanitariaPct: mortalidade acima disso sem causa definida
// exige notificacao a autoridade sanitaria (nota da 5.6, PNSA/MAPA).
const LimiteNotificacaoSanitariaPct = 10.0
