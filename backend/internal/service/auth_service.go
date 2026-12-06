package service

import (
	"context"
	"errors"
	"log/slog"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/google/uuid"
	"golang.org/x/crypto/bcrypt"
)

var (
	ErrInvalidCredentials  = errors.New("usuario ou senha incorretos")
	ErrInvalidRefreshToken = errors.New("refresh token invalido ou expirado")
	ErrEmailAlreadyExists  = errors.New("email ja cadastrado")
	ErrLoginAlreadyExists  = errors.New("login ja cadastrado")
	ErrUserNotFound        = errors.New("usuario nao encontrado")
	ErrAccountLocked       = errors.New("conta temporariamente bloqueada")
	ErrInvalidResetToken   = errors.New("token de redefinicao invalido ou expirado")
)

// ResetTokenTTL e a validade do token de redefinicao de senha.
const ResetTokenTTL = time.Hour

// dummyHash e usado quando o login nao existe, para igualar o tempo de
// resposta e nao revelar quais contas existem (SEC-027).
var dummyHash, _ = bcrypt.GenerateFromPassword([]byte("egranja-dummy-password"), bcrypt.MinCost)

// SessionMeta descreve o cliente que abre a sessao.
type SessionMeta struct {
	UserAgent string
}

// AuthService gerencia login, sessoes (D12) e cadastro publico (D10).
type AuthService struct {
	usuarioRepo *repository.UsuarioRepository
	refreshRepo *repository.RefreshTokenRepository
	tokens      *auth.TokenManager
	guard       *auth.LoginGuard
	cfg         *config.Config
	logger      *slog.Logger
}

// NewAuthService cria uma nova instancia de AuthService.
func NewAuthService(
	usuarioRepo *repository.UsuarioRepository,
	refreshRepo *repository.RefreshTokenRepository,
	tokens *auth.TokenManager,
	guard *auth.LoginGuard,
	cfg *config.Config,
	logger *slog.Logger,
) *AuthService {
	return &AuthService{
		usuarioRepo: usuarioRepo,
		refreshRepo: refreshRepo,
		tokens:      tokens,
		guard:       guard,
		cfg:         cfg,
		logger:      logger,
	}
}

// Login autentica e abre uma sessao (access + refresh opaco).
func (s *AuthService) Login(ctx context.Context, req dto.LoginRequest, meta SessionMeta) (*dto.LoginResponse, error) {
	if locked, _ := s.guard.Locked(req.Login); locked {
		return nil, ErrAccountLocked
	}

	usuario, err := s.usuarioRepo.FindByLogin(req.Login)
	if err != nil {
		if errors.Is(err, repository.ErrUsuarioNotFound) {
			_ = bcrypt.CompareHashAndPassword(dummyHash, []byte(req.Senha))
			s.guard.Failure(req.Login)
			return nil, ErrInvalidCredentials
		}
		return nil, err
	}
	if usuario.Situacao == model.SituacaoConvidado || !usuario.CheckPassword(req.Senha) {
		s.guard.Failure(req.Login)
		return nil, ErrInvalidCredentials
	}
	s.guard.Success(req.Login)

	access, refresh, err := s.openSession(ctx, usuario, uuid.New(), meta)
	if err != nil {
		return nil, err
	}
	return &dto.LoginResponse{
		AccessToken:  access,
		RefreshToken: refresh,
		TokenType:    "Bearer",
		ExpiresIn:    int64(s.tokens.AccessTTL().Seconds()),
		Usuario:      dto.UsuarioInfo{ID: usuario.ID, Nome: usuario.Nome, Tipo: usuario.Tipo},
	}, nil
}

// openSession emite o access token e grava um refresh token novo na familia.
func (s *AuthService) openSession(ctx context.Context, u *model.Usuario, familia uuid.UUID, meta SessionMeta) (string, string, error) {
	access, err := s.tokens.IssueAccess(u.ID, u.Tipo)
	if err != nil {
		return "", "", err
	}
	raw, hash, err := auth.NewOpaqueToken()
	if err != nil {
		return "", "", err
	}
	rt := &model.RefreshToken{
		UsuarioID: u.ID,
		TokenHash: hash,
		FamiliaID: familia,
		ExpiresAt: time.Now().Add(s.cfg.JWTRefreshExpiry),
		UserAgent: truncate(meta.UserAgent, 300),
	}
	if err := s.refreshRepo.Create(ctx, rt); err != nil {
		return "", "", err
	}
	return access, raw, nil
}

