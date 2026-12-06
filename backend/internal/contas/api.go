package contas

import (
	"log/slog"
	"net/http"

	"github.com/FBSNSOUSA/egranja/backend/internal/cobranca"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// API expoe as rotas de contas.
type API struct {
	S       *Service
	Auth    *service.AuthService
	Log     *slog.Logger
	Contato string // e-mail de contato do termo
}

func (a *API) responder(c *gin.Context, err error) {
	if e, ok := cobranca.ComoErro(err); ok {
		dto.RespondErrorDetails(c, e.Status, e.Code, e.Message, e.Details)
		return
	}
	a.Log.Error("erro em contas", slog.String("rota", c.FullPath()), slog.Any("error", err))
	dto.RespondInternalError(c, "Erro interno ao processar a solicitação.")
}

func meta(c *gin.Context) Meta { return Meta{IP: c.ClientIP(), UserAgent: c.GetHeader("User-Agent")} }

func usuario(c *gin.Context) uuid.UUID {
	id, _ := middleware.GetUserIDFromContext(c)
	return id
}

func param(c *gin.Context, nome string) (uuid.UUID, bool) {
	id, err := uuid.Parse(c.Param(nome))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Identificador inválido na rota.")
		return uuid.Nil, false
	}
	return id, true
}

// RotasPublicas: termo de uso e convites (sem JWT). lim limita o aceite.
func (a *API) RotasPublicas(api *gin.RouterGroup, lim gin.HandlerFunc) {
	api.GET("/termos/uso", a.TermoUso)
	api.GET("/convites/:token", lim, a.Convite)
	api.POST("/convites/:token/aceitar", lim, a.AceitarConvite)
}

// Rotas registra as rotas autenticadas.
func (a *API) Rotas(p, adm *gin.RouterGroup) {
	tec := p.Group("/tecnico", middleware.RequireTipo(middleware.TipoTecnico))
	tec.GET("/cooperados", a.ListarCooperados)
	tec.POST("/cooperados", a.CriarCooperado)
	tec.POST("/cooperados/:pid/convite", a.ReenviarConvite)
	tec.DELETE("/cooperados/:pid/convite", a.RevogarConvite)

	prod := p.Group("/conta/tecnicos", middleware.RequireTipo(middleware.TipoProdutor))
	prod.GET("", a.Tecnicos)
	prod.PATCH("/:id", a.AlterarAcesso)
	prod.DELETE("/:id", a.RevogarTecnico)

	p.GET("/organizacoes", a.MinhasOrganizacoes)
	p.GET("/organizacoes/:id", a.Organizacao)
	p.GET("/organizacoes/:id/membros", a.membroDe(false, a.Membros))
	p.POST("/organizacoes/:id/membros", a.membroDe(true, a.AdicionarMembro))
	p.PATCH("/organizacoes/:id/membros/:uid", a.membroDe(true, a.AlterarPapel))
	p.DELETE("/organizacoes/:id/membros/:uid", a.membroDe(true, a.RemoverMembro))

	adm.GET("/organizacoes", a.AdminOrganizacoes)
	adm.POST("/organizacoes", a.AdminCriarOrganizacao)
	adm.PATCH("/organizacoes/:id", a.AdminAtualizarOrganizacao)
}

// OrgGestor atende cobranca.API.OrgGestor.
func (a *API) OrgGestor(c *gin.Context, orgID, userID uuid.UUID) (bool, bool) {
	papel := a.S.PapelNaOrganizacao(c.Request.Context(), orgID, userID)
	return papel == PapelGestor, papel != ""
}

func (a *API) membroDe(gestao bool, h func(*gin.Context, uuid.UUID)) gin.HandlerFunc {
	return func(c *gin.Context) {
		orgID, ok := param(c, "id")
		if !ok {
			return
		}
		gestor, membro := a.OrgGestor(c, orgID, usuario(c))
		if !membro {
			dto.RespondNotFound(c, "Recurso não encontrado.")
			return
		}
		if gestao && !gestor {
			dto.RespondForbidden(c, "Só o gestor da organização pode fazer isto.")
			return
		}
		h(c, orgID)
	}
}

// PosCadastro e o gancho do AuthHandler (aceites + teste do produtor).
func (a *API) PosCadastro(c *gin.Context, u dto.UsuarioInfo, req dto.RegisterRequest) error {
	return a.S.PosCadastro(c.Request.Context(), u.ID, u.Tipo, req.PlanoID, meta(c))
}

// PerfilExtra acrescenta as organizacoes ao perfil.
func (a *API) PerfilExtra(c *gin.Context, p *dto.ProfileResponse) {
	if orgs, err := a.S.OrganizacoesDoUsuario(c.Request.Context(), p.ID); err == nil {
		p.Organizacoes = orgs
	}
}

// TermoUso GET /termos/uso.
func (a *API) TermoUso(c *gin.Context) {
	dto.RespondSuccess(c, http.StatusOK, privacidade.NovoTermoUso(a.Contato))
}

// Convite GET /convites/:token.
func (a *API) Convite(c *gin.Context) {
	cv, err := a.S.Convite(c.Request.Context(), c.Param("token"))
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, cv)
}

type aceitarReq struct {
	Senha                   string `json:"senha"`
	AceitePrivacidadeVersao string `json:"aceite_privacidade_versao"`
	AceiteTermoUsoVersao    string `json:"aceite_termo_uso_versao"`
}

