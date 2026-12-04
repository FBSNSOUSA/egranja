package handler

import (
	"errors"
	"log/slog"
	"net/http"

	"github.com/FBSNSOUSA/egranja/backend/internal/consentimento"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/gin-gonic/gin"
	"github.com/go-playground/validator/v10"
	"github.com/google/uuid"
)

// PrivacidadeHandler expoe aviso de privacidade, consentimentos, exportacao e
// exclusao de conta (D60, D61, LGPD-001, LGPD-002). Todas as rotas, exceto o
// aviso, atuam so sobre o usuario autenticado: nao ha recurso de outro dono.
type PrivacidadeHandler struct {
	svc      *privacidade.Service
	cons     *consentimento.Service
	contato  string
	validate *validator.Validate
	logger   *slog.Logger
}

// NewPrivacidadeHandler cria o handler. contato e o e-mail do encarregado.
func NewPrivacidadeHandler(svc *privacidade.Service, cons *consentimento.Service, contato string, logger *slog.Logger) *PrivacidadeHandler {
	return &PrivacidadeHandler{svc: svc, cons: cons, contato: contato, validate: validator.New(), logger: logger}
}

// userIDFrom le o usuario autenticado; responde 401 se nao houver.
func userIDFrom(c *gin.Context) (uuid.UUID, bool) {
	uid, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
	}
	return uid, ok
}

func (h *PrivacidadeHandler) internalError(c *gin.Context, msg string, err error) {
	h.logger.Error(msg, slog.Any("error", err))
	dto.RespondInternalError(c, msg+".")
}

// Aviso godoc
// @Summary      Aviso de privacidade vigente
// @Description  Publico: o texto e a versao que o cadastro precisa aceitar.
// @Tags         privacidade
// @Produce      json
// @Success      200 {object} dto.SuccessResponse{data=privacidade.Aviso}
// @Router       /privacidade/aviso [get]
func (h *PrivacidadeHandler) Aviso(c *gin.Context) {
	dto.RespondSuccess(c, http.StatusOK, privacidade.NovoAviso(h.contato))
}