// RefreshToken troca um refresh token valido por um novo par (rotacao).
// Reapresentar um token ja trocado revoga a sessao inteira (reuso, D12).
func (s *AuthService) RefreshToken(ctx context.Context, req dto.RefreshRequest, meta SessionMeta) (*dto.RefreshResponse, error) {
	current, err := s.refreshRepo.FindByHash(ctx, auth.HashToken(req.RefreshToken))
	if err != nil {
		if errors.Is(err, repository.ErrRefreshTokenNotFound) {
			return nil, ErrInvalidRefreshToken
		}
		return nil, err
	}
	if current.RevokedAt != nil {
		s.logger.Warn("reuso de refresh token detectado; sessao revogada",
			slog.String("user_id", current.UsuarioID.String()),
			slog.String("familia_id", current.FamiliaID.String()))
		if err := s.refreshRepo.RevokeFamily(ctx, current.FamiliaID); err != nil {
			return nil, err
		}
		return nil, ErrInvalidRefreshToken
	}
	if time.Now().After(current.ExpiresAt) {
		return nil, ErrInvalidRefreshToken
	}

	usuario, err := s.usuarioRepo.FindByID(current.UsuarioID)
	if err != nil {
		if errors.Is(err, repository.ErrUsuarioNotFound) {
			_ = s.refreshRepo.RevokeFamily(ctx, current.FamiliaID)
			return nil, ErrInvalidRefreshToken
		}
		return nil, err
	}

	access, err := s.tokens.IssueAccess(usuario.ID, usuario.Tipo)
	if err != nil {
		return nil, err
	}
	raw, hash, err := auth.NewOpaqueToken()
	if err != nil {
		return nil, err
	}
	next := &model.RefreshToken{
		UsuarioID: usuario.ID,
		TokenHash: hash,
		FamiliaID: current.FamiliaID,
		ExpiresAt: time.Now().Add(s.cfg.JWTRefreshExpiry),
		UserAgent: truncate(meta.UserAgent, 300),
	}
	ok, err := s.refreshRepo.Rotate(ctx, current, next)
	if err != nil {
		return nil, err
	}
	if !ok {
		// Outro pedido trocou este token ao mesmo tempo: trata como reuso.
		_ = s.refreshRepo.RevokeFamily(ctx, current.FamiliaID)
		return nil, ErrInvalidRefreshToken
	}

	return &dto.RefreshResponse{
		AccessToken:  access,
		RefreshToken: raw,
		TokenType:    "Bearer",
		ExpiresIn:    int64(s.tokens.AccessTTL().Seconds()),
	}, nil
}

// Logout encerra a sessao do refresh token informado. Com todas=true,
// encerra todas as sessoes do usuario. Token de outro usuario e ignorado.
func (s *AuthService) Logout(ctx context.Context, userID uuid.UUID, refreshToken string, todas bool) error {
	if todas {
		return s.refreshRepo.RevokeAllForUser(ctx, userID)
	}
	if refreshToken == "" {
		return nil
	}
	rt, err := s.refreshRepo.FindByHash(ctx, auth.HashToken(refreshToken))
	if err != nil {
		if errors.Is(err, repository.ErrRefreshTokenNotFound) {
			return nil
		}
		return err
	}
	if rt.UsuarioID != userID {
		return nil
	}
	return s.refreshRepo.RevokeFamily(ctx, rt.FamiliaID)
}

// AbrirSessao abre uma sessao para um usuario ja autenticado por outro meio
// (aceite de convite, D81).
func (s *AuthService) AbrirSessao(ctx context.Context, u *model.Usuario, meta SessionMeta) (*dto.LoginResponse, error) {
	access, refresh, err := s.openSession(ctx, u, uuid.New(), meta)
	if err != nil {
		return nil, err
	}
	return &dto.LoginResponse{
		AccessToken: access, RefreshToken: refresh, TokenType: "Bearer",
		ExpiresIn: int64(s.tokens.AccessTTL().Seconds()),
		Usuario:   dto.UsuarioInfo{ID: u.ID, Nome: u.Nome, Tipo: u.Tipo},
	}, nil
}

// Register cria uma conta publica de produtor ou de tecnico (D80: o tecnico
// se cadastra sozinho). Admin nunca nasce pelo cadastro publico.
func (s *AuthService) Register(req dto.RegisterRequest) (*dto.RegisterResponse, error) {
	email := strings.ToLower(strings.TrimSpace(req.Email))
	aceiteEm := time.Now().UTC()
	versao := req.AceitePrivacidadeVersao
	tipo := model.TipoProdutor
	if req.Perfil == model.TipoTecnico {
		tipo = model.TipoTecnico
	}
	usuario := &model.Usuario{
		Login:           email,
		Nome:            strings.TrimSpace(req.Nome),
		Email:           email,
		Telefone:        strings.TrimSpace(req.Telefone),
		Tipo:            tipo,
		Ativo:           true,
		TermosVersao:    &versao, // validada pelo handler contra a versao vigente (D60)
		TermosAceitosEm: &aceiteEm,
	}
	if err := usuario.SetPassword(req.Senha, s.cfg.BcryptCost); err != nil {
		return nil, err
	}
	if err := s.usuarioRepo.Create(usuario); err != nil {
		if errors.Is(err, repository.ErrUsuarioLoginExists) {
			return nil, ErrEmailAlreadyExists
		}
		return nil, err
	}
	return &dto.RegisterResponse{
		Usuario: dto.UsuarioInfo{ID: usuario.ID, Nome: usuario.Nome, Tipo: usuario.Tipo},
		Message: "Conta criada com sucesso!",
	}, nil
}

