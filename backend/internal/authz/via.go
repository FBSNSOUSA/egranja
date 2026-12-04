package authz

import (
	"context"
	"log/slog"

	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// Escopo de terminal (P3-D, L7): o token curto emitido ao operador no tablet e
// preso a um galpao. O middleware de rota grava o galpao no contexto da
// requisicao e todo caminho de autorizacao abaixo (Galpao, Lote e, por
// consequencia, o sync) passa a recusar recursos de outro galpao.
type escopoKey struct{}

// ComEscopoGalpao devolve um contexto restrito ao galpao.
func ComEscopoGalpao(ctx context.Context, galpaoID uuid.UUID) context.Context {
	return context.WithValue(ctx, escopoKey{}, galpaoID)
}

// EscopoGalpao devolve o galpao do escopo, quando ha.
func EscopoGalpao(ctx context.Context) (uuid.UUID, bool) {
	id, ok := ctx.Value(escopoKey{}).(uuid.UUID)
	return id, ok
}

func foraDoEscopo(ctx context.Context, galpaoID uuid.UUID) bool {
	if id, ok := EscopoGalpao(ctx); ok {
		return id != galpaoID
	}
	return false
}

// idVia executa a SQL (um uuid, parametro :id) e devolve o resultado.
func (a *Authorizer) idVia(c *gin.Context, query string, log *slog.Logger) (uuid.UUID, bool) {
	id, ok := paramUUID(c, "id")
	if !ok {
		return uuid.Nil, false
	}
	var out uuid.UUID
	if err := a.db.WithContext(c.Request.Context()).Raw(query, id).Row().Scan(&out); err != nil || out == uuid.Nil {
		// Sem linha (ou excluida): 404, sem revelar nada.
		Respond(c, ErrNotFound, log)
		return uuid.Nil, false
	}
	return out, true
}

// ViaGranja autoriza um recurso cujo :id e de uma tabela filha de granja. A
// consulta recebe o :id e devolve o granja_id (ex.: SELECT granja_id FROM
// caixa_lancamentos WHERE id = ? AND deleted_at IS NULL).
func (a *Authorizer) ViaGranja(act Action, log *slog.Logger, query string) gin.HandlerFunc {
	return func(c *gin.Context) {
		uid, ok := currentUser(c)
		if !ok {
			return
		}
		granjaID, ok := a.idVia(c, query, log)
		if !ok {
			return
		}
		g, d, err := a.Granja(c.Request.Context(), uid, granjaID, act)
		if err != nil {
			Respond(c, err, log)
			return
		}
		c.Set(ctxGranja, g)
		c.Set(ctxDecision, d)
		c.Next()
	}
}

// ViaGalpao autoriza um recurso cujo :id e de uma tabela filha de galpao.
func (a *Authorizer) ViaGalpao(act Action, log *slog.Logger, query string) gin.HandlerFunc {
	return func(c *gin.Context) {
		uid, ok := currentUser(c)
		if !ok {
			return
		}
		galpaoID, ok := a.idVia(c, query, log)
		if !ok {
			return
		}
		g, d, err := a.Galpao(c.Request.Context(), uid, galpaoID, act)
		if err != nil {
			Respond(c, err, log)
			return
		}
		c.Set(ctxGalpao, g)
		c.Set(ctxDecision, d)
		c.Next()
	}
}

// ViaLote autoriza um recurso cujo :id e de uma tabela filha de lote.
func (a *Authorizer) ViaLote(act Action, log *slog.Logger, query string) gin.HandlerFunc {
	return func(c *gin.Context) {
		uid, ok := currentUser(c)
		if !ok {
			return
		}
		loteID, ok := a.idVia(c, query, log)
		if !ok {
			return
		}
		l, d, err := a.Lote(c.Request.Context(), uid, loteID, act)
		if err != nil {
			Respond(c, err, log)
			return
		}
		c.Set(ctxLote, l)
		c.Set(ctxDecision, d)
		c.Next()
	}
}
