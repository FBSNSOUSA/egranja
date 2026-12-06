package handler

import (
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"strconv"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// IoTGatewayHandler: ingestao HTTP com API key, status dos sensores e
// cadastro de gateways (D45, IOT-010, IOT-011, REQ-008).
type IoTGatewayHandler struct {
	iot         *service.IoTService
	topicPrefix string
	logger      *slog.Logger
}

// NewIoTGatewayHandler cria o handler.
func NewIoTGatewayHandler(iot *service.IoTService, topicPrefix string, logger *slog.Logger) *IoTGatewayHandler {
	return &IoTGatewayHandler{iot: iot, topicPrefix: topicPrefix, logger: logger}
}

// ReceberDados godoc
// @Summary      Recebe leituras de um gateway
// @Description  Autenticado pela API key do gateway (X-API-Key). So aceita o galpao do proprio gateway.
// @Tags         iot
// @Accept       json
// @Produce      json
// @Param        X-API-Key header string true "API key do gateway"
// @Param        id path string true "ID do galpao"
// @Success      202 {object} dto.SuccessResponse{data=service.ResultadoIngestao}
// @Router       /iot/{id}/dados [post]
func (h *IoTGatewayHandler) ReceberDados(c *gin.Context) {
	key := c.GetHeader("X-API-Key")
	if key == "" {
		dto.RespondUnauthorized(c, "Informe a API key do gateway no header X-API-Key.")
		return
	}
	gw, err := h.iot.AutenticarGateway(c.Request.Context(), key)
	if err != nil {
		if errors.Is(err, service.ErrGatewayNaoExiste) {
			dto.RespondError(c, http.StatusUnauthorized, dto.CodeUnauthorized, "API key inválida ou gateway desativado.")
			return
		}
		h.logger.Error("erro ao autenticar gateway", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao autenticar gateway.")
		return
	}
	galpaoID, err := uuid.Parse(c.Param("id"))
	if err != nil || galpaoID != gw.GalpaoID {
		dto.RespondError(c, http.StatusForbidden, dto.CodeForbidden, "Este gateway não pode enviar dados para este galpão.")
		return
	}
	raw, err := io.ReadAll(io.LimitReader(c.Request.Body, 16<<10))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo inválido.")
		return
	}
	var p service.SensorPayload
	if err := json.Unmarshal(raw, &p); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "JSON inválido.")
		return
	}
	res, err := h.iot.Ingerir(c.Request.Context(), gw.GalpaoID, &gw.ID, p)
	if err != nil {
		dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, err.Error())
		return
	}
	dto.RespondSuccess(c, http.StatusAccepted, res)
}

// Status godoc
// @Summary      Status dos sensores, gateways e alertas abertos do galpao
// @Tags         iot
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do galpao"
// @Router       /iot/{id}/status [get]
func (h *IoTGatewayHandler) Status(c *gin.Context) {
	g, err := galpaoAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	st, err := h.iot.Status(c.Request.Context(), g.ID)
	if err != nil {
		h.logger.Error("erro ao buscar status IoT", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao buscar status dos sensores.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, st)
}

// ListarGateways godoc
// @Summary      Lista os gateways do galpao
// @Tags         iot
// @Security     BearerAuth
// @Router       /galpoes/{id}/iot/gateways [get]
func (h *IoTGatewayHandler) ListarGateways(c *gin.Context) {
	g, err := galpaoAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	gs, err := h.iot.ListarGateways(c.Request.Context(), g.ID)
	if err != nil {
		dto.RespondInternalError(c, "Erro ao listar gateways.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gs)
}

// CriarGateway godoc
// @Summary      Cadastra gateway (devolve API key e senha MQTT uma unica vez)
// @Tags         iot
// @Accept       json
// @Security     BearerAuth
// @Router       /galpoes/{id}/iot/gateways [post]
func (h *IoTGatewayHandler) CriarGateway(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	g, err := galpaoAutorizado(c, userID)
	if err != nil {
		return
	}
	var req struct {
		Nome string `json:"nome"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo inválido.")
		return
	}
	cred, err := h.iot.CriarGateway(c.Request.Context(), g.ID, req.Nome, userID, h.topicPrefix)
	if err != nil {
		if errors.Is(err, service.ErrGatewayNome) {
			dto.RespondError(c, http.StatusConflict, dto.CodeConflict, err.Error())
			return
		}
		h.logger.Error("erro ao criar gateway", slog.Any("error", err))
		dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, err.Error())
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, cred)
}

// RotacionarChave godoc
// @Summary      Gera nova API key do gateway
// @Tags         iot
// @Security     BearerAuth
// @Router       /galpoes/{id}/iot/gateways/{gid}/rotacionar [post]
func (h *IoTGatewayHandler) RotacionarChave(c *gin.Context) {
	g, err := galpaoAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	gid, err := uuid.Parse(c.Param("gid"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID do gateway inválido.")
		return
	}
	key, err := h.iot.RotacionarChave(c.Request.Context(), g.ID, gid)
	if err != nil {
		if errors.Is(err, service.ErrGatewayNaoExiste) {
			dto.RespondNotFound(c, "Gateway não encontrado.")
			return
		}
		dto.RespondInternalError(c, "Erro ao rotacionar a chave.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{"api_key": key})
}

// RevogarGateway godoc
// @Summary      Desativa o gateway e remove a credencial MQTT
// @Tags         iot
// @Security     BearerAuth
// @Router       /galpoes/{id}/iot/gateways/{gid} [delete]
func (h *IoTGatewayHandler) RevogarGateway(c *gin.Context) {
	g, err := galpaoAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	gid, err := uuid.Parse(c.Param("gid"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID do gateway inválido.")
		return
	}
	if err := h.iot.RevogarGateway(c.Request.Context(), g.ID, gid); err != nil {
		if errors.Is(err, service.ErrGatewayNaoExiste) {
			dto.RespondNotFound(c, "Gateway não encontrado.")
			return
		}
		dto.RespondInternalError(c, "Erro ao revogar o gateway.")
		return
	}
	c.Status(http.StatusNoContent)
}

// ConfigurarSensor godoc
// @Summary      Ajusta o intervalo esperado do sensor (deteccao de offline)
// @Tags         iot
// @Security     BearerAuth
// @Router       /galpoes/{id}/iot/sensores/{tipo} [patch]
func (h *IoTGatewayHandler) ConfigurarSensor(c *gin.Context) {
	g, err := galpaoAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	var req struct {
		IntervaloEsperadoS int `json:"intervalo_esperado_s"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo inválido.")
		return
	}
	sn, err := h.iot.ConfigurarSensor(c.Request.Context(), g.ID, c.Param("tipo"), req.IntervaloEsperadoS)
	if err != nil {
		dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, err.Error())
		return
	}
	dto.RespondSuccess(c, http.StatusOK, sn)
}

// parseLimit le ?limit= com teto.
func parseLimit(c *gin.Context, def, max int) int {
	n, err := strconv.Atoi(c.Query("limit"))
	if err != nil || n <= 0 {
		return def
	}
	if n > max {
		return max
	}
	return n
}