// ForgotPassword gera um token de redefinicao. So o hash e gravado e o token
// nunca vai para o log (SEC-015, GO-012). Devolve o token em claro apenas para
// quem entrega o e-mail; a resposta HTTP nao o expoe.
func (s *AuthService) ForgotPassword(req dto.ForgotPasswordRequest) (*dto.ForgotPasswordResponse, string, error) {
	resp := &dto.ForgotPasswordResponse{
		Message: "Se o email estiver cadastrado, você recebera instrucoes para redefinir sua senha.",
	}
	usuario, err := s.usuarioRepo.FindByEmail(req.Email)
	if err != nil {
		if errors.Is(err, repository.ErrUsuarioNotFound) {
			return resp, "", nil
		}
		return nil, "", err
	}
	if usuario.Situacao == model.SituacaoConvidado {
		// D81: o convidado ativa a conta pelo convite (com aceite dos termos),
		// nunca pela redefinicao de senha. Mesma resposta, sem enumeracao.
		return resp, "", nil
	}
	raw, hash, err := auth.NewOpaqueToken()
	if err != nil {
		return nil, "", err
	}
	exp := time.Now().Add(ResetTokenTTL)
	usuario.ResetTokenHash = hash
	usuario.ResetTokenExp = &exp
	if err := s.usuarioRepo.Update(usuario); err != nil {
		return nil, "", err
	}
	// O envio por e-mail (SMTP_*) ainda nao existe; registra so o fato.
	s.logger.Info("redefinicao de senha solicitada", slog.String("user_id", usuario.ID.String()))
	return resp, raw, nil
}

// ResetPassword troca a senha com um token de redefinicao valido (uso unico)
// e encerra todas as sessoes do usuario.
func (s *AuthService) ResetPassword(ctx context.Context, token, novaSenha string) error {
	if token == "" {
		return ErrInvalidResetToken
	}
	usuario, err := s.usuarioRepo.FindByResetTokenHash(ctx, auth.HashToken(token))
	if err != nil {
		if errors.Is(err, repository.ErrUsuarioNotFound) {
			return ErrInvalidResetToken
		}
		return err
	}
	if usuario.ResetTokenExp == nil || time.Now().After(*usuario.ResetTokenExp) {
		return ErrInvalidResetToken
	}
	if err := usuario.SetPassword(novaSenha, s.cfg.BcryptCost); err != nil {
		return err
	}
	usuario.ResetTokenHash = ""
	usuario.ResetTokenExp = nil
	if err := s.usuarioRepo.Update(usuario); err != nil {
		return err
	}
	return s.refreshRepo.RevokeAllForUser(ctx, usuario.ID)
}

// GetProfile retorna os dados do perfil do usuario.
func (s *AuthService) GetProfile(userID uuid.UUID) (*dto.ProfileResponse, error) {
	usuario, err := s.usuarioRepo.FindByID(userID)
	if err != nil {
		if errors.Is(err, repository.ErrUsuarioNotFound) {
			return nil, ErrUserNotFound
		}
		return nil, err
	}
	return profileOf(usuario), nil
}

// UpdateProfile atualiza os dados do perfil do usuario.
func (s *AuthService) UpdateProfile(userID uuid.UUID, req dto.UpdateProfileRequest) (*dto.ProfileResponse, error) {
	usuario, err := s.usuarioRepo.FindByID(userID)
	if err != nil {
		if errors.Is(err, repository.ErrUsuarioNotFound) {
			return nil, ErrUserNotFound
		}
		return nil, err
	}
	if req.Nome != "" {
		usuario.Nome = req.Nome
	}
	if req.Email != "" {
		usuario.Email = strings.ToLower(strings.TrimSpace(req.Email))
	}
	if req.Telefone != "" {
		usuario.Telefone = req.Telefone
	}
	if err := s.usuarioRepo.Update(usuario); err != nil {
		if errors.Is(err, repository.ErrUsuarioLoginExists) {
			return nil, ErrEmailAlreadyExists
		}
		return nil, err
	}
	return profileOf(usuario), nil
}

func profileOf(u *model.Usuario) *dto.ProfileResponse {
	return &dto.ProfileResponse{
		ID: u.ID, Nome: u.Nome, Email: u.Email, Telefone: u.Telefone,
		FotoMidiaID: u.FotoMidiaID, Tipo: u.Tipo, Login: u.Login, Situacao: u.Situacao,
		Organizacoes: []dto.OrganizacaoResumo{},
	}
}

func truncate(s string, n int) string {
	if len(s) <= n {
		return s
	}
	return s[:n]
}
