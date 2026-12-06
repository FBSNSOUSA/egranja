package authz

import (
	"context"
	"errors"
	"log/slog"
	"net/http"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

const (
	ctxLote     = "authz.lote"
	ctxGalpao   = "authz.galpao"
	ctxGranja   = "authz.granja"
	ctxDecision = "authz.decision"
)

// Respond traduz um erro de autorizacao para a resposta HTTP padrao.
func Respond(c *gin.Context, err error, logger *slog.Logger) {
	var eb *EscritaBloqueadaError
	var el *LimiteGalpoesError
	switch {
	case errors.As(err, &eb):
		c.AbortWithStatusJSON(http.StatusPaymentRequired, dto.NewError(CodeEscritaBloqueada, eb.Mensagem,
			map[string]interface{}{"situacao": eb.Situacao, "rota": "/conta/plano"}))
	case errors.As(err, &el):
		c.AbortWithStatusJSON(http.StatusPaymentRequired, dto.NewError(CodeLimiteGalpoes, el.Mensagem,
			map[string]interface{}{"limite": el.Limite, "em_uso": el.EmUso, "plano_atual": el.PlanoAtual,
				"plano_sugerido": el.Sugerido, "rota": "/conta/plano"}))
	case errors.Is(err, ErrNotFound):
		dto.AbortError(c, http.StatusNotFound, dto.CodeNotFound, "Recurso não encontrado.")
	case errors.Is(err, ErrForbidden):
		dto.AbortError(c, http.StatusForbidden, dto.CodeForbidden, "Você não tem permissão para esta ação.")
	default:
		if logger != nil {
			logger.Error("erro ao verificar autorizacao", slog.Any("error", err))
		}
		dto.AbortError(c, http.StatusInternalServerError, dto.CodeInternal, "Erro ao verificar permissão.")
	}
}

// Codigos de erro da cobranca (D88, D89).
const (
	CodeEscritaBloqueada = "ESCRITA_BLOQUEADA"
	CodeLimiteGalpoes    = "LIMITE_GALPOES"
)

// reqCtx devolve o contexto da requisicao, marcado como leitura em GET/HEAD.
func reqCtx(c *gin.Context) context.Context {
	ctx := c.Request.Context()
	if c.Request.Method == http.MethodGet || c.Request.Method == http.MethodHead {
		ctx = SomenteLeitura(ctx)
	}
	return ctx
}

func paramUUID(c *gin.Context, name string) (uuid.UUID, bool) {
	id, err := uuid.Parse(c.Param(name))
	if err != nil {
		dto.AbortError(c, http.StatusBadRequest, dto.CodeBadRequest, "Identificador inválido na rota.")
		return uuid.Nil, false
	}
	return id, true
}

func currentUser(c *gin.Context) (uuid.UUID, bool) {
	uid, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.AbortError(c, http.StatusUnauthorized, dto.CodeUnauthorized, "Usuário não autenticado.")
	}
	return uid, ok
}

// LoteParam autoriza o lote do parametro :id para a acao e o guarda no contexto.
func (a *Authorizer) LoteParam(act Action, logger *slog.Logger) gin.HandlerFunc {
	return func(c *gin.Context) {
		uid, ok := currentUser(c)
		if !ok {
			return
		}
		id, ok := paramUUID(c, "id")
		if !ok {
			return
		}
		lote, d, err := a.Lote(reqCtx(c), uid, id, act)
		if err != nil {
			Respond(c, err, logger)
			return
		}
		c.Set(ctxLote, lote)
		c.Set(ctxDecision, d)
		c.Next()
	}
}

// GalpaoParam autoriza o galpao do parametro :id.
func (a *Authorizer) GalpaoParam(act Action, logger *slog.Logger) gin.HandlerFunc {
	return func(c *gin.Context) {
		uid, ok := currentUser(c)
		if !ok {
			return
		}
		id, ok := paramUUID(c, "id")
		if !ok {
			return
		}
		g, d, err := a.Galpao(reqCtx(c), uid, id, act)
		if err != nil {
			Respond(c, err, logger)
			return
		}
		c.Set(ctxGalpao, g)
		c.Set(ctxDecision, d)
		c.Next()
	}
}

// GranjaParam autoriza a granja do parametro :id.
func (a *Authorizer) GranjaParam(act Action, logger *slog.Logger) gin.HandlerFunc {
	return func(c *gin.Context) {
		uid, ok := currentUser(c)
		if !ok {
			return
		}
		id, ok := paramUUID(c, "id")
		if !ok {
			return
		}
		g, d, err := a.Granja(reqCtx(c), uid, id, act)
		if err != nil {
			Respond(c, err, logger)
			return
		}
		c.Set(ctxGranja, g)
		c.Set(ctxDecision, d)
		c.Next()
	}
}

// LoteFrom devolve o lote autorizado pelo middleware.
func LoteFrom(c *gin.Context) (*model.Lote, bool) {
	v, ok := c.Get(ctxLote)
	if !ok {
		return nil, false
	}
	l, ok := v.(*model.Lote)
	return l, ok
}

// GalpaoFrom devolve o galpao autorizado pelo middleware.
func GalpaoFrom(c *gin.Context) (*model.Galpao, bool) {
	v, ok := c.Get(ctxGalpao)
	if !ok {
		return nil, false
	}
	g, ok := v.(*model.Galpao)
	return g, ok
}

// GranjaFrom devolve a granja autorizada pelo middleware.
func GranjaFrom(c *gin.Context) (*model.Granja, bool) {
	v, ok := c.Get(ctxGranja)
	if !ok {
		return nil, false
	}
	g, ok := v.(*model.Granja)
	return g, ok
}

// DecisionFrom devolve a decisao calculada pelo middleware.
func DecisionFrom(c *gin.Context) (Decision, bool) {
	v, ok := c.Get(ctxDecision)
	if !ok {
		return Decision{}, false
	}
	d, ok := v.(Decision)
	return d, ok
}

// Missing responde 500 quando um handler protegido roda sem o middleware de
// autorizacao (falha fechada: erro de configuracao de rota nunca libera acesso).
func Missing(c *gin.Context) {
	dto.AbortError(c, http.StatusInternalServerError, dto.CodeInternal, "Rota sem verificacao de autorização.")
}