// Status godoc
// @Summary      Situacao de privacidade do usuario
// @Tags         privacidade
// @Produce      json
// @Security     BearerAuth
// @Success      200 {object} dto.SuccessResponse{data=privacidade.Status}
// @Router       /privacidade/status [get]
func (h *PrivacidadeHandler) Status(c *gin.Context) {
	uid, ok := userIDFrom(c)
	if !ok {
		return
	}
	st, err := h.svc.Status(c.Request.Context(), uid)
	if errors.Is(err, privacidade.ErrUsuarioNaoExiste) {
		dto.RespondNotFound(c, "Usuario nao encontrado.")
		return
	}
	if err != nil {
		h.internalError(c, "Erro ao consultar a privacidade", err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, st)
}

// AceiteRequest e o aceite da versao do aviso.
type AceiteRequest struct {
	Versao string `json:"versao" validate:"required,max=30"`
}

// Aceitar godoc
// @Summary      Aceitar o aviso de privacidade vigente
// @Tags         privacidade
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        body body AceiteRequest true "Versao lida"
// @Router       /privacidade/aceite [post]
func (h *PrivacidadeHandler) Aceitar(c *gin.Context) {
	uid, ok := userIDFrom(c)
	if !ok {
		return
	}
	var req AceiteRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	switch err := h.svc.RegistrarAceite(c.Request.Context(), uid, req.Versao); {
	case errors.Is(err, privacidade.ErrVersaoDesatualizada):
		dto.RespondError(c, http.StatusUnprocessableEntity, "AVISO_PRIVACIDADE_DESATUALIZADO",
			"Esta nao e a versao vigente do aviso de privacidade. Leia a versao atual.")
	case errors.Is(err, privacidade.ErrUsuarioNaoExiste):
		dto.RespondNotFound(c, "Usuario nao encontrado.")
	case err != nil:
		h.internalError(c, "Erro ao registrar o aceite", err)
	default:
		dto.RespondSuccess(c, http.StatusOK, map[string]string{"versao_aceita": privacidade.VersaoAviso})
	}
}

// ListConsentimentos godoc
// @Summary      Consentimentos do usuario
// @Tags         privacidade
// @Produce      json
// @Security     BearerAuth
// @Router       /privacidade/consentimentos [get]
func (h *PrivacidadeHandler) ListConsentimentos(c *gin.Context) {
	uid, ok := userIDFrom(c)
	if !ok {
		return
	}
	itens, err := h.cons.Listar(c.Request.Context(), uid)
	if err != nil {
		h.internalError(c, "Erro ao listar consentimentos", err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, itens)
}

// ConsentimentoRequest concede ou revoga um consentimento.
type ConsentimentoRequest struct {
	Concedido *bool `json:"concedido" validate:"required"`
}

// SetConsentimento godoc
// @Summary      Conceder ou revogar um consentimento
// @Description  Tipos: ia_externa, audio_imagem, whatsapp. A revogacao vale imediatamente.
// @Tags         privacidade
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        tipo path string true "Tipo do consentimento"
// @Param        body body ConsentimentoRequest true "Estado"
// @Router       /privacidade/consentimentos/{tipo} [put]
func (h *PrivacidadeHandler) SetConsentimento(c *gin.Context) {
	uid, ok := userIDFrom(c)
	if !ok {
		return
	}
	tipo := c.Param("tipo")
	if !consentimento.Valido(tipo) {
		dto.RespondNotFound(c, "Tipo de consentimento desconhecido.")
		return
	}
	var req ConsentimentoRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	if err := h.cons.Definir(c.Request.Context(), uid, tipo, *req.Concedido, privacidade.VersaoAviso); err != nil {
		h.internalError(c, "Erro ao registrar o consentimento", err)
		return
	}
	itens, err := h.cons.Listar(c.Request.Context(), uid)
	if err != nil {
		h.internalError(c, "Erro ao listar consentimentos", err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, itens)
}

// Exportar godoc
// @Summary      Exportar os dados do titular
// @Description  JSON com perfil, consentimentos, granjas, lotes e registros do usuario (art. 18, II e V).
// @Tags         privacidade
// @Produce      json
// @Security     BearerAuth
// @Router       /auth/account/export [get]
func (h *PrivacidadeHandler) Exportar(c *gin.Context) {
	uid, ok := userIDFrom(c)
	if !ok {
		return
	}
	dados, err := h.svc.Exportar(c.Request.Context(), uid)
	if errors.Is(err, privacidade.ErrUsuarioNaoExiste) {
		dto.RespondNotFound(c, "Usuario nao encontrado.")
		return
	}
	if err != nil {
		h.internalError(c, "Erro ao exportar os dados", err)
		return
	}
	c.Header("Content-Disposition", `attachment; filename="egranja-meus-dados.json"`)
	dto.RespondSuccess(c, http.StatusOK, dados)
}

// ExcluirContaRequest reautentica o titular.
type ExcluirContaRequest struct {
	Senha string `json:"senha" validate:"required,max=128"`
}

// Excluir godoc
// @Summary      Excluir a conta (anonimizacao)
// @Description  Exige a senha. Dados pessoais sao anonimizados; dados zootecnicos dos lotes permanecem de forma anonima (D61).
// @Tags         privacidade
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        body body ExcluirContaRequest true "Senha"
// @Router       /auth/account [delete]
func (h *PrivacidadeHandler) Excluir(c *gin.Context) {
	uid, ok := userIDFrom(c)
	if !ok {
		return
	}
	var req ExcluirContaRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	switch err := h.svc.Excluir(c.Request.Context(), uid, req.Senha); {
	case errors.Is(err, privacidade.ErrSenhaIncorreta):
		// 403 (e nao 401) para o cliente nao tentar renovar a sessao.
		dto.RespondError(c, http.StatusForbidden, "SENHA_INCORRETA", "Senha incorreta.")
	case errors.Is(err, privacidade.ErrAdminNaoRemovivel):
		dto.RespondError(c, http.StatusConflict, "ADMIN_NAO_REMOVIVEL", "A conta de administrador nao pode ser excluida por aqui.")
	case errors.Is(err, privacidade.ErrUsuarioNaoExiste):
		dto.RespondNotFound(c, "Usuario nao encontrado.")
	case err != nil:
		h.internalError(c, "Erro ao excluir a conta", err)
	default:
		h.logger.Info("conta excluida e anonimizada", slog.String("user_id", uid.String()))
		dto.RespondSuccess(c, http.StatusOK, map[string]string{"message": "Conta excluida. Seus dados pessoais foram anonimizados."})
	}
}
