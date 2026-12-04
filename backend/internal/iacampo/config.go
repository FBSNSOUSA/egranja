// Package iacampo orquestra a IA de campo (D51, P3-B): capturas guiadas de
// cama, peso e som, fila de jobs no Postgres (SKIP LOCKED), chamada ao
// servico de inferencia (inference/, Python), resultados por lote e galpao,
// calibracao do peso contra a balanca (MAPE), rotulagem por tecnico e
// veterinario, tendencia do indice sonoro com alerta e resumo para o
// assistente. Tudo Beta, desligavel por granja, com a precisao medida.
//
// O backend funciona com o servico de inferencia desligado: as capturas
// ficam na fila (status pendente) e a API avisa com mensagem clara.
package iacampo

import (
	"os"
	"strconv"
	"strings"
	"time"
)

// Config e a configuracao da IA de campo (documentada em backend/.env.example).
type Config struct {
	// InferenceURL e a base do servico de inferencia (ex.: http://inference:8000).
	// Vazio = servico desligado.
	InferenceURL string
	// InferenceToken e o token de servico enviado em X-Inference-Token.
	InferenceToken string
	// Timeout de cada chamada ao servico.
	Timeout time.Duration
	// Intervalo do worker da fila.
	Intervalo time.Duration
	// LadoMarcadorCM e o lado padrao do marcador ArUco impresso.
	LadoMarcadorCM float64
}

// LoadConfig le a configuracao do ambiente.
func LoadConfig() Config {
	c := Config{
		InferenceURL:   strings.TrimRight(strings.TrimSpace(os.Getenv("INFERENCE_URL")), "/"),
		InferenceToken: os.Getenv("INFERENCE_TOKEN"),
		Timeout:        60 * time.Second,
		Intervalo:      10 * time.Second,
		LadoMarcadorCM: 20,
	}
	if d, err := time.ParseDuration(os.Getenv("INFERENCE_TIMEOUT")); err == nil && d > 0 {
		c.Timeout = d
	}
	if d, err := time.ParseDuration(os.Getenv("IA_CAMPO_WORKER_INTERVALO")); err == nil && d > 0 {
		c.Intervalo = d
	}
	if f, err := strconv.ParseFloat(os.Getenv("IA_CAMPO_MARCADOR_CM"), 64); err == nil && f >= 5 && f <= 100 {
		c.LadoMarcadorCM = f
	}
	return c
}
