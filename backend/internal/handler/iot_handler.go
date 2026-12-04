package handler

import (
	"net/http"
	"time"

	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/gin-gonic/gin"
)

// IoTHandler gerencia os endpoints de leituras IoT.
type IoTHandler struct {
	iotRepo         *repository.IoTRepository
	galpaoRepo      *repository.GalpaoRepository
	colaboradorRepo *repository.GranjaColaboradorRepository
	logger          *slog.Logger
}

// NewIoTHandler cria uma nova instancia de IoTHandler.
func NewIoTHandler(iotRepo *repository.IoTRepository, galpaoRepo *repository.GalpaoRepository, colaboradorRepo *repository.GranjaColaboradorRepository, logger *slog.Logger) *IoTHandler {
	return &IoTHandler{
		iotRepo:         iotRepo,
		galpaoRepo:      galpaoRepo,
		colaboradorRepo: colaboradorRepo,
		logger:          logger,
	}
}

// ListReadings godoc
// @Summary      Listar leituras IoT
// @Description  Lista leituras de sensores de um galpao com filtro de periodo
// @Tags         iot
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do galpao"
// @Param        from query string false "Data/hora inicio (YYYY-MM-DDTHH:MM:SS)"
// @Param        to query string false "Data/hora fim (YYYY-MM-DDTHH:MM:SS)"
// @Param        page query int false "Pagina" default(1)
// @Param        per_page query int false "Itens por pagina" default(20)
// @Success      200 {object} dto.SuccessResponse{data=[]dto.IoTReadingResponse}
// @Router       /galpoes/{id}/iot/readings [get]
func (h *IoTHandler) ListReadings(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
		return
	}

	galpao, err := galpaoAutorizado(c, userID)
	if err != nil {
		return
	}

	var from, to time.Time
	if fromStr := c.Query("from"); fromStr != "" {
		from, err = time.Parse("2006-01-02T15:04:05", fromStr)
		if err != nil {
			dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Parametro 'from' invalido. Use formato YYYY-MM-DDTHH:MM:SS.")
			return
		}
	}
	if toStr := c.Query("to"); toStr != "" {
		to, err = time.Parse("2006-01-02T15:04:05", toStr)
		if err != nil {
			dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Parametro 'to' invalido. Use formato YYYY-MM-DDTHH:MM:SS.")
			return
		}
	}

	page, perPage := dto.ParsePagination(c)

	readings, total, err := h.iotRepo.FindByGalpaoID(galpao.ID, from, to, page, perPage)
	if err != nil {
		h.logger.Error("Erro ao listar leituras IoT", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao listar leituras IoT.")
		return
	}

	var response []dto.IoTReadingResponse
	for _, r := range readings {
		response = append(response, dto.IoTReadingResponse{
			ID:         r.ID,
			GalpaoID:   r.GalpaoID,
			SensorTipo: r.SensorTipo,
			Valor:      r.Valor,
			Unidade:    r.Unidade,
			Timestamp:  r.Timestamp,
		})
	}

	meta := dto.NewPaginationMeta(page, perPage, total)
	dto.RespondSuccessWithPagination(c, response, meta)
}

// Latest godoc
// @Summary      Ultimas leituras IoT
// @Description  Retorna a ultima leitura de cada tipo de sensor do galpao
// @Tags         iot
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do galpao"
// @Success      200 {object} dto.SuccessResponse{data=dto.IoTLatestResponse}
// @Router       /galpoes/{id}/iot/latest [get]
func (h *IoTHandler) Latest(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
		return
	}

	galpao, err := galpaoAutorizado(c, userID)
	if err != nil {
		return
	}

	readings, err := h.iotRepo.FindLatestByGalpao(galpao.ID)
	if err != nil {
		h.logger.Error("Erro ao buscar ultimas leituras IoT", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao buscar ultimas leituras.")
		return
	}

	response := dto.IoTLatestResponse{
		GalpaoID: galpao.ID,
		Sensores: make([]dto.IoTReadingResponse, 0, len(readings)),
	}

	for _, r := range readings {
		response.Sensores = append(response.Sensores, dto.IoTReadingResponse{
			ID:         r.ID,
			GalpaoID:   r.GalpaoID,
			SensorTipo: r.SensorTipo,
			Valor:      r.Valor,
			Unidade:    r.Unidade,
			Timestamp:  r.Timestamp,
		})
	}

	dto.RespondSuccess(c, http.StatusOK, response)
}

// Historico godoc
// @Summary      Historico agregado IoT
// @Description  Retorna dados agregados por hora ou dia para graficos
// @Tags         iot
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do galpao"
// @Param        from query string true "Data/hora inicio (YYYY-MM-DDTHH:MM:SS)"
// @Param        to query string true "Data/hora fim (YYYY-MM-DDTHH:MM:SS)"
// @Param        intervalo query string true "Intervalo de agregacao (hora, dia)"
// @Success      200 {object} dto.SuccessResponse{data=dto.IoTHistoricoResponse}
// @Router       /galpoes/{id}/iot/historico [get]
func (h *IoTHandler) Historico(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
		return
	}

	galpao, err := galpaoAutorizado(c, userID)
	if err != nil {
		return
	}

	fromStr := c.Query("from")
	toStr := c.Query("to")
	intervalo := c.Query("intervalo")

	if fromStr == "" || toStr == "" {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Parametros 'from' e 'to' sao obrigatorios.")
		return
	}

	if intervalo == "" {
		intervalo = "hora"
	}
	if intervalo != "hora" && intervalo != "dia" {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Parametro 'intervalo' deve ser 'hora' ou 'dia'.")
		return
	}

	from, err := time.Parse("2006-01-02T15:04:05", fromStr)
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Parametro 'from' invalido. Use formato YYYY-MM-DDTHH:MM:SS.")
		return
	}
	to, err := time.Parse("2006-01-02T15:04:05", toStr)
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Parametro 'to' invalido. Use formato YYYY-MM-DDTHH:MM:SS.")
		return
	}

	// IOT-018: intervalo maximo (90 dias por hora, 1 ano por dia).
	maxRange := 90 * 24 * time.Hour
	if intervalo == "dia" {
		maxRange = 366 * 24 * time.Hour
	}
	if !to.After(from) || to.Sub(from) > maxRange {
		dto.RespondError(c, http.StatusBadRequest, "BAD_REQUEST", "Periodo invalido: 'to' deve ser depois de 'from' e o intervalo maximo e de 90 dias (hora) ou 1 ano (dia).")
		return
	}

	agregados, err := h.iotRepo.FindAgregado(galpao.ID, from, to, intervalo)
	if err != nil {
		h.logger.Error("Erro ao buscar historico agregado IoT", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao buscar historico agregado.")
		return
	}

	response := dto.IoTHistoricoResponse{
		GalpaoID:  galpao.ID,
		Intervalo: intervalo,
		Dados:     make([]dto.IoTAgregadoItem, 0, len(agregados)),
	}

	for _, a := range agregados {
		response.Dados = append(response.Dados, dto.IoTAgregadoItem{
			Periodo:    a.Periodo,
			SensorTipo: a.SensorTipo,
			Media:      a.Media,
			Minimo:     a.Minimo,
			Maximo:     a.Maximo,
			Contagem:   a.Contagem,
		})
	}

	dto.RespondSuccess(c, http.StatusOK, response)
}
