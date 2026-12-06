package handler

import (
	"log/slog"
	"math"
	"net/http"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/gin-gonic/gin"
)

// LeituraBalancaResponse e uma pesagem da balanca automatica, ja em gramas
// (DOM-018). Cada leitura vale uma ave na pesagem ave a ave.
type LeituraBalancaResponse struct {
	Timestamp time.Time `json:"timestamp"`
	PesoG     float64   `json:"peso_g"`
}

// SensorBalancaResponse resume o sensor de peso cadastrado no galpao.
type SensorBalancaResponse struct {
	Status          string     `json:"status"`
	UltimaLeituraEm *time.Time `json:"ultima_leitura_em,omitempty"`
}

// BalancaResponse e a resposta de GET /galpoes/{id}/iot/balanca.
type BalancaResponse struct {
	// Sensor e nulo quando o galpao nao tem balanca (sensor "peso") cadastrada.
	Sensor   *SensorBalancaResponse   `json:"sensor"`
	De       time.Time                `json:"de"`
	Ate      time.Time                `json:"ate"`
	Leituras []LeituraBalancaResponse `json:"leituras"`
	// Truncado indica que havia mais leituras que o limite devolvido.
	Truncado bool `json:"truncado"`
}

// pesoEmGramas converte a leitura para gramas pela unidade informada.
func pesoEmGramas(valor float64, unidade string) float64 {
	switch strings.ToLower(strings.TrimSpace(unidade)) {
	case "kg":
		return math.Round(valor*1000*10) / 10
	default: // "g" (unidade padrao do sensor de peso)
		return math.Round(valor*10) / 10
	}
}

// Balanca godoc
// @Summary      Leituras da balanca automatica do galpao
// @Description  Leituras do sensor "peso" no intervalo [de, ate) (RFC 3339; padrao: ultimas 24 h), em gramas, para preencher a pesagem ave a ave. sensor = null quando nao ha balanca cadastrada.
// @Tags         iot
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do galpao"
// @Param        de query string false "Inicio (RFC 3339)"
// @Param        ate query string false "Fim exclusivo (RFC 3339)"
// @Success      200 {object} dto.SuccessResponse{data=BalancaResponse}
// @Router       /galpoes/{id}/iot/balanca [get]
func (h *IoTHandler) Balanca(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	galpao, err := galpaoAutorizado(c, userID)
	if err != nil {
		return
	}

	ate := time.Now().UTC()
	de := ate.Add(-24 * time.Hour)
	if v := c.Query("de"); v != "" {
		if de, err = time.Parse(time.RFC3339, v); err != nil {
			dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Parâmetro 'de' inválido. Use data e hora RFC 3339, ex.: 2026-12-06T00:00:00-03:00.")
			return
		}
	}
	if v := c.Query("ate"); v != "" {
		if ate, err = time.Parse(time.RFC3339, v); err != nil {
			dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Parâmetro 'ate' inválido. Use data e hora RFC 3339, ex.: 2026-12-07T00:00:00-03:00.")
			return
		}
	}
	if !ate.After(de) || ate.Sub(de) > 7*24*time.Hour {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Intervalo inválido: 'ate' deve ser depois de 'de', com no máximo 7 dias.")
		return
	}

	resp := BalancaResponse{De: de, Ate: ate, Leituras: []LeituraBalancaResponse{}}
	sensor, err := h.iotRepo.SensorBalanca(galpao.ID)
	if err != nil {
		h.logger.Error("Erro ao buscar sensor de peso", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao buscar a balança do galpão.")
		return
	}
	if sensor != nil {
		resp.Sensor = &SensorBalancaResponse{Status: sensor.Status, UltimaLeituraEm: sensor.UltimaLeituraEm}
	}

	leituras, err := h.iotRepo.LeiturasBalanca(galpao.ID, de, ate)
	if err != nil {
		h.logger.Error("Erro ao listar leituras da balança", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao listar as leituras da balança.")
		return
	}
	for _, l := range leituras {
		if l.Valor <= 0 {
			continue
		}
		resp.Leituras = append(resp.Leituras, LeituraBalancaResponse{Timestamp: l.Timestamp, PesoG: pesoEmGramas(l.Valor, l.Unidade)})
	}
	resp.Truncado = len(leituras) >= repository.LimiteLeiturasBalanca
	// Leituras sem sensor cadastrado (dados antigos): ainda assim mostra.
	if resp.Sensor == nil && len(resp.Leituras) > 0 {
		resp.Sensor = &SensorBalancaResponse{Status: "desconhecido"}
	}
	dto.RespondSuccess(c, http.StatusOK, resp)
}
