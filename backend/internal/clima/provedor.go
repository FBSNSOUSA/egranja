// Package clima isola o provedor de dados meteorologicos (previsao e grade do
// mapa de tempo) atras de uma interface: Open-Meteo (publica, auto-hospedada
// ou comercial com apikey) ou um fixture deterministico para dev/E2E.
package clima

import (
	"context"
	"errors"
	"fmt"
	"net/url"
	"strings"
	"time"
)

// Nomes dos provedores (CLIMA_PROVEDOR).
const (
	ProvedorOpenMeteo = "openmeteo"
	ProvedorFixture   = "fixture"
)

// Atribuicoes exibidas ao usuario.
const (
	FonteOpenMeteo = "Open-Meteo (CC BY 4.0)"
	FonteFixture   = "Dados simulados (desenvolvimento)"
)

// ErrLimite indica que o provedor recusou por limite de requisicoes (HTTP 429)
// ou que estamos em quarentena apos um 429; quem chama deve servir o cache.
var ErrLimite = errors.New("clima: limite de requisicoes do provedor atingido")

// Provedor consulta o endpoint /v1/forecast (formato Open-Meteo) e devolve o JSON.
type Provedor interface {
	Nome() string
	// Fonte e a atribuicao a mostrar na tela.
	Fonte() string
	Consultar(ctx context.Context, q url.Values) ([]byte, error)
}

// Config seleciona e configura o provedor.
type Config struct {
	Provedor string // openmeteo (padrao) | fixture
	BaseURL  string // OPEN_METEO_BASE_URL (vazio = publica, ou comercial se houver APIKey)
	APIKey   string // OPEN_METEO_API_KEY (plano comercial)
	Timeout  time.Duration
	// Quarentena apos esgotar as tentativas em 429 (0 = padrao).
	Quarentena time.Duration
}

// Novo cria o provedor escolhido. Nome vazio equivale a openmeteo.
func Novo(cfg Config) (Provedor, error) {
	switch strings.ToLower(strings.TrimSpace(cfg.Provedor)) {
	case "", ProvedorOpenMeteo, "open-meteo":
		return NovoOpenMeteo(cfg), nil
	case ProvedorFixture:
		return NovoFixture(time.Now), nil
	default:
		return nil, fmt.Errorf("clima: provedor desconhecido %q (use %s ou %s)", cfg.Provedor, ProvedorOpenMeteo, ProvedorFixture)
	}
}
