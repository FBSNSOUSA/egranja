package handler

import (
	"bytes"
	"encoding/csv"
	"fmt"
	"log/slog"
	"net/http"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
)

// Ficha do lote, pagina 2 (Onda B1): grade semanal de mortalidade, balanco
// de racao e pesagem planejada x realizada.

func (h *RelatorioHandler) loteDaRota(c *gin.Context) (*model.Lote, bool) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return nil, false
	}
	lote, err := getLoteAutenticadoHelper(c, h.loteRepo, userID, h.logger)
	if err != nil {
		return nil, false
	}
	return lote, true
}

// MortalidadeSemanal godoc
// @Summary      Grade semanal de mortalidade (ficha do lote)
// @Description  Semanas 1..9 (ou mais) x dias 1..7 x tipo de morte (natural, eliminado locomotor, refugo/caquetico, outros), com total da semana, acumulado e % semanal sobre as aves alojadas (D111). formato=csv devolve o CSV.
// @Tags         relatorios
// @Produce      json,text/csv
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        formato query string false "json ou csv" default(json)
// @Success      200 {object} dto.SuccessResponse{data=service.GradeMortalidade}
// @Router       /lotes/{id}/relatorio/mortalidade-semanal [get]
func (h *RelatorioHandler) MortalidadeSemanal(c *gin.Context) {
	lote, ok := h.loteDaRota(c)
	if !ok {
		return
	}
	g, err := h.relatorioService.MortalidadeSemanal(lote)
	if err != nil {
		h.logger.Error("Erro ao montar a grade de mortalidade", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao gerar a ficha de mortalidade.")
		return
	}
	if c.Query("formato") == "csv" || c.Query("format") == "csv" {
		var buf bytes.Buffer
		buf.WriteString("\xEF\xBB\xBF") // BOM: o Excel abre com acentos
		w := csv.NewWriter(&buf)
		w.Comma = ';'
		_ = w.WriteAll(service.GradeMortalidadeCSV(*g))
		c.Header("Content-Disposition", fmt.Sprintf("attachment; filename=mortalidade_semanal_%s.csv", lote.ID.String()[:8]))
		c.Data(http.StatusOK, "text/csv; charset=utf-8", buf.Bytes())
		return
	}
	dto.RespondSuccess(c, http.StatusOK, g)
}

// PlanoPesagem godoc
// @Summary      Pesagem planejada x realizada (ficha do lote)
// @Description  Idades programadas do perfil (leve ou pesado, D115) com a pesagem vinculada, peso medio, aves e CA (fallback pelo estoque quando falta consumo diario, D116).
// @Tags         relatorios
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Success      200 {object} dto.SuccessResponse{data=service.PlanoPesagemRelatorio}
// @Router       /lotes/{id}/relatorio/pesagem-programada [get]
func (h *RelatorioHandler) PlanoPesagem(c *gin.Context) {
	lote, ok := h.loteDaRota(c)
	if !ok {
		return
	}
	rel, err := h.relatorioService.PlanoPesagem(lote)
	if err != nil {
		h.logger.Error("Erro ao montar o plano de pesagem", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao gerar a pesagem programada.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, rel)
}

// BalancoRacao godoc
// @Summary      Balanco de racao (ficha do lote)
// @Description  Frangos para consumo proprio, sobra do lote anterior, total recebido, total consumido, sobra deste lote, inicio da racao final e as tabelas de racao recebida e entre criadores (D112).
// @Tags         racao
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Success      200 {object} dto.SuccessResponse{data=service.BalancoRacao}
// @Router       /lotes/{id}/racao/balanco [get]
func (h *RelatorioHandler) BalancoRacao(c *gin.Context) {
	lote, ok := h.loteDaRota(c)
	if !ok {
		return
	}
	b, err := h.relatorioService.BalancoRacao(lote)
	if err != nil {
		h.logger.Error("Erro ao montar o balanco de racao", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao gerar o balanço de ração.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, b)
}
