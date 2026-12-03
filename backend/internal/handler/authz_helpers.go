package handler

import (
	"errors"
	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// Os handlers nunca verificam posse por conta propria (ARQ-002, D11): o
// recurso do path e autorizado pelo middleware de internal/authz, registrado
// na rota em cmd/server, e os helpers abaixo apenas o leem do contexto.
// Se a rota estiver sem o middleware, a resposta e 500 (falha fechada).

var errSemAutorizacao = errors.New("rota sem middleware de autorizacao")

// WithAuthz injeta o autorizador usado para recursos que vem no corpo (galpao_id).
func (h *LoteHandler) WithAuthz(az *authz.Authorizer) *LoteHandler { h.az = az; return h }

// WithAuthz injeta o autorizador usado para recursos que vem no corpo (granja_id).
func (h *GalpaoHandler) WithAuthz(az *authz.Authorizer) *GalpaoHandler { h.az = az; return h }

// WithAuthz injeta o autorizador usado em /mensagens/:mid.
func (h *MensagemHandler) WithAuthz(az *authz.Authorizer) *MensagemHandler { h.az = az; return h }

// getLoteAutenticadoHelper devolve o lote autorizado pela rota. Os parametros
// extras sao mantidos por compatibilidade com as chamadas existentes e ignorados.
func getLoteAutenticadoHelper(c *gin.Context, _ *repository.LoteRepository, _ uuid.UUID, _ *slog.Logger, _ ...*repository.GranjaColaboradorRepository) (*model.Lote, error) {
	return loteAutorizado(c, uuid.Nil)
}

// loteAutorizado devolve o lote autorizado pela rota (authz.LoteParam).
func loteAutorizado(c *gin.Context, _ uuid.UUID) (*model.Lote, error) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return nil, errSemAutorizacao
	}
	return l, nil
}

// loteIDAutorizado devolve so o ID do lote autorizado.
func loteIDAutorizado(c *gin.Context, userID uuid.UUID) (uuid.UUID, error) {
	l, err := loteAutorizado(c, userID)
	if err != nil {
		return uuid.Nil, err
	}
	return l.ID, nil
}

// galpaoAutorizado devolve o galpao autorizado pela rota (authz.GalpaoParam).
func galpaoAutorizado(c *gin.Context, _ uuid.UUID) (*model.Galpao, error) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return nil, errSemAutorizacao
	}
	return g, nil
}

// granjaGerenciavel confirma que a rota autorizou esta granja com a acao Manage.
func granjaGerenciavel(c *gin.Context, granja *model.Granja) bool {
	g, ok := authz.GranjaFrom(c)
	d, _ := authz.DecisionFrom(c)
	return ok && g.ID == granja.ID && d.Can(authz.Manage)
}

// granjaAutorizada devolve a granja autorizada pela rota (authz.GranjaParam).
func granjaAutorizada(c *gin.Context) (*model.Granja, authz.Decision, error) {
	g, ok := authz.GranjaFrom(c)
	d, _ := authz.DecisionFrom(c)
	if !ok {
		authz.Missing(c)
		return nil, d, errSemAutorizacao
	}
	return g, d, nil
}
