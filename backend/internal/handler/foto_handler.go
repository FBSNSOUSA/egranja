package handler

import (
	"errors"
	"log/slog"
	"net/http"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// FotoHandler define a foto de perfil e a foto da granja. A foto e uma midia
// ja enviada (POST /upload ou /midias/presign com contexto perfil ou granja);
// aqui so se grava o midia_id. A URL sai de GET /midias/:id (15 min).
type FotoHandler struct {
	db     *gorm.DB
	midias *service.MidiaService
	logger *slog.Logger
}

// NewFotoHandler cria o handler.
func NewFotoHandler(db *gorm.DB, midias *service.MidiaService, logger *slog.Logger) *FotoHandler {
	return &FotoHandler{db: db, midias: midias, logger: logger}
}

// FotoRequest aponta a midia da foto; midia_id nulo remove a foto.
type FotoRequest struct {
	MidiaID *uuid.UUID `json:"midia_id"`
}

func (h *FotoHandler) validar(c *gin.Context, req FotoRequest, alvo service.AlvoMidia, uid uuid.UUID, contexto string) bool {
	if req.MidiaID == nil {
		return true
	}
	err := h.midias.Validar(c.Request.Context(), []uuid.UUID{*req.MidiaID}, alvo, uid, contexto)
	switch {
	case errors.Is(err, service.ErrMidiaReferencia):
		dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation,
			"A foto precisa ser uma midia ativa enviada com o contexto "+contexto+".",
			dto.ErrorDetail{Field: "midia_id", Message: "midia invalida"})
		return false
	case err != nil:
		h.logger.Error("erro ao validar a foto", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao salvar a foto.")
		return false
	}
	return true
}

// FotoPerfil godoc
// @Summary      Define ou remove a foto de perfil
// @Tags         auth
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        body body FotoRequest true "midia_id (contexto perfil) ou null"
// @Router       /auth/profile/foto [put]
func (h *FotoHandler) FotoPerfil(c *gin.Context) {
	uid, ok := userIDFrom(c)
	if !ok {
		return
	}
	var req FotoRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisicao invalido.")
		return
	}
	if !h.validar(c, req, service.AlvoMidia{}, uid, service.ContextoPerfil) {
		return
	}
	if err := h.db.WithContext(c.Request.Context()).Model(&model.Usuario{}).Where("id = ?", uid).
		Update("foto_midia_id", req.MidiaID).Error; err != nil {
		h.logger.Error("erro ao salvar a foto de perfil", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao salvar a foto.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{"foto_midia_id": req.MidiaID})
}

// FotoGranja godoc
// @Summary      Define ou remove a foto da granja
// @Tags         granjas
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID da granja"
// @Param        body body FotoRequest true "midia_id (contexto granja) ou null"
// @Router       /granjas/{id}/foto [put]
func (h *FotoHandler) FotoGranja(c *gin.Context) {
	granja, _, err := granjaAutorizada(c)
	if err != nil {
		return
	}
	uid, ok := userIDFrom(c)
	if !ok {
		return
	}
	var req FotoRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisicao invalido.")
		return
	}
	if !h.validar(c, req, service.AlvoMidia{GranjaID: &granja.ID}, uid, service.ContextoGranja) {
		return
	}
	if err := h.db.WithContext(c.Request.Context()).Model(&model.Granja{}).Where("id = ?", granja.ID).
		Update("foto_midia_id", req.MidiaID).Error; err != nil {
		h.logger.Error("erro ao salvar a foto da granja", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao salvar a foto.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{"foto_midia_id": req.MidiaID})
}
