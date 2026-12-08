package cobranca

import (
	"errors"
	"io"
	"log/slog"
	"net/http"
	"strings"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// API expoe as rotas de cobranca.
type API struct {
	S   *Service
	Log *slog.Logger
	// Dev liga a rota de simular pagamento (APP_ENV=development + fake).
	Dev bool
	// OrgGestor diz se o usuario e gestor da organizacao (pacote contas).
	OrgGestor func(c *gin.Context, orgID, userID uuid.UUID) (gestor bool, membro bool)
}

// Responder traduz erros do service.
func (a *API) Responder(c *gin.Context, err error) {
	if e, ok := ComoErro(err); ok {
		dto.RespondErrorDetails(c, e.Status, e.Code, e.Message, e.Details)
		return
	}
	if errors.Is(err, ErrWebhookToken) {
		dto.RespondError(c, http.StatusUnauthorized, "WEBHOOK_TOKEN_INVALIDO", "Token do webhook inválido.")
		return
	}
	a.Log.Error("erro na cobranca", slog.String("rota", c.FullPath()), slog.Any("error", err))
	dto.RespondInternalError(c, "Erro interno ao processar a cobrança.")
}

func usuarioAtual(c *gin.Context) (uuid.UUID, string) {
	id, _ := middleware.GetUserIDFromContext(c)
	tipo, _ := middleware.GetUserTipoFromContext(c)
	return id, tipo
}

func paramID(c *gin.Context, nome string) (uuid.UUID, bool) {
	id, err := uuid.Parse(c.Param(nome))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Identificador inválido na rota.")
		return uuid.Nil, false
	}
	return id, true
}

// RotasPublicas registra planos e webhooks (sem JWT).
func (a *API) RotasPublicas(api *gin.RouterGroup) {
	api.GET("/planos", a.ListarPlanos)
	api.POST("/cobranca/webhooks/:gateway", a.Webhook)
}

// Rotas registra as rotas autenticadas. adm ja exige tipo admin.
func (a *API) Rotas(p, adm *gin.RouterGroup) {
	p.GET("/conta/plano", a.Estado)
	p.POST("/conta/plano/assinar", a.Assinar)
	p.PATCH("/conta/plano", a.TrocarPlano)
	p.POST("/conta/plano/cancelar", a.Cancelar)
	p.GET("/conta/faturas", a.MinhasFaturas)
	p.GET("/faturas/:id", a.Fatura)
	p.POST("/faturas/:id/segunda-via", a.SegundaVia)
	p.GET("/faturas/:id/pdf", a.FaturaPDF)

	tec := p.Group("/tecnico", middleware.RequireTipo(middleware.TipoTecnico))
	tec.GET("/patrocinios", a.ResumoTecnico)
	tec.POST("/patrocinios", a.PatrocinarTecnico)
	tec.DELETE("/patrocinios/:pid", a.EncerrarTecnico)

	p.GET("/organizacoes/:id/patrocinios", a.org(false, a.ResumoOrg))
	p.POST("/organizacoes/:id/patrocinios", a.org(true, a.PatrocinarOrg))
	p.DELETE("/organizacoes/:id/patrocinios/:pid", a.org(true, a.EncerrarOrg))
	p.GET("/organizacoes/:id/faturas", a.org(true, a.FaturasOrg))

	adm.GET("/planos", a.AdminPlanos)
	adm.POST("/planos", a.AdminCriarPlano)
	adm.PATCH("/planos/:id", a.AdminAtualizarPlano)
	adm.GET("/assinaturas", a.AdminAssinaturas)
	adm.GET("/cobranca/parametros", a.AdminParametros)
	adm.PATCH("/cobranca/parametros", a.AdminSalvarParametros)

	if a.Dev {
		p.POST("/cobranca/dev/faturas/:id/pagar", middleware.RequireTipo(middleware.TipoAdmin, middleware.TipoProdutor, middleware.TipoTecnico), a.DevPagar)
	}
}