// AceitarConvite POST /convites/:token/aceitar: ativa e ja entra (tokens).
func (a *API) AceitarConvite(c *gin.Context) {
	var req aceitarReq
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	u, err := a.S.AceitarConvite(c.Request.Context(), c.Param("token"), req.Senha, req.AceitePrivacidadeVersao, req.AceiteTermoUsoVersao, meta(c))
	if err != nil {
		a.responder(c, err)
		return
	}
	resp, err := a.Auth.AbrirSessao(c.Request.Context(), u, service.SessionMeta{UserAgent: c.GetHeader("User-Agent")})
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, resp)
}

// ListarCooperados GET /tecnico/cooperados.
func (a *API) ListarCooperados(c *gin.Context) {
	out, err := a.S.ListarCooperados(c.Request.Context(), usuario(c))
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, out)
}

// CriarCooperado POST /tecnico/cooperados.
func (a *API) CriarCooperado(c *gin.Context) {
	var req NovoCooperado
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	coop, link, err := a.S.CriarCooperado(c.Request.Context(), usuario(c), req, meta(c))
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, gin.H{"cooperado": coop, "convite": link})
}

// ReenviarConvite POST /tecnico/cooperados/:pid/convite.
func (a *API) ReenviarConvite(c *gin.Context) {
	pid, ok := param(c, "pid")
	if !ok {
		return
	}
	l, err := a.S.ReenviarConvite(c.Request.Context(), usuario(c), pid)
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, l)
}

// RevogarConvite DELETE /tecnico/cooperados/:pid/convite.
func (a *API) RevogarConvite(c *gin.Context) {
	pid, ok := param(c, "pid")
	if !ok {
		return
	}
	if err := a.S.RevogarConvite(c.Request.Context(), usuario(c), pid); err != nil {
		a.responder(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}

// Tecnicos GET /conta/tecnicos.
func (a *API) Tecnicos(c *gin.Context) {
	out, err := a.S.TecnicosDoProdutor(c.Request.Context(), usuario(c))
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, out)
}

// AlterarAcesso PATCH /conta/tecnicos/:id.
func (a *API) AlterarAcesso(c *gin.Context) {
	tid, ok := param(c, "id")
	if !ok {
		return
	}
	var req struct {
		Acesso string `json:"acesso"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	out, err := a.S.AlterarAcesso(c.Request.Context(), usuario(c), tid, req.Acesso)
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, out)
}

// RevogarTecnico DELETE /conta/tecnicos/:id.
func (a *API) RevogarTecnico(c *gin.Context) {
	tid, ok := param(c, "id")
	if !ok {
		return
	}
	if err := a.S.RevogarTecnico(c.Request.Context(), usuario(c), tid); err != nil {
		a.responder(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}

// MinhasOrganizacoes GET /organizacoes.
func (a *API) MinhasOrganizacoes(c *gin.Context) {
	out, err := a.S.OrganizacoesDoUsuario(c.Request.Context(), usuario(c))
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, out)
}

// Organizacao GET /organizacoes/:id.
func (a *API) Organizacao(c *gin.Context) {
	id, ok := param(c, "id")
	if !ok {
		return
	}
	o, err := a.S.Organizacao(c.Request.Context(), id, usuario(c))
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, o)
}

// Membros GET /organizacoes/:id/membros.
func (a *API) Membros(c *gin.Context, org uuid.UUID) {
	out, err := a.S.Membros(c.Request.Context(), org)
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, out)
}

type membroReq struct {
	Email string `json:"email"`
	Papel string `json:"papel"`
}

// AdicionarMembro POST /organizacoes/:id/membros.
func (a *API) AdicionarMembro(c *gin.Context, org uuid.UUID) {
	var req membroReq
	if err := c.ShouldBindJSON(&req); err != nil || req.Email == "" {
		dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, "Informe o e-mail e o papel.")
		return
	}
	m, err := a.S.AdicionarMembro(c.Request.Context(), org, req.Email, req.Papel)
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, m)
}

// AlterarPapel PATCH /organizacoes/:id/membros/:uid.
func (a *API) AlterarPapel(c *gin.Context, org uuid.UUID) {
	uid, ok := param(c, "uid")
	if !ok {
		return
	}
	var req membroReq
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	m, err := a.S.AlterarPapel(c.Request.Context(), org, uid, req.Papel)
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, m)
}

// RemoverMembro DELETE /organizacoes/:id/membros/:uid.
func (a *API) RemoverMembro(c *gin.Context, org uuid.UUID) {
	uid, ok := param(c, "uid")
	if !ok {
		return
	}
	if err := a.S.RemoverMembro(c.Request.Context(), org, uid, usuario(c)); err != nil {
		a.responder(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}

// AdminOrganizacoes GET /admin/organizacoes.
func (a *API) AdminOrganizacoes(c *gin.Context) {
	out, err := a.S.ListarOrganizacoes(c.Request.Context())
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, out)
}

// AdminCriarOrganizacao POST /admin/organizacoes.
func (a *API) AdminCriarOrganizacao(c *gin.Context) {
	var d DadosOrganizacao
	if err := c.ShouldBindJSON(&d); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	o, err := a.S.CriarOrganizacao(c.Request.Context(), d)
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, o)
}

// AdminAtualizarOrganizacao PATCH /admin/organizacoes/:id.
func (a *API) AdminAtualizarOrganizacao(c *gin.Context) {
	id, ok := param(c, "id")
	if !ok {
		return
	}
	var d DadosOrganizacao
	if err := c.ShouldBindJSON(&d); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	o, err := a.S.AtualizarOrganizacao(c.Request.Context(), id, d)
	if err != nil {
		a.responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, o)
}
