package handler

import (
	"errors"
	"log/slog"
	"net/http"
	"strings"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
)

// IAHandler expoe o assistente de IA do lote, sobre o Registro de
// Provedores (D40). O lote vem autorizado pelo middleware de authz.
type IAHandler struct {
	ia     *service.IAService
	iaRepo *repository.IARepository
	logger *slog.Logger
}

// NewIAHandler cria o handler.
func NewIAHandler(ia *service.IAService, iaRepo *repository.IARepository, logger *slog.Logger) *IAHandler {
	return &IAHandler{ia: ia, iaRepo: iaRepo, logger: logger}
}

// RespondIAError traduz os erros do registro para o formato padrao.
func RespondIAError(c *gin.Context, logger *slog.Logger, err error) {
	switch {
	case errors.Is(err, ai.ErrLimiteDiario):
		dto.RespondError(c, http.StatusTooManyRequests, "IA_LIMITE_DIARIO", "Limite diário de consultas a IA atingido. Tente novamente amanhã.")
	case errors.Is(err, ai.ErrConsentimentoNecessario):
		dto.RespondError(c, http.StatusPreconditionRequired, "CONSENTIMENTO_NECESSARIO",
			"Para usar a IA com provedores externos e preciso aceitar o envio de dados do lote a esses provedores (Privacidade).")
	case errors.Is(err, ai.ErrSafety):
		dto.RespondError(c, http.StatusUnprocessableEntity, "IA_RECUSOU", "O provedor de IA recusou responder a este pedido.")
	case errors.Is(err, ai.ErrBadRequest):
		dto.RespondError(c, http.StatusUnprocessableEntity, "IA_REQUISICAO_INVALIDA", "O provedor de IA rejeitou o pedido.")
	case errors.Is(err, ai.ErrSemProvedor):
		dto.RespondError(c, http.StatusServiceUnavailable, "IA_INDISPONIVEL", "O assistente de IA ainda não está configurado. Fale com o suporte do Granjex.")
	case errors.Is(err, ai.ErrTimeout):
		dto.RespondError(c, http.StatusGatewayTimeout, "IA_TEMPO_ESGOTADO", "A IA demorou demais para responder. Tente de novo em instantes.")
	case errors.Is(err, ai.ErrRateLimited), errors.Is(err, ai.ErrQuota):
		dto.RespondError(c, http.StatusServiceUnavailable, "IA_INDISPONIVEL", "O serviço de IA atingiu o limite de uso por agora. Tente de novo mais tarde.")
	case errors.Is(err, ai.ErrUnavailable), errors.Is(err, service.ErrIAInvalida):
		dto.RespondError(c, http.StatusServiceUnavailable, "IA_INDISPONIVEL", "Assistente de IA indisponível no momento. Tente mais tarde.")
	default:
		logger.Error("erro no assistente de IA", slog.String("error", ai.Sanitize(err.Error())))
		dto.RespondInternalError(c, "Erro ao consultar o assistente de IA.")
	}
}

// Consultar godoc
// @Summary  Pergunta ao assistente de IA com o contexto do lote
// @Router   /lotes/{id}/ia/consultar [post]
func (h *IAHandler) Consultar(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return
	}
	var req dto.IAConsultaRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	req.Pergunta = strings.TrimSpace(req.Pergunta)
	if n := len([]rune(req.Pergunta)); n < 3 || n > 2000 {
		dto.RespondValidationError(c, []dto.ErrorDetail{{Field: "pergunta", Message: "A pergunta deve ter entre 3 e 2000 caracteres."}})
		return
	}
	res, err := h.ia.Consultar(c.Request.Context(), userID, lote, req.Pergunta)
	if err != nil {
		RespondIAError(c, h.logger, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, res)
}

// Analisar godoc
// @Summary  Analise proativa do lote (cache de 24 h; ?forcar=true ignora o cache)
// @Router   /lotes/{id}/ia/analisar [post]
func (h *IAHandler) Analisar(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return
	}
	res, err := h.ia.Analisar(c.Request.Context(), userID, lote, c.Query("forcar") == "true")
	if err != nil {
		RespondIAError(c, h.logger, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, res)
}

// Status godoc
// @Summary  Disponibilidade, provedores externos (aviso LGPD) e cota do dia
// @Router   /lotes/{id}/ia/status [get]
func (h *IAHandler) Status(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return
	}
	st, err := h.ia.Status(c.Request.Context(), userID, lote)
	if err != nil {
		h.logger.Error("erro ao obter status da IA", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao obter o status da IA.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, st)
}

// Historico godoc
// @Summary  Historico de interacoes com a IA no lote
// @Router   /lotes/{id}/ia/historico [get]
func (h *IAHandler) Historico(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return
	}
	page, perPage := dto.ParsePagination(c)
	interacoes, total, err := h.iaRepo.FindByLoteID(lote.ID, page, perPage)
	if err != nil {
		h.logger.Error("erro ao buscar historico de IA", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao buscar histórico de interacoes.")
		return
	}
	out := make([]dto.IAInteracaoResponse, 0, len(interacoes))
	for _, i := range interacoes {
		pergunta := ""
		if i.PromptResumo != nil {
			pergunta = *i.PromptResumo
		}
		tokens := 0
		if i.TokensUsados != nil {
			tokens = *i.TokensUsados
		}
		out = append(out, dto.IAInteracaoResponse{
			ID: i.ID, Pergunta: pergunta, Resposta: i.Resposta, Tipo: i.Tipo, Modelo: i.Modelo, Tokens: tokens, CreatedAt: i.CreatedAt,
		})
	}
	dto.RespondSuccessWithPagination(c, out, dto.NewPaginationMeta(page, perPage, total))
}
