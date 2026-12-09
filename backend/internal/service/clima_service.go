package service

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"

	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/clima"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/google/uuid"
)

// PrevisaoTempo contém os dados brutos da previsão do tempo.
type PrevisaoTempo struct {
	Latitude  float64
	Longitude float64
	Horaria   []PrevisaoHoraria
	Diaria    []PrevisaoDiaria
}

// PrevisaoHoraria contém dados horários da previsão.
type PrevisaoHoraria struct {
	Hora                      string
	Temperatura               float64
	Umidade                   float64
	ProbabilidadePrecipitacao int
	PrecipitacaoMM            float64
	VentoKmh                  float64
	VentoDirecao              float64
}

// PrevisaoDiaria contém dados diários da previsão.
type PrevisaoDiaria struct {
	Data           string
	TemperaturaMax float64
	TemperaturaMin float64
	PrecipitacaoMM float64
	VentoMaxKmh    float64
}

// AlertaClima representa um alerta climático.
type AlertaClima struct {
	Tipo       string
	Severidade string
	Mensagem   string
	Valor      float64
	Limite     float64
	Data       string
}

// openMeteoHourlyResponse representa a resposta horária da API Open-Meteo.
type openMeteoHourlyResponse struct {
	Time                     []string  `json:"time"`
	Temperature2m            []float64 `json:"temperature_2m"`
	RelativeHumidity2m       []float64 `json:"relative_humidity_2m"`
	PrecipitationProbability []float64 `json:"precipitation_probability"`
	Precipitation            []float64 `json:"precipitation"`
	WindSpeed10m             []float64 `json:"wind_speed_10m"`
	WindDirection10m         []float64 `json:"wind_direction_10m"`
}

// openMeteoDailyResponse representa a resposta diária da API Open-Meteo.
type openMeteoDailyResponse struct {
	Time             []string  `json:"time"`
	Temperature2mMax []float64 `json:"temperature_2m_max"`
	Temperature2mMin []float64 `json:"temperature_2m_min"`
	PrecipitationSum []float64 `json:"precipitation_sum"`
	WindSpeed10mMax  []float64 `json:"wind_speed_10m_max"`
}

// openMeteoResponse representa a resposta completa da API Open-Meteo.
type openMeteoResponse struct {
	Latitude  float64                 `json:"latitude"`
	Longitude float64                 `json:"longitude"`
	Hourly    openMeteoHourlyResponse `json:"hourly"`
	Daily     openMeteoDailyResponse  `json:"daily"`
}

// ClimaCacheTTL e o padrao da idade maxima de uma previsao servida sem nova
// consulta (INT-011); configuravel por CLIMA_CACHE_TTL.
const ClimaCacheTTL = 30 * time.Minute

// ClimaCacheMax e a idade maxima de uma previsao antiga servida quando a
// Open-Meteo falha (marcada stale; o app mostra "dados de HH:MM", MET-001).
const ClimaCacheMax = 48 * time.Hour

type climaCacheItem struct {
	previsao *PrevisaoTempo
	em       time.Time
}

// ClimaService gerencia a consulta de previsao do tempo por um clima.Provedor
// (Open-Meteo ou fixture), com cache por celula de ~0,1 grau.
type ClimaService struct {
	prov      clima.Provedor
	climaRepo *repository.ClimaRepository
	logger    *slog.Logger
	ttl       time.Duration
	now       func() time.Time

	mu    sync.Mutex
	cache map[string]climaCacheItem
	sf    map[string]*sync.Mutex // single-flight por celula
}

// NewClimaService cria o servico com o provedor Open-Meteo. baseURL vem de
// OPEN_METEO_BASE_URL (D44); vazio usa a API publica.
func NewClimaService(climaRepo *repository.ClimaRepository, baseURL string, logger *slog.Logger) *ClimaService {
	return NewClimaServiceComProvedor(climaRepo, clima.NovoOpenMeteo(clima.Config{BaseURL: baseURL}), ClimaCacheTTL, logger)
}

