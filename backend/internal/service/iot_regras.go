package service

import (
	"errors"
	"fmt"
	"math"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/benchmark"
)

// Regras de validacao e de alerta das leituras IoT (IOT-006, IOT-019, D45).
// Os limiares por idade sao "a validar pelo veterinario" (manual da linhagem).

// SensorTipos e a lista de tipos aceitos (igual ao CHECK do banco).
var SensorTipos = []string{"temperatura", "umidade", "nh3", "co2", "peso", "agua", "racao", "luminosidade"}

// UnidadeSensor por tipo.
var UnidadeSensor = map[string]string{
	"temperatura": "°C", "umidade": "%", "nh3": "ppm", "co2": "ppm",
	"luminosidade": "lux", "peso": "g", "agua": "L", "racao": "kg",
}

// faixaPlausivel: fora dela a leitura e descartada (sensor com defeito).
var faixaPlausivel = map[string][2]float64{
	"temperatura":  {-10, 60},
	"umidade":      {0, 100},
	"co2":          {300, 10000},
	"nh3":          {0, 200},
	"luminosidade": {0, 100000},
	"peso":         {20, 6000},
	"agua":         {0, 1e6},
	"racao":        {0, 1e6},
}

// Janela aceita para o instante da leitura.
const (
	JanelaPassado = 24 * time.Hour
	JanelaFuturo  = 5 * time.Minute
)

// Erros de validacao.
var (
	ErrLeituraForaJanela = errors.New("timestamp fora da janela aceita (ultimas 24 h ate 5 min no futuro)")
	ErrLeituraTipo       = errors.New("tipo de sensor desconhecido")
	ErrLeituraImplausvel = errors.New("valor fora da faixa plausivel")
)

// ValidarLeitura confere tipo, faixa plausivel e janela de tempo.
func ValidarLeitura(tipo string, valor float64, ts, agora time.Time) error {
	f, ok := faixaPlausivel[tipo]
	if !ok {
		return ErrLeituraTipo
	}
	if valor < f[0] || valor > f[1] || valor != valor { // NaN
		return fmt.Errorf("%w: %s=%v", ErrLeituraImplausvel, tipo, valor)
	}
	if ts.Before(agora.Add(-JanelaPassado)) || ts.After(agora.Add(JanelaFuturo)) {
		return ErrLeituraForaJanela
	}
	return nil
}

// Limite descreve uma regra de alerta para um tipo de sensor.
type Limite struct {
	Alto, Baixo *float64
	// Histerese: o alerta so fecha quando o valor volta alem do limite por esta margem.
	Histerese float64
}

// Tolerancia do alerta de temperatura sobre a faixa ideal por idade (DOM-014).
// Valores a validar pelo veterinario.
const (
	MargemTempAltaC   = 3.0  // acima do maximo ideal
	MargemTempBaixaC  = 4.0  // abaixo do minimo ideal
	TempAltaMaxC      = 33.0 // especificacao §4.18
	TempAltaMaxPintoC = 35.0 // 1a semana
)

// LimitesSensor devolve os limites do tipo para a idade do lote (dias).
// idade < 0 = galpao sem lote ativo (so os limites absolutos).
func LimitesSensor(tipo string, idade int) (Limite, bool) {
	switch tipo {
	case "temperatura":
		if idade < 0 {
			// Galpao sem lote ativo: so o limiar absoluto da especificacao (§4.18).
			return Limite{Alto: f64(TempAltaMaxC), Histerese: 1}, true
		}
		// DOM-014: faixa ideal da tabela §5.5 pela idade do lote (benchmark do
		// P2-A), com tolerancia. O alto nunca passa de 33 °C (§4.18), exceto
		// na 1a semana, em que o ideal ja e 30-33 °C.
		f := benchmark.FaixaAmbientePorIdade(idade)
		teto := TempAltaMaxC
		if idade <= 7 {
			teto = TempAltaMaxPintoC
		}
		return Limite{Alto: f64(math.Min(f.TempMaxC+MargemTempAltaC, teto)), Baixo: f64(f.TempMinC - MargemTempBaixaC), Histerese: 1}, true
	case "umidade":
		return Limite{Alto: f64(80), Baixo: f64(40), Histerese: 3}, true
	case "nh3":
		return Limite{Alto: f64(20), Histerese: 2}, true // especificacao §4.18
	case "co2":
		return Limite{Alto: f64(3000), Histerese: 200}, true
	}
	return Limite{}, false
}

// Violacao devolve "alto", "baixo" ou "" e o limite violado.
func (l Limite) Violacao(v float64) (string, float64) {
	if l.Alto != nil && v > *l.Alto {
		return "alto", *l.Alto
	}
	if l.Baixo != nil && v < *l.Baixo {
		return "baixo", *l.Baixo
	}
	return "", 0
}

// Normalizou informa se o valor voltou ao normal para a regra (com histerese).
func (l Limite) Normalizou(regra string, v float64) bool {
	switch regra {
	case "alto":
		return l.Alto == nil || v <= *l.Alto-l.Histerese
	case "baixo":
		return l.Baixo == nil || v >= *l.Baixo+l.Histerese
	}
	return true
}

// Debounce de abertura: precisa de N leituras seguidas fora do limite ou de
// uma violacao que persista por DebounceTempo.
const (
	DebounceLeituras = 2
	DebounceTempo    = 10 * time.Minute
	// ReavisoMinimo e o intervalo minimo entre avisos do mesmo alerta aberto.
	ReavisoMinimo = 30 * time.Minute
	// OfflineFator: sensor offline quando passa este multiplo do intervalo esperado.
	OfflineFator = 3
)

// MensagemAlertaSensor monta o texto do alerta.
func MensagemAlertaSensor(tipo, regra string, valor, limite float64) string {
	u := UnidadeSensor[tipo]
	nomes := map[string]string{"temperatura": "Temperatura", "umidade": "Umidade", "nh3": "Amonia (NH3)", "co2": "CO2"}
	nome := nomes[tipo]
	if nome == "" {
		nome = tipo
	}
	if regra == "alto" {
		return fmt.Sprintf("%s alta: %.1f %s (limite %.1f %s)", nome, valor, u, limite, u)
	}
	return fmt.Sprintf("%s baixa: %.1f %s (minimo %.1f %s)", nome, valor, u, limite, u)
}