// org protege rotas de organizacao: nao membro = 404; gestao exige gestor (403).
func (a *API) org(gestao bool, h func(*gin.Context, uuid.UUID)) gin.HandlerFunc {
	return func(c *gin.Context) {
		orgID, ok := paramID(c, "id")
		if !ok {
			return
		}
		uid, _ := usuarioAtual(c)
		gestor, membro := a.OrgGestor(c, orgID, uid)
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

// ListarPlanos GET /planos (publico).
func (a *API) ListarPlanos(c *gin.Context) {
	ps, err := a.S.PlanosAtivos(c.Request.Context())
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, ps)
}

// Webhook POST /cobranca/webhooks/:gateway.
func (a *API) Webhook(c *gin.Context) {
	body, err := io.ReadAll(io.LimitReader(c.Request.Body, 1<<20))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo ilegível.")
		return
	}
	r, err := a.S.ProcessarWebhook(c.Request.Context(), c.Param("gateway"), c.Request.Header, body)
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{"duplicado": r.Duplicado})
}

// Estado GET /conta/plano.
func (a *API) Estado(c *gin.Context) {
	uid, _ := usuarioAtual(c)
	e, err := a.S.Estado(c.Request.Context(), uid)
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, e)
}

type assinarReq struct {
	PlanoID        uuid.UUID `json:"plano_id"`
	FormaPagamento string    `json:"forma_pagamento"`
	CpfCnpj        string    `json:"cpf_cnpj"`
}

// Assinar POST /conta/plano/assinar.
func (a *API) Assinar(c *gin.Context) {
	var req assinarReq
	if err := c.ShouldBindJSON(&req); err != nil || req.PlanoID == uuid.Nil {
		dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, "Escolha um plano e a forma de pagamento.")
		return
	}
	uid, _ := usuarioAtual(c)
	e, err := a.S.Assinar(c.Request.Context(), uid, req.PlanoID, strings.ToLower(req.FormaPagamento), req.CpfCnpj)
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, e)
}

// TrocarPlano PATCH /conta/plano.
func (a *API) TrocarPlano(c *gin.Context) {
	var req assinarReq
	if err := c.ShouldBindJSON(&req); err != nil || req.PlanoID == uuid.Nil {
		dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, "Escolha um plano.")
		return
	}
	uid, _ := usuarioAtual(c)
	e, err := a.S.TrocarPlano(c.Request.Context(), uid, req.PlanoID)
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, e)
}

// Cancelar POST /conta/plano/cancelar.
func (a *API) Cancelar(c *gin.Context) {
	uid, _ := usuarioAtual(c)
	e, err := a.S.Cancelar(c.Request.Context(), uid)
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, e)
}

// MinhasFaturas GET /conta/faturas (produtor ou tecnico pagador).
func (a *API) MinhasFaturas(c *gin.Context) {
	uid, tipo := usuarioAtual(c)
	fs, err := a.S.FaturasDoPagador(c.Request.Context(), PagadorUsuario(tipo, uid))
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, fs)
}

func (a *API) faturaAutorizada(c *gin.Context) (*Fatura, bool) {
	id, ok := paramID(c, "id")
	if !ok {
		return nil, false
	}
	uid, tipo := usuarioAtual(c)
	f, err := a.S.FaturaAutorizada(c.Request.Context(), id, uid, tipo)
	if err != nil {
		a.Responder(c, err)
		return nil, false
	}
	return f, true
}

// Fatura GET /faturas/:id.
func (a *API) Fatura(c *gin.Context) {
	if f, ok := a.faturaAutorizada(c); ok {
		f.Simulavel = a.Dev && f.Status == FaturaPendente
		f.AmbienteTeste = GatewayDeTeste(a.S.Gateway())
		dto.RespondSuccess(c, http.StatusOK, f)
	}
}