// NewClimaServiceComProvedor cria o servico com um provedor e TTL de cache explicitos.
func NewClimaServiceComProvedor(climaRepo *repository.ClimaRepository, prov clima.Provedor, ttl time.Duration, logger *slog.Logger) *ClimaService {
	if ttl <= 0 {
		ttl = ClimaCacheTTL
	}
	return &ClimaService{
		prov: prov, climaRepo: climaRepo, logger: logger, ttl: ttl, now: time.Now,
		cache: map[string]climaCacheItem{}, sf: map[string]*sync.Mutex{},
	}
}

// Fonte e a atribuicao do provedor, para a tela.
func (s *ClimaService) Fonte() string { return s.prov.Fonte() }

// ErrClimaIndisponivel indica que nao ha previsao real (nem em cache) para servir.
var ErrClimaIndisponivel = errors.New("previsao do tempo indisponivel")

// PrevisaoCache e uma previsao real com a hora em que foi obtida.
type PrevisaoCache struct {
	Previsao     *PrevisaoTempo
	AtualizadoEm time.Time
	Stale        bool // a consulta falhou e o dado e antigo
}

// celula arredonda a coordenada (~0,1 grau, ~11 km) e prefixa o tipo de
// consulta, para compartilhar o cache entre granjas e galpoes vizinhos.
func celula(lat, lon float64) string {
	return fmt.Sprintf("previsao:%.1f,%.1f", lat, lon)
}

// Previsao devolve a previsao com cache e degradacao honesta: nunca inventa
// dado. Se a API falhar, serve o ultimo dado real (stale) ou ErrClimaIndisponivel.
func (s *ClimaService) Previsao(ctx context.Context, lat, lon float64) (*PrevisaoCache, error) {
	k := celula(lat, lon)
	s.mu.Lock()
	lock, ok := s.sf[k]
	if !ok {
		lock = &sync.Mutex{}
		s.sf[k] = lock
	}
	s.mu.Unlock()
	lock.Lock()
	defer lock.Unlock()

	s.mu.Lock()
	item, temCache := s.cache[k]
	s.mu.Unlock()
	if temCache && s.now().Sub(item.em) < s.ttl {
		return &PrevisaoCache{Previsao: item.previsao, AtualizadoEm: item.em}, nil
	}
	p, err := s.BuscarPrevisao(ctx, lat, lon)
	if err != nil {
		s.logger.Warn("falha ao consultar o provedor de clima", slog.Any("error", err))
		if temCache && s.now().Sub(item.em) < ClimaCacheMax {
			return &PrevisaoCache{Previsao: item.previsao, AtualizadoEm: item.em, Stale: true}, nil
		}
		return nil, ErrClimaIndisponivel
	}
	now := s.now()
	s.mu.Lock()
	s.cache[k] = climaCacheItem{previsao: p, em: now}
	s.mu.Unlock()
	return &PrevisaoCache{Previsao: p, AtualizadoEm: now}, nil
}

