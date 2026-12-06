package handler

import (
	"errors"
	"log/slog"
	"net/http"
	"strconv"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/iacampo"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// IACampoHandler expoe a IA de campo (D51, P3-B). A autorizacao vem do
// middleware de internal/authz (granja, galpao ou lote) com a acao da rota.
type IACampoHandler struct {
	svc    *iacampo.Service
	logger *slog.Logger
}

// NewIACampoHandler cria o handler.
func NewIACampoHandler(svc *iacampo.Service, logger *slog.Logger) *IACampoHandler {
	return &IACampoHandler{svc: svc, logger: logger}
}

func (h *IACampoHandler) falha(c *gin.Context, err error) {
	var e *iacampo.Erro
	if errors.As(err, &e) {
		dto.RespondError(c, e.Status, e.Code, e.Msg)
		return
	}
	h.logger.Error("ia de campo", slog.Any("error", err))
	dto.RespondInternalError(c, "Erro na IA de campo.")
}

func iaCampoParamID(c *gin.Context, nome string) (uuid.UUID, bool) {
	id, err := uuid.Parse(c.Param(nome))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID inválido.")
		return uuid.Nil, false
	}
	return id, true
}

func iaCampoTipo(c *gin.Context) (string, bool) {
	t := c.Query("tipo")
	if t != "" && !iacampo.TipoValido(t) {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Tipo inválido (use cama, peso ou som).")
		return "", false
	}
	return t, true
}

// Status godoc
// @Summary  Estado do servico de inferencia
// @Tags     ia-campo
// @Router   /ia-campo/status [get]
func (h *IACampoHandler) Status(c *gin.Context) {
	dto.RespondSuccess(c, http.StatusOK, h.svc.Status(c.Request.Context()))
}

// GetConfig devolve o liga/desliga da granja (GranjaParam Read).
func (h *IACampoHandler) GetConfig(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	cfg, err := h.svc.Config(c.Request.Context(), g.ID)
	if err != nil {
		h.falha(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, cfg)
}

// PutConfig liga ou desliga os recursos (GranjaParam Manage: so o dono).
func (h *IACampoHandler) PutConfig(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	uid, ok2 := middleware.GetUserIDFromContext(c)
	if !ok || !ok2 {
		authz.Missing(c)
		return
	}
	var in iacampo.EntradaConfig
	if err := c.ShouldBindJSON(&in); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo inválido.")
		return
	}
	cfg, err := h.svc.SalvarConfig(c.Request.Context(), g.ID, uid, in)
	if err != nil {
		h.falha(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, cfg)
}

// Resumo devolve os cards da tela do lote (LoteParam Read).
func (h *IACampoHandler) Resumo(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	r, err := h.svc.Resumo(c.Request.Context(), l)
	if err != nil {
		h.falha(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, r)
}

// CriarCaptura registra uma captura (LoteParam Chat: dono, editor ou tecnico).
func (h *IACampoHandler) CriarCaptura(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	d, okd := authz.DecisionFrom(c)
	uid, oku := middleware.GetUserIDFromContext(c)
	if !ok || !okd || !oku {
		authz.Missing(c)
		return
	}
	var in iacampo.NovaCaptura
	if err := c.ShouldBindJSON(&in); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo inválido.")
		return
	}
	ctx := c.Request.Context()
	v, criada, err := h.svc.CriarCaptura(ctx, uid, h.svc.PapelDe(ctx, uid, d), l, in)
	if err != nil {
		h.falha(c, err)
		return
	}
	status := http.StatusOK
	if criada {
		status = http.StatusCreated
	}
	dto.RespondSuccess(c, status, v)
}

// ListarCapturas lista as capturas do lote (LoteParam Read).
func (h *IACampoHandler) ListarCapturas(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	tipo, ok := iaCampoTipo(c)
	if !ok {
		return
	}
	limite, _ := strconv.Atoi(c.Query("limite"))
	vs, err := h.svc.ListarCapturas(c.Request.Context(), l.ID, tipo, limite)
	if err != nil {
		h.falha(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, vs)
}

// GetCaptura devolve uma captura (LoteParam Read).
func (h *IACampoHandler) GetCaptura(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	cid, ok := iaCampoParamID(c, "cid")
	if !ok {
		return
	}
	v, err := h.svc.BuscarCaptura(c.Request.Context(), l.ID, cid)
	if err != nil {
		h.falha(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, v)
}

// Rotular confirma ou corrige a estimativa (LoteParam Chat).
func (h *IACampoHandler) Rotular(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	d, okd := authz.DecisionFrom(c)
	uid, oku := middleware.GetUserIDFromContext(c)
	if !ok || !okd || !oku {
		authz.Missing(c)
		return
	}
	cid, ok := iaCampoParamID(c, "cid")
	if !ok {
		return
	}
	var in iacampo.NovoRotulo
	if err := c.ShouldBindJSON(&in); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo inválido.")
		return
	}
	ctx := c.Request.Context()
	v, err := h.svc.Rotular(ctx, uid, h.svc.PapelDe(ctx, uid, d), l.ID, cid, in)
	if err != nil {
		h.falha(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, v)
}

// FilaRotulagem lista o que o usuario ainda nao rotulou (LoteParam Chat).
func (h *IACampoHandler) FilaRotulagem(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	d, okd := authz.DecisionFrom(c)
	uid, oku := middleware.GetUserIDFromContext(c)
	if !ok || !okd || !oku {
		authz.Missing(c)
		return
	}
	tipo, ok := iaCampoTipo(c)
	if !ok {
		return
	}
	ctx := c.Request.Context()
	vs, err := h.svc.FilaRotulagem(ctx, uid, l.ID, tipo)
	if err != nil {
		h.falha(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{"papel": h.svc.PapelDe(ctx, uid, d), "itens": vs})
}

// Desempenho devolve a precisao medida (LoteParam Read).
func (h *IACampoHandler) Desempenho(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	d, err := h.svc.Desempenho(c.Request.Context(), l.ID)
	if err != nil {
		h.falha(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, d)
}

// Alertas lista os alertas da IA de campo do lote (LoteParam Read).
func (h *IACampoHandler) Alertas(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	as, err := h.svc.Alertas(c.Request.Context(), l.ID, 100)
	if err != nil {
		h.falha(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, as)
}

// FeedbackAlerta reconhece ou marca falso positivo (LoteParam Chat).
func (h *IACampoHandler) FeedbackAlerta(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	uid, oku := middleware.GetUserIDFromContext(c)
	if !ok || !oku {
		authz.Missing(c)
		return
	}
	aid, ok := iaCampoParamID(c, "aid")
	if !ok {
		return
	}
	var in struct {
		Estado string `json:"estado"`
	}
	if err := c.ShouldBindJSON(&in); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo inválido.")
		return
	}
	a, err := h.svc.FeedbackAlerta(c.Request.Context(), uid, l.ID, aid, in.Estado)
	if err != nil {
		h.falha(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, a)
}

// TendenciaSom devolve a serie do indice sonoro do galpao (GalpaoParam Read).
func (h *IACampoHandler) TendenciaSom(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	dias, _ := strconv.Atoi(c.DefaultQuery("dias", "21"))
	t, err := h.svc.TendenciaSom(c.Request.Context(), g.ID, dias)
	if err != nil {
		h.falha(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{"selo": iacampo.SeloBeta, "tendencia": t})
}