// SegundaVia POST /faturas/:id/segunda-via.
func (a *API) SegundaVia(c *gin.Context) {
	f, ok := a.faturaAutorizada(c)
	if !ok {
		return
	}
	out, err := a.S.SegundaVia(c.Request.Context(), f)
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, out)
}

// FaturaPDF GET /faturas/:id/pdf (demonstrativo; a NFS-e vem do gateway).
func (a *API) FaturaPDF(c *gin.Context) {
	f, ok := a.faturaAutorizada(c)
	if !ok {
		return
	}
	pdf, err := DemonstrativoPDF(f)
	if err != nil {
		a.Responder(c, err)
		return
	}
	c.Header("Content-Disposition", `attachment; filename="granjex-fatura-`+f.Competencia.Format("2006-01")+`.pdf"`)
	c.Data(http.StatusOK, "application/pdf", pdf)
}

type patrocinarReq struct {
	ProdutorIDs []uuid.UUID `json:"produtor_ids"`
	CpfCnpj     string      `json:"cpf_cnpj"`
}

func (a *API) resumo(c *gin.Context, p Pagador) {
	r, err := a.S.ResumoPatrocinio(c.Request.Context(), p)
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, r)
}

func (a *API) patrocinar(c *gin.Context, p Pagador) {
	var req patrocinarReq
	if err := c.ShouldBindJSON(&req); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
		return
	}
	uid, _ := usuarioAtual(c)
	r, err := a.S.Patrocinar(c.Request.Context(), p, uid, req.ProdutorIDs, req.CpfCnpj)
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, r)
}

func (a *API) encerrar(c *gin.Context, p Pagador) {
	pid, ok := paramID(c, "pid")
	if !ok {
		return
	}
	uid, _ := usuarioAtual(c)
	r, err := a.S.EncerrarPatrocinio(c.Request.Context(), p, uid, pid)
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, r)
}

// ResumoTecnico GET /tecnico/patrocinios.
func (a *API) ResumoTecnico(c *gin.Context) {
	uid, _ := usuarioAtual(c)
	a.resumo(c, PagadorUsuario(PagadorTecnico, uid))
}

// PatrocinarTecnico POST /tecnico/patrocinios.
func (a *API) PatrocinarTecnico(c *gin.Context) {
	uid, _ := usuarioAtual(c)
	a.patrocinar(c, PagadorUsuario(PagadorTecnico, uid))
}

// EncerrarTecnico DELETE /tecnico/patrocinios/:pid.
func (a *API) EncerrarTecnico(c *gin.Context) {
	uid, _ := usuarioAtual(c)
	a.encerrar(c, PagadorUsuario(PagadorTecnico, uid))
}

// ResumoOrg GET /organizacoes/:id/patrocinios.
func (a *API) ResumoOrg(c *gin.Context, org uuid.UUID) { a.resumo(c, PagadorOrg(org)) }

// PatrocinarOrg POST /organizacoes/:id/patrocinios.
func (a *API) PatrocinarOrg(c *gin.Context, org uuid.UUID) { a.patrocinar(c, PagadorOrg(org)) }

// EncerrarOrg DELETE /organizacoes/:id/patrocinios/:pid.
func (a *API) EncerrarOrg(c *gin.Context, org uuid.UUID) { a.encerrar(c, PagadorOrg(org)) }

// FaturasOrg GET /organizacoes/:id/faturas.
func (a *API) FaturasOrg(c *gin.Context, org uuid.UUID) {
	fs, err := a.S.FaturasDoPagador(c.Request.Context(), PagadorOrg(org))
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, fs)
}

