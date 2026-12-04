package iacampo

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"strings"
)

// Erros do cliente de inferencia.
var (
	// ErrIndisponivel: servico desligado, fora do ar ou com erro 5xx (a
	// captura volta para a fila sem gastar tentativa).
	ErrIndisponivel = errors.New("servico de inferencia indisponivel")
	// ErrEntradaInvalida: o servico recusou o arquivo (4xx); nao adianta repetir.
	ErrEntradaInvalida = errors.New("arquivo recusado pelo servico de inferencia")
)

// Qualidade e a checagem de qualidade devolvida pelo servico.
type Qualidade struct {
	OK      bool     `json:"ok"`
	Motivos []string `json:"motivos"`
}

// Resposta e o JSON do servico (campos por tipo; os demais ficam em Bruto).
type Resposta struct {
	Modelo    string    `json:"modelo"`
	Confianca *float64  `json:"confianca"`
	Qualidade Qualidade `json:"qualidade"`
	// cama
	Escore *float64 `json:"escore"`
	// peso
	Contagem        int      `json:"contagem"`
	PesoMedioG      *float64 `json:"peso_medio_g"`
	IntervaloInfG   *float64 `json:"intervalo_inf_g"`
	IntervaloSupG   *float64 `json:"intervalo_sup_g"`
	CVPct           *float64 `json:"cv_pct"`
	UniformidadePct *float64 `json:"uniformidade_pct"`
	AreaMediaCM2    *float64 `json:"area_media_cm2"`
	// som
	IndiceRespiratorio *float64 `json:"indice_respiratorio"`
	IndiceEstresse     *float64 `json:"indice_estresse"`
	FalaS              float64  `json:"fala_s"`
	FalaDescartada     bool     `json:"fala_descartada"`
	EventosTosseMin    *float64 `json:"eventos_tosse_min"`
	VocalizacoesMin    *float64 `json:"vocalizacoes_min"`
	DuracaoS           float64  `json:"duracao_s"`

	Bruto map[string]interface{} `json:"-"`
}

// Inferencia e o servico de inferencia (substituido por fake nos testes).
type Inferencia interface {
	// Analisar envia o arquivo para /v1/{tipo} (cama, peso, som).
	Analisar(ctx context.Context, tipo string, arquivo []byte, nome, contentType string, campos map[string]string) (*Resposta, error)
	// Saude consulta /health.
	Saude(ctx context.Context) error
}

// HTTPClient fala com o servico de inferencia por HTTP na rede interna.
type HTTPClient struct {
	base  string
	token string
	http  *http.Client
}

// NewHTTPClient cria o cliente; nil quando INFERENCE_URL esta vazia.
func NewHTTPClient(cfg Config) *HTTPClient {
	if cfg.InferenceURL == "" {
		return nil
	}
	return &HTTPClient{base: cfg.InferenceURL, token: cfg.InferenceToken, http: &http.Client{Timeout: cfg.Timeout}}
}

// Saude consulta /health.
func (c *HTTPClient) Saude(ctx context.Context) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.base+"/health", nil)
	if err != nil {
		return err
	}
	res, err := c.http.Do(req)
	if err != nil {
		return fmt.Errorf("%w: %v", ErrIndisponivel, err)
	}
	defer res.Body.Close()
	_, _ = io.Copy(io.Discard, res.Body)
	if res.StatusCode != http.StatusOK {
		return fmt.Errorf("%w: status %d", ErrIndisponivel, res.StatusCode)
	}
	return nil
}

// Analisar envia o arquivo (multipart, campo "arquivo") e decodifica a resposta.
func (c *HTTPClient) Analisar(ctx context.Context, tipo string, arquivo []byte, nome, contentType string, campos map[string]string) (*Resposta, error) {
	var corpo bytes.Buffer
	w := multipart.NewWriter(&corpo)
	h := make(map[string][]string)
	h["Content-Disposition"] = []string{fmt.Sprintf(`form-data; name="arquivo"; filename=%q`, nome)}
	h["Content-Type"] = []string{contentType}
	part, err := w.CreatePart(h)
	if err != nil {
		return nil, err
	}
	if _, err := part.Write(arquivo); err != nil {
		return nil, err
	}
	for k, v := range campos {
		if err := w.WriteField(k, v); err != nil {
			return nil, err
		}
	}
	if err := w.Close(); err != nil {
		return nil, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, c.base+"/v1/"+tipo, &corpo)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", w.FormDataContentType())
	if c.token != "" {
		req.Header.Set("X-Inference-Token", c.token)
	}
	res, err := c.http.Do(req)
	if err != nil {
		return nil, fmt.Errorf("%w: %v", ErrIndisponivel, err)
	}
	defer res.Body.Close()
	raw, err := io.ReadAll(io.LimitReader(res.Body, 4<<20))
	if err != nil {
		return nil, fmt.Errorf("%w: %v", ErrIndisponivel, err)
	}
	switch {
	case res.StatusCode >= 500, res.StatusCode == http.StatusUnauthorized:
		// 401 = token de servico errado: configuracao, nao culpa do arquivo.
		return nil, fmt.Errorf("%w: status %d", ErrIndisponivel, res.StatusCode)
	case res.StatusCode >= 400:
		return nil, fmt.Errorf("%w: %s", ErrEntradaInvalida, strings.TrimSpace(string(raw)))
	}
	return DecodificarResposta(raw)
}

// DecodificarResposta le o JSON do servico.
func DecodificarResposta(raw []byte) (*Resposta, error) {
	var r Resposta
	if err := json.Unmarshal(raw, &r); err != nil {
		return nil, fmt.Errorf("resposta invalida do servico de inferencia: %w", err)
	}
	if err := json.Unmarshal(raw, &r.Bruto); err != nil {
		return nil, err
	}
	return &r, nil
}
