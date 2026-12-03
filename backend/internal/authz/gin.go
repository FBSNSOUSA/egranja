package authz

import (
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
	switch {
	case errors.Is(err, ErrNotFound):
		dto.AbortError(c, http.StatusNotFound, dto.CodeNotFound, "Recurso nao encontrado.")
	case errors.Is(err, ErrForbidden):
		dto.AbortError(c, http.StatusForbidden, dto.CodeForbidden, "Voce nao tem permissao para esta acao.")
	default:
		if logger != nil {
			logger.Error("erro ao verificar autorizacao", slog.Any("error", err))
		}
		dto.AbortError(c, http.StatusInternalServerError, dto.CodeInternal, "Erro ao verificar permissao.")
	}
}

func paramUUID(c *gin.Context, name string) (uuid.UUID, bool) {
	id, err := uuid.Parse(c.Param(name))
	if err != nil {
		dto.AbortError(c, http.StatusBadRequest, dto.CodeBadRequest, "Identificador invalido na rota.")
		return uuid.Nil, false
	}
	return id, true
}

func currentUser(c *gin.Context) (uuid.UUID, bool) {
	uid, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.AbortError(c, http.StatusUnauthorized, dto.CodeUnauthorized, "Usuario nao autenticado.")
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
		lote, d, err := a.Lote(c.Request.Context(), uid, id, act)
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
		g, d, err := a.Galpao(c.Request.Context(), uid, id, act)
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
		g, d, err := a.Granja(c.Request.Context(), uid, id, act)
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
	dto.AbortError(c, http.StatusInternalServerError, dto.CodeInternal, "Rota sem verificacao de autorizacao.")
}
