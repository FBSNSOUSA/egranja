package handler

import (
	"log/slog"
	"net/http"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/gin-gonic/gin"
	"gorm.io/gorm"
)

// CausasHandler expoe a lista unica de causas de mortalidade (D25, DOM-006).
type CausasHandler struct {
	db     *gorm.DB
	logger *slog.Logger
}

// NewCausasHandler cria o handler.
func NewCausasHandler(db *gorm.DB, logger *slog.Logger) *CausasHandler {
	return &CausasHandler{db: db, logger: logger}
}

// List godoc
// @Summary      Causas de mortalidade
// @Description  Lista unica e ordenada. Categoria "eliminacao" (refugo, descarte) e registrada separadamente e entra na mortalidade total.
// @Tags         mortalidade
// @Produce      json
// @Security     BearerAuth
// @Success      200 {object} dto.SuccessResponse{data=[]dto.CausaMortalidadeResponse}
// @Router       /causas-mortalidade [get]
func (h *CausasHandler) List(c *gin.Context) {
	var causas []dto.CausaMortalidadeResponse
	err := h.db.WithContext(c.Request.Context()).
		Raw(`SELECT codigo, nome, categoria FROM causas_mortalidade WHERE ativo ORDER BY ordem`).Scan(&causas).Error
	if err != nil {
		h.logger.Error("Erro ao listar causas de mortalidade", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao listar causas de mortalidade.")
		return
	}
	if causas == nil {
		causas = []dto.CausaMortalidadeResponse{}
	}
	dto.RespondSuccess(c, http.StatusOK, causas)
}
