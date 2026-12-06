package handler

import (
	"errors"
	"log/slog"
	"net/http"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/go-playground/validator/v10"
)

// AuthHandler gerencia os endpoints de autenticacao.
type AuthHandler struct {
	authService *service.AuthService
	validate    *validator.Validate
	logger      *slog.Logger
	resetMailer func(email, token string)
	posCadastro func(c *gin.Context, usuario dto.UsuarioInfo, req dto.RegisterRequest) error
	perfilExtra func(c *gin.Context, p *dto.ProfileResponse)
}

// WithContas liga o pacote de contas (D80, D83, D84): depois do cadastro
// registra os aceites e inicia o teste do produtor; no perfil, acrescenta as
// organizacoes do usuario.
func (h *AuthHandler) WithContas(pos func(c *gin.Context, usuario dto.UsuarioInfo, req dto.RegisterRequest) error,
	perfil func(c *gin.Context, p *dto.ProfileResponse)) *AuthHandler {
	h.posCadastro, h.perfilExtra = pos, perfil
	return h
}

// AuthService expoe o service (aceite de convite abre sessao, D81).
func (h *AuthHandler) AuthService() *service.AuthService { return h.authService }

// WithResetMailer define quem entrega o e-mail de redefinicao de senha (P2-C).
func (h *AuthHandler) WithResetMailer(f func(email, token string)) *AuthHandler {
	h.resetMailer = f
	return h
}

// NewAuthHandler cria uma nova instancia de AuthHandler.
func NewAuthHandler(authService *service.AuthService, logger *slog.Logger) *AuthHandler {
	return &AuthHandler{authService: authService, validate: validator.New(), logger: logger}
}

func sessionMeta(c *gin.Context) service.SessionMeta {
	return service.SessionMeta{UserAgent: c.GetHeader("User-Agent")}
}

// Login godoc
// @Summary      Login
// @Description  Autentica e devolve access token (30 min) e refresh token opaco (30 dias, rotativo)
// @Tags         auth
// @Accept       json
// @Produce      json
// @Param        body body dto.LoginRequest true "Credenciais"
// @Success      200 {object} dto.SuccessResponse{data=dto.LoginResponse}
// @Failure      401 {object} dto.ErrorResponse
// @Failure      429 {object} dto.ErrorResponse
// @Router       /auth/login [post]
func (h *AuthHandler) Login(c *gin.Context) {
	var req dto.LoginRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	result, err := h.authService.Login(c.Request.Context(), req, sessionMeta(c))
	if err != nil {
		switch {
		case errors.Is(err, service.ErrInvalidCredentials):
			dto.RespondError(c, http.StatusUnauthorized, "INVALID_CREDENTIALS", "Usuário ou senha incorretos.")
		case errors.Is(err, service.ErrAccountLocked):
			dto.RespondError(c, http.StatusTooManyRequests, "ACCOUNT_LOCKED", "Muitas tentativas. Tente novamente mais tarde.")
		default:
			h.logger.Error("erro no login", slog.Any("error", err))
			dto.RespondInternalError(c, "Erro interno ao processar login.")
		}
		return
	}
	dto.RespondSuccess(c, http.StatusOK, result)
}