// BuscarPrevisao busca a previsao do tempo na API Open-Meteo (sem cache).
func (s *ClimaService) BuscarPrevisao(ctx context.Context, lat, lon float64) (*PrevisaoTempo, error) {
	q := url.Values{}
	q.Set("latitude", fmt.Sprintf("%.4f", lat))
	q.Set("longitude", fmt.Sprintf("%.4f", lon))
	q.Set("hourly", "temperature_2m,relative_humidity_2m,precipitation_probability,precipitation,wind_speed_10m,wind_direction_10m")
	q.Set("daily", "temperature_2m_max,temperature_2m_min,precipitation_sum,wind_speed_10m_max")
	q.Set("timezone", "America/Sao_Paulo")
	q.Set("forecast_days", "7")
	corpo, err := s.prov.Consultar(ctx, q)
	if err != nil {
		return nil, fmt.Errorf("erro ao buscar previsao do tempo: %w", err)
	}

	var omResp openMeteoResponse
	if err := json.Unmarshal(corpo, &omResp); err != nil {
		return nil, fmt.Errorf("erro ao decodificar resposta Open-Meteo: %w", err)
	}

	previsao := &PrevisaoTempo{
		Latitude:  omResp.Latitude,
		Longitude: omResp.Longitude,
	}

	// Parse dados horários
	for i := range omResp.Hourly.Time {
		if i >= len(omResp.Hourly.Temperature2m) {
			break
		}

		h := PrevisaoHoraria{
			Hora:        omResp.Hourly.Time[i],
			Temperatura: omResp.Hourly.Temperature2m[i],
		}

		if i < len(omResp.Hourly.RelativeHumidity2m) {
			h.Umidade = omResp.Hourly.RelativeHumidity2m[i]
		}
		if i < len(omResp.Hourly.PrecipitationProbability) {
			h.ProbabilidadePrecipitacao = int(omResp.Hourly.PrecipitationProbability[i])
		}
		if i < len(omResp.Hourly.Precipitation) {
			h.PrecipitacaoMM = omResp.Hourly.Precipitation[i]
		}
		if i < len(omResp.Hourly.WindSpeed10m) {
			h.VentoKmh = omResp.Hourly.WindSpeed10m[i]
		}
		if i < len(omResp.Hourly.WindDirection10m) {
			h.VentoDirecao = omResp.Hourly.WindDirection10m[i]
		}

		previsao.Horaria = append(previsao.Horaria, h)
	}

	// Parse dados diários
	for i := range omResp.Daily.Time {
		if i >= len(omResp.Daily.Temperature2mMax) {
			break
		}

		d := PrevisaoDiaria{
			Data:           omResp.Daily.Time[i],
			TemperaturaMax: omResp.Daily.Temperature2mMax[i],
		}

		if i < len(omResp.Daily.Temperature2mMin) {
			d.TemperaturaMin = omResp.Daily.Temperature2mMin[i]
		}
		if i < len(omResp.Daily.PrecipitationSum) {
			d.PrecipitacaoMM = omResp.Daily.PrecipitationSum[i]
		}
		if i < len(omResp.Daily.WindSpeed10mMax) {
			d.VentoMaxKmh = omResp.Daily.WindSpeed10mMax[i]
		}

		previsao.Diaria = append(previsao.Diaria, d)
	}

	return previsao, nil
}

// SalvarPrevisao salva a previsao do tempo no banco para cache.
func (s *ClimaService) SalvarPrevisao(granjaID uuid.UUID, previsao *PrevisaoTempo) error {
	for _, d := range previsao.Diaria {
		data, err := time.Parse("2006-01-02", d.Data)
		if err != nil {
			s.logger.Warn("Data invalida na previsao", slog.String("data", d.Data))
			continue
		}

		p := &model.PrevisaoTempo{
			GranjaID:           granjaID,
			Data:               data,
			TemperaturaMin:     &d.TemperaturaMin,
			TemperaturaMax:     &d.TemperaturaMax,
			PrecipitacaoMM:     &d.PrecipitacaoMM,
			VentoVelocidadeKmh: &d.VentoMaxKmh,
			Provedor:           s.prov.Nome(),
		}

		if err := s.climaRepo.Upsert(p); err != nil {
			s.logger.Error("Erro ao salvar previsao do tempo", slog.Any("error", err))
			continue
		}
	}

	return nil
}

// Limiares dos alertas meteorologicos (especificacao §4.20, INT-013).
const (
	LimiteCalor       = 35.0 // previsao > 35 °C
	LimiteCalorAlta   = 40.0
	LimiteFrio        = 10.0 // previsao < 10 °C
	LimiteFrioAlta    = 5.0
	LimiteChuva       = 50.0 // > 50 mm
	LimiteChuvaAlta   = 100.0
	LimiteVento       = 60.0 // > 60 km/h
	LimiteVentoAlta   = 80.0
	LimiteQueda       = 10.0 // queda > 10 °C em 24 h
	LimiteQuedaAlta   = 15.0
	LimiteUmidade     = 30.0 // UR < 30 %
	LimiteUmidadeAlta = 20.0
)

