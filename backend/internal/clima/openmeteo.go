package clima

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	baseURLPublica   = "https://api.open-meteo.com"
	baseURLComercial = "https://customer-api.open-meteo.com"

	tentativas429       = 3
	esperaBase          = 500 * time.Millisecond
	esperaMax           = 5 * time.Second
	quarentenaPadrao    = 5 * time.Minute
	quarentenaDiaria    = time.Hour // "Daily API request limit exceeded"
	tamanhoMaxResposta  = 16 << 20
	tamanhoMaxCorpoErro = 512
)

// OpenMeteo e o provedor HTTP (API publica, auto-hospedada ou comercial).
// Em 429 tenta de novo com backoff e, esgotadas as tentativas, entra em
// quarentena (devolve ErrLimite sem tocar a rede) para nao agravar o limite.
type OpenMeteo struct {
	baseURL    string
	apiKey     string
	client     *http.Client
	quarentena time.Duration

	Now    func() time.Time
	Dormir func(ctx context.Context, d time.Duration) error

	mu         sync.Mutex
	bloqueadoA time.Time
}

// NovoOpenMeteo cria o provedor. Com APIKey e sem URL propria, usa o endpoint comercial.
func NovoOpenMeteo(cfg Config) *OpenMeteo {
	base := strings.TrimRight(cfg.BaseURL, "/")
	if base == "" {
		base = baseURLPublica
		if cfg.APIKey != "" {
			base = baseURLComercial
		}
	}
	if cfg.Timeout <= 0 {
		cfg.Timeout = 15 * time.Second
	}
	if cfg.Quarentena <= 0 {
		cfg.Quarentena = quarentenaPadrao
	}
	return &OpenMeteo{
		baseURL: base, apiKey: cfg.APIKey, client: &http.Client{Timeout: cfg.Timeout},
		quarentena: cfg.Quarentena, Now: time.Now, Dormir: dormir,
	}
}

func dormir(ctx context.Context, d time.Duration) error {
	t := time.NewTimer(d)
	defer t.Stop()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-t.C:
		return nil
	}
}

func (o *OpenMeteo) Nome() string  { return ProvedorOpenMeteo }
func (o *OpenMeteo) Fonte() string { return FonteOpenMeteo }

// BaseURL devolve a URL base efetiva.
func (o *OpenMeteo) BaseURL() string { return o.baseURL }

func (o *OpenMeteo) emQuarentena() bool {
	o.mu.Lock()
	defer o.mu.Unlock()
	return o.Now().Before(o.bloqueadoA)
}

func (o *OpenMeteo) bloquear(d time.Duration) {
	o.mu.Lock()
	o.bloqueadoA = o.Now().Add(d)
	o.mu.Unlock()
}

// Consultar chama /v1/forecast.
func (o *OpenMeteo) Consultar(ctx context.Context, q url.Values) ([]byte, error) {
	if o.emQuarentena() {
		return nil, ErrLimite
	}
	params := url.Values{}
	for k, v := range q {
		params[k] = v
	}
	if o.apiKey != "" {
		params.Set("apikey", o.apiKey)
	}
	endereco := o.baseURL + "/v1/forecast?" + params.Encode()

	var diario bool
	for tentativa := 0; tentativa < tentativas429; tentativa++ {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, endereco, nil)
		if err != nil {
			return nil, err
		}
		resp, err := o.client.Do(req)
		if err != nil {
			return nil, err
		}
		corpo, errLeitura := io.ReadAll(io.LimitReader(resp.Body, tamanhoMaxResposta))
		resp.Body.Close()
		if resp.StatusCode == http.StatusOK {
			if errLeitura != nil {
				return nil, errLeitura
			}
			return corpo, nil
		}
		if resp.StatusCode != http.StatusTooManyRequests {
			if len(corpo) > tamanhoMaxCorpoErro {
				corpo = corpo[:tamanhoMaxCorpoErro]
			}
			return nil, fmt.Errorf("open-meteo status %d: %s", resp.StatusCode, strings.TrimSpace(string(corpo)))
		}
		// 429 de limite diario nao se resolve em segundos: nao adianta insistir.
		if strings.Contains(strings.ToLower(string(corpo)), "daily") {
			diario = true
			break
		}
		if tentativa == tentativas429-1 {
			break
		}
		if err := o.Dormir(ctx, espera(resp, tentativa)); err != nil {
			return nil, err
		}
	}
	if diario {
		o.bloquear(quarentenaDiaria)
	} else {
		o.bloquear(o.quarentena)
	}
	return nil, ErrLimite
}

// espera respeita Retry-After (em segundos, limitado) ou usa backoff exponencial.
func espera(resp *http.Response, tentativa int) time.Duration {
	if s, err := strconv.Atoi(resp.Header.Get("Retry-After")); err == nil && s >= 0 {
		return min(time.Duration(s)*time.Second, esperaMax)
	}
	return min(esperaBase<<tentativa, esperaMax)
}