// DevPagar POST /cobranca/dev/faturas/:id/pagar (so dev + fake).
func (a *API) DevPagar(c *gin.Context) {
	f, ok := a.faturaAutorizada(c)
	if !ok {
		return
	}
	if err := a.S.SimularPagamento(c.Request.Context(), f.ID); err != nil {
		a.Responder(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}

// ── Admin ────────────────────────────────────────────────────────────────

// AdminPlanos GET /admin/planos.
func (a *API) AdminPlanos(c *gin.Context) {
	ps, err := a.S.TodosPlanos(c.Request.Context())
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, ps)
}

type planoReq struct {
	Codigo        *string `json:"codigo"`
	Nome          *string `json:"nome"`
	Descricao     *string `json:"descricao"`
	MaxGalpoes    *int    `json:"max_galpoes"`
	Ilimitado     bool    `json:"-"`
	PrecoCentavos *int64  `json:"preco_centavos"`
	TrialDias     *int    `json:"trial_dias"`
	Ativo         *bool   `json:"ativo"`
	Ordem         *int    `json:"ordem"`
}

// AdminCriarPlano POST /admin/planos.
func (a *API) AdminCriarPlano(c *gin.Context) {
	var req planoReq
	if err := c.ShouldBindJSON(&req); err != nil || req.Codigo == nil || req.Nome == nil || req.PrecoCentavos == nil {
		dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, "Informe código, nome e preço do plano.")
		return
	}
	p := &Plano{Codigo: strings.ToLower(strings.TrimSpace(*req.Codigo)), Nome: strings.TrimSpace(*req.Nome), MaxGalpoes: req.MaxGalpoes,
		PrecoCentavos: *req.PrecoCentavos, TrialDias: 14, Ativo: true}
	if req.Descricao != nil {
		p.Descricao = *req.Descricao
	}
	if req.TrialDias != nil {
		p.TrialDias = *req.TrialDias
	}
	if req.Ativo != nil {
		p.Ativo = *req.Ativo
	}
	if req.Ordem != nil {
		p.Ordem = *req.Ordem
	}
	if !codigoValido(p.Codigo) || p.Nome == "" {
		dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, "Código só com letras minúsculas, números e hífen; nome obrigatório.")
		return
	}
	if err := a.S.SalvarPlano(c.Request.Context(), p); err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, p)
}

func codigoValido(s string) bool {
	if s == "" || len(s) > 40 {
		return false
	}
	for _, r := range s {
		if !(r >= 'a' && r <= 'z' || r >= '0' && r <= '9' || r == '-') {
			return false
		}
	}
	return true
}

// AdminAtualizarPlano PATCH /admin/planos/:id (parcial; "max_galpoes": null = ilimitado).
func (a *API) AdminAtualizarPlano(c *gin.Context) {
	id, ok := paramID(c, "id")
	if !ok {
		return
	}
	p, err := a.S.Plano(c.Request.Context(), id)
	if err != nil {
		a.Responder(c, err)
		return
	}
	raw, err := io.ReadAll(io.LimitReader(c.Request.Body, 64<<10))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo inválido.")
		return
	}
	if err := aplicarPatchPlano(p, raw); err != nil {
		dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, err.Error())
		return
	}
	if err := a.S.SalvarPlano(c.Request.Context(), p); err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, p)
}

// AdminAssinaturas GET /admin/assinaturas?q=.
func (a *API) AdminAssinaturas(c *gin.Context) {
	out, err := a.S.AdminAssinaturas(c.Request.Context(), c.Query("q"))
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, out)
}

// AdminParametros GET /admin/cobranca/parametros.
func (a *API) AdminParametros(c *gin.Context) {
	p, err := a.S.Parametros(c.Request.Context())
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, p)
}

// AdminSalvarParametros PATCH /admin/cobranca/parametros.
func (a *API) AdminSalvarParametros(c *gin.Context) {
	atual, err := a.S.Parametros(c.Request.Context())
	if err != nil {
		a.Responder(c, err)
		return
	}
	if err := c.ShouldBindJSON(&atual); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo inválido.")
		return
	}
	p, err := a.S.AtualizarParametros(c.Request.Context(), atual)
	if err != nil {
		a.Responder(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, p)
}