func sev(alta bool) string {
	if alta {
		return "alta"
	}
	return "media"
}

// VerificarAlertasClima aplica a tabela de alertas da especificacao (§4.20):
// onda de calor, frio intenso, chuva forte, vento forte (por dia) e queda
// brusca de temperatura e umidade extrema baixa (pela serie horaria).
func (s *ClimaService) VerificarAlertasClima(previsao *PrevisaoTempo) []AlertaClima {
	var alertas []AlertaClima

	for _, d := range previsao.Diaria {
		if d.TemperaturaMax > LimiteCalor {
			alertas = append(alertas, AlertaClima{
				Tipo: "temperatura_alta", Severidade: sev(d.TemperaturaMax > LimiteCalorAlta),
				Mensagem: fmt.Sprintf("Onda de calor: máxima prevista de %s °C em %s. Verifique nebulização, ventilação e água.", numClima(d.TemperaturaMax), dataClima(d.Data)),
				Valor:    d.TemperaturaMax, Limite: LimiteCalor, Data: d.Data,
			})
		}
		if d.TemperaturaMin < LimiteFrio {
			alertas = append(alertas, AlertaClima{
				Tipo: "temperatura_baixa", Severidade: sev(d.TemperaturaMin < LimiteFrioAlta),
				Mensagem: fmt.Sprintf("Frio intenso: mínima prevista de %s °C em %s. Ative o aquecimento e verifique os pintinhos.", numClima(d.TemperaturaMin), dataClima(d.Data)),
				Valor:    d.TemperaturaMin, Limite: LimiteFrio, Data: d.Data,
			})
		}
		if d.VentoMaxKmh > LimiteVento {
			alertas = append(alertas, AlertaClima{
				Tipo: "vento_forte", Severidade: sev(d.VentoMaxKmh > LimiteVentoAlta),
				Mensagem: fmt.Sprintf("Vento forte: %s km/h previsto em %s. Reforce as cortinas e verifique a estrutura.", numClima(d.VentoMaxKmh), dataClima(d.Data)),
				Valor:    d.VentoMaxKmh, Limite: LimiteVento, Data: d.Data,
			})
		}
		if d.PrecipitacaoMM > LimiteChuva {
			alertas = append(alertas, AlertaClima{
				Tipo: "chuva_intensa", Severidade: sev(d.PrecipitacaoMM > LimiteChuvaAlta),
				Mensagem: fmt.Sprintf("Chuva forte: %s mm previstos em %s. Verifique calhas e cortinas; evite transporte.", numClima(d.PrecipitacaoMM), dataClima(d.Data)),
				Valor:    d.PrecipitacaoMM, Limite: LimiteChuva, Data: d.Data,
			})
		}
	}

	// Queda brusca: maior queda entre uma hora e qualquer hora das 24 seguintes.
	// Um alerta por dia (o do dia em que a queda comeca).
	quedaPorDia := map[string]float64{}
	var diasQueda []string
	h := previsao.Horaria
	for i := range h {
		maxQueda := 0.0
		for j := i + 1; j < len(h) && j <= i+24; j++ {
			if q := h[i].Temperatura - h[j].Temperatura; q > maxQueda {
				maxQueda = q
			}
		}
		if maxQueda > LimiteQueda {
			dia := diaDe(h[i].Hora)
			if _, ok := quedaPorDia[dia]; !ok {
				diasQueda = append(diasQueda, dia)
			}
			if maxQueda > quedaPorDia[dia] {
				quedaPorDia[dia] = maxQueda
			}
		}
	}
	for _, dia := range diasQueda {
		q := quedaPorDia[dia]
		alertas = append(alertas, AlertaClima{
			Tipo: "queda_temperatura", Severidade: sev(q > LimiteQuedaAlta),
			Mensagem: fmt.Sprintf("Queda brusca de temperatura: %s °C em 24 h a partir de %s. Prepare o aquecimento e feche as cortinas.", numClima(q), dataClima(dia)),
			Valor:    q, Limite: LimiteQueda, Data: dia,
		})
	}

	// Umidade extrema baixa: menor UR horaria do dia.
	urMin := map[string]float64{}
	var diasUR []string
	for _, x := range h {
		if x.Umidade <= 0 || x.Umidade >= LimiteUmidade {
			continue // 0 = dado ausente
		}
		dia := diaDe(x.Hora)
		v, ok := urMin[dia]
		if !ok {
			diasUR = append(diasUR, dia)
		}
		if !ok || x.Umidade < v {
			urMin[dia] = x.Umidade
		}
	}
	for _, dia := range diasUR {
		v := urMin[dia]
		alertas = append(alertas, AlertaClima{
			Tipo: "umidade_baixa", Severidade: sev(v < LimiteUmidadeAlta),
			Mensagem: fmt.Sprintf("Umidade muito baixa: %.0f%% prevista em %s. Ative a nebulização; risco de poeira e desidratação.", v, dataClima(dia)),
			Valor:    v, Limite: LimiteUmidade, Data: dia,
		})
	}
	return alertas
}

