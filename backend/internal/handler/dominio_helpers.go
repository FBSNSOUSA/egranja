package handler

import (
	"errors"
	"log/slog"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
)

// Regras de dominio dos registros diarios (DOM-016, P2-A). Os handlers de
// registro recebem o IndicadoresService por WithDominio e chamam
// validarRegistro antes de gravar.

// WithDominio injeta as regras de dominio no handler de pesagens.
func (h *PesagemHandler) WithDominio(s *service.IndicadoresService) *PesagemHandler {
	h.dominio = s
	return h
}

// WithDominio injeta as regras de dominio no handler de mortalidade.
func (h *MortalidadeHandler) WithDominio(s *service.IndicadoresService) *MortalidadeHandler {
	h.dominio = s
	return h
}

// WithDominio injeta as regras de dominio no handler de agua.
func (h *AguaHandler) WithDominio(s *service.IndicadoresService) *AguaHandler {
	h.dominio = s
	return h
}

// WithDominio injeta as regras de dominio no handler de racao.
func (h *RacaoHandler) WithDominio(s *service.IndicadoresService) *RacaoHandler {
	h.dominio = s
	return h
}

// respondErroDominio traduz service.ErroDominio para o formato padrao. Devolve
// false se err nao for de dominio (o chamador trata como erro interno).
func respondErroDominio(c *gin.Context, err error) bool {
	var ed *service.ErroDominio
	if errors.As(err, &ed) {
		dto.RespondErrorDetails(c, ed.Status, ed.Code, ed.Message, ed.Details)
		return true
	}
	return false
}

// validarRegistro aplica lote ativo e data valida; responde e devolve false
// se a regra falhar.
func validarRegistro(c *gin.Context, s *service.IndicadoresService, lote *model.Lote, data time.Time, logger *slog.Logger) bool {
	if s == nil {
		return true
	}
	if err := s.ValidarRegistro(lote, data); err != nil {
		if !respondErroDominio(c, err) {
			logger.Error("erro ao validar registro", slog.Any("error", err))
			dto.RespondInternalError(c, "Erro ao validar o registro.")
		}
		return false
	}
	return true
}