// Refresh godoc
// @Summary      Renovar sessao
// @Description  Troca o refresh token por um novo par (o anterior deixa de valer)
// @Tags         auth
// @Accept       json
// @Produce      json
// @Param        body body dto.RefreshRequest true "Refresh token"
// @Success      200 {object} dto.SuccessResponse{data=dto.RefreshResponse}
// @Failure      401 {object} dto.ErrorResponse
// @Router       /auth/refresh [post]
func (h *AuthHandler) Refresh(c *gin.Context) {
	// Corpo ausente ou sem refresh_token = sessao invalida (401), como o cliente espera.
	var req dto.RefreshRequest
	if err := c.ShouldBindJSON(&req); err != nil || req.RefreshToken == "" {
		dto.RespondError(c, http.StatusUnauthorized, "INVALID_REFRESH_TOKEN", "Refresh token inválido ou expirado. Faça login novamente.")
		return
	}
	result, err := h.authService.RefreshToken(c.Request.Context(), req, sessionMeta(c))
	if err != nil {
		if errors.Is(err, service.ErrInvalidRefreshToken) {
			dto.RespondError(c, http.StatusUnauthorized, "INVALID_REFRESH_TOKEN", "Refresh token inválido ou expirado. Faça login novamente.")
			return
		}
		h.logger.Error("erro ao renovar sessao", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro interno ao renovar token.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, result)
}

// Logout godoc
// @Summary      Logout
// @Description  Revoga a sessao do refresh token informado (ou todas, com "todas": true)
// @Tags         auth
// @Accept       json
// @Security     BearerAuth
// @Param        body body dto.LogoutRequest true "Sessao a encerrar"
// @Success      204
// @Router       /auth/logout [post]
func (h *AuthHandler) Logout(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	var req dto.LogoutRequest
	if c.Request.ContentLength != 0 {
		if err := c.ShouldBindJSON(&req); err != nil {
			dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.")
			return
		}
	}
	if err := h.authService.Logout(c.Request.Context(), userID, req.RefreshToken, req.Todas); err != nil {
		h.logger.Error("erro no logout", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro interno ao encerrar sessão.")
		return
	}
	c.Status(http.StatusNoContent)
}

// Register godoc
// @Summary      Cadastro publico
// @Description  Cria uma conta de produtor. Tecnicos sao criados pelo admin.
// @Tags         auth
// @Accept       json
// @Produce      json
// @Param        body body dto.RegisterRequest true "Dados do produtor"
// @Success      201 {object} dto.SuccessResponse{data=dto.RegisterResponse}
// @Failure      409 {object} dto.ErrorResponse
// @Router       /auth/register [post]
func (h *AuthHandler) Register(c *gin.Context) {
	var req dto.RegisterRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	if req.AceitePrivacidadeVersao != privacidade.VersaoAviso {
		dto.RespondError(c, http.StatusUnprocessableEntity, "AVISO_PRIVACIDADE_NAO_ACEITO",
			"E preciso ler e aceitar a versão vigente do aviso de privacidade para criar a conta.",
			dto.ErrorDetail{Field: "aceite_privacidade_versao", Message: "Informe a versão vigente do aviso (GET /privacidade/aviso)."})
		return
	}
	if req.AceiteTermoUsoVersao != privacidade.VersaoTermoUso {
		dto.RespondError(c, http.StatusUnprocessableEntity, "TERMO_USO_NAO_ACEITO",
			"É preciso ler e aceitar a versão vigente do termo de uso para criar a conta.",
			dto.ErrorDetail{Field: "aceite_termo_uso_versao", Message: "Informe a versão vigente do termo (GET /termos/uso)."})
		return
	}
	result, err := h.authService.Register(req)
	if err != nil {
		if errors.Is(err, service.ErrEmailAlreadyExists) {
			dto.RespondError(c, http.StatusConflict, "EMAIL_EXISTS", "Este email já está cadastrado.")
			return
		}
		h.logger.Error("erro no cadastro", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro interno ao processar registro.")
		return
	}
	if h.posCadastro != nil {
		if err := h.posCadastro(c, result.Usuario, req); err != nil {
			// A conta existe; aceites e teste sao refeitos de forma tolerante
			// (o teste vira "virtual" pela data de cadastro). So registra.
			h.logger.Error("pos-cadastro incompleto", slog.String("user_id", result.Usuario.ID.String()), slog.Any("error", err))
		}
	}
	dto.RespondSuccess(c, http.StatusCreated, result)
}

// ForgotPassword godoc
// @Summary      Esqueci a senha
// @Tags         auth
// @Accept       json
// @Produce      json
// @Param        body body dto.ForgotPasswordRequest true "E-mail"
// @Success      200 {object} dto.SuccessResponse{data=dto.ForgotPasswordResponse}
// @Router       /auth/forgot-password [post]
func (h *AuthHandler) ForgotPassword(c *gin.Context) {
	var req dto.ForgotPasswordRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	result, token, err := h.authService.ForgotPassword(req)
	if err != nil {
		h.logger.Error("erro em esqueci-a-senha", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro interno ao processar solicitação.")
		return
	}
	// P2-C: e-mail de redefinicao por SMTP, assincrono (mesma latencia com ou
	// sem conta cadastrada, sem enumeracao de e-mails).
	if token != "" && h.resetMailer != nil {
		go h.resetMailer(req.Email, token)
	}
	dto.RespondSuccess(c, http.StatusOK, result)
}

// ResetPassword godoc
// @Summary      Redefinir senha
// @Description  Troca a senha com o token de redefinicao e encerra todas as sessoes
// @Tags         auth
// @Accept       json
// @Param        body body dto.ResetPasswordRequest true "Token e nova senha"
// @Success      204
// @Failure      400 {object} dto.ErrorResponse
// @Router       /auth/reset-password [post]
func (h *AuthHandler) ResetPassword(c *gin.Context) {
	var req dto.ResetPasswordRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	if err := h.authService.ResetPassword(c.Request.Context(), req.Token, req.NovaSenha); err != nil {
		if errors.Is(err, service.ErrInvalidResetToken) {
			dto.RespondError(c, http.StatusBadRequest, "INVALID_RESET_TOKEN", "Token de redefinição inválido ou expirado.")
			return
		}
		h.logger.Error("erro ao redefinir senha", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro interno ao redefinir senha.")
		return
	}
	c.Status(http.StatusNoContent)
}

// GetProfile godoc
// @Summary      Perfil
// @Tags         auth
// @Produce      json
// @Security     BearerAuth
// @Success      200 {object} dto.SuccessResponse{data=dto.ProfileResponse}
// @Router       /auth/profile [get]
func (h *AuthHandler) GetProfile(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	result, err := h.authService.GetProfile(userID)
	if err != nil {
		if errors.Is(err, service.ErrUserNotFound) {
			dto.RespondNotFound(c, "Usuário não encontrado.")
			return
		}
		h.logger.Error("erro ao obter perfil", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro interno ao obter perfil.")
		return
	}
	if h.perfilExtra != nil {
		h.perfilExtra(c, result)
	}
	dto.RespondSuccess(c, http.StatusOK, result)
}

// UpdateProfile godoc
// @Summary      Atualizar perfil
// @Tags         auth
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        body body dto.UpdateProfileRequest true "Campos do perfil"
// @Success      200 {object} dto.SuccessResponse{data=dto.ProfileResponse}
// @Router       /auth/profile [patch]
func (h *AuthHandler) UpdateProfile(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuário não autenticado.")
		return
	}
	var req dto.UpdateProfileRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	result, err := h.authService.UpdateProfile(userID, req)
	if err != nil {
		switch {
		case errors.Is(err, service.ErrUserNotFound):
			dto.RespondNotFound(c, "Usuário não encontrado.")
		case errors.Is(err, service.ErrEmailAlreadyExists):
			dto.RespondError(c, http.StatusConflict, "EMAIL_EXISTS", "Este email já está cadastrado.")
		default:
			h.logger.Error("erro ao atualizar perfil", slog.Any("error", err))
			dto.RespondInternalError(c, "Erro interno ao atualizar perfil.")
		}
		return
	}
	dto.RespondSuccess(c, http.StatusOK, result)
}

// translateValidationError converte erros de validacao em mensagens legiveis.
func translateValidationError(fe validator.FieldError) string {
	switch fe.Tag() {
	case "required":
		return fe.Field() + " é obrigatório."
	case "min":
		return fe.Field() + " deve ter no mínimo " + fe.Param() + " caracteres."
	case "max":
		return fe.Field() + " deve ter no máximo " + fe.Param() + " caracteres."
	case "gt":
		return fe.Field() + " deve ser maior que " + fe.Param() + "."
	case "gte":
		return fe.Field() + " deve ser maior ou igual a " + fe.Param() + "."
	case "oneof":
		return fe.Field() + " deve ser um dos valores: " + fe.Param() + "."
	case "email":
		return fe.Field() + " deve ser um email válido."
	default:
		return fe.Field() + " inválido."
	}
}