func diaDe(hora string) string {
	if len(hora) >= 10 {
		return hora[:10]
	}
	return hora
}

// ToPrevisaoResponse converte PrevisaoTempo em PrevisaoTempoResponse.
func (s *ClimaService) ToPrevisaoResponse(galpaoID uuid.UUID, previsao *PrevisaoTempo) dto.PrevisaoTempoResponse {
	resp := dto.PrevisaoTempoResponse{
		GalpaoID:  galpaoID,
		Latitude:  previsao.Latitude,
		Longitude: previsao.Longitude,
		UpdatedAt: time.Now(),
	}

	for _, h := range previsao.Horaria {
		resp.Horaria = append(resp.Horaria, dto.PrevisaoHorariaDTO{
			Hora:                      h.Hora,
			Temperatura:               h.Temperatura,
			Umidade:                   h.Umidade,
			ProbabilidadePrecipitacao: h.ProbabilidadePrecipitacao,
			PrecipitacaoMM:            h.PrecipitacaoMM,
			VentoKmh:                  h.VentoKmh,
			VentoDirecao:              h.VentoDirecao,
		})
	}

	for _, d := range previsao.Diaria {
		resp.Diaria = append(resp.Diaria, dto.PrevisaoDiariaDTO{
			Data:           d.Data,
			TemperaturaMax: d.TemperaturaMax,
			TemperaturaMin: d.TemperaturaMin,
			PrecipitacaoMM: d.PrecipitacaoMM,
			VentoMaxKmh:    d.VentoMaxKmh,
		})
	}

	return resp
}

// ToAlertasResponse converte []AlertaClima em AlertasClimaListResponse.
func (s *ClimaService) ToAlertasResponse(galpaoID uuid.UUID, alertas []AlertaClima) dto.AlertasClimaListResponse {
	resp := dto.AlertasClimaListResponse{
		GalpaoID: galpaoID,
		Alertas:  make([]dto.AlertaClimaResponse, 0, len(alertas)),
	}

	for _, a := range alertas {
		resp.Alertas = append(resp.Alertas, dto.AlertaClimaResponse{
			Tipo:       a.Tipo,
			Severidade: a.Severidade,
			Mensagem:   a.Mensagem,
			Valor:      a.Valor,
			Limite:     a.Limite,
			Data:       a.Data,
		})
	}

	return resp
}

// numClima formata com uma casa e vírgula decimal (pt-BR): 10.6 → "10,6".
func numClima(v float64) string {
	return strings.Replace(strconv.FormatFloat(v, 'f', 1, 64), ".", ",", 1)
}

// dataClima mostra a data do alerta como "09/12"; se não for AAAA-MM-DD,
// devolve como veio.
func dataClima(s string) string {
	if t, err := time.Parse("2006-01-02", s); err == nil {
		return t.Format("02/01")
	}
	return s
}
