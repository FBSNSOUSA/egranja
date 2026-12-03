package service

import (
	"context"
	"errors"
	"strings"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/google/uuid"
)

var (
	// ErrNotTecnico: o usuario alvo nao e tecnico.
	ErrNotTecnico = errors.New("usuario nao e tecnico")
	// ErrNotProdutor: o usuario alvo nao e produtor ativo.
	ErrNotProdutor = errors.New("usuario nao e produtor ativo")
)

// AdminService implementa a administracao de tecnicos e vinculos (D10).
type AdminService struct {
	usuarios   *repository.UsuarioRepository
	refresh    *repository.RefreshTokenRepository
	bcryptCost int
}

// NewAdminService cria o servico.
func NewAdminService(usuarios *repository.UsuarioRepository, refresh *repository.RefreshTokenRepository, bcryptCost int) *AdminService {
	return &AdminService{usuarios: usuarios, refresh: refresh, bcryptCost: bcryptCost}
}

// ToAdminResponse converte o model para a resposta de administracao.
func ToAdminResponse(u *model.Usuario) dto.UsuarioAdminResponse {
	return dto.UsuarioAdminResponse{
		ID: u.ID, Nome: u.Nome, Email: u.Email, Telefone: u.Telefone,
		Tipo: u.Tipo, Ativo: u.Ativo, CreatedAt: u.CreatedAt,
	}
}

// CreateUser cria um usuario de um tipo especifico (tecnico ou admin).
func (s *AdminService) CreateUser(ctx context.Context, tipo, nome, email, telefone, senha string) (*model.Usuario, error) {
	email = strings.ToLower(strings.TrimSpace(email))
	u := &model.Usuario{
		Login: email, Email: email, Nome: strings.TrimSpace(nome),
		Telefone: strings.TrimSpace(telefone), Tipo: tipo, Ativo: true,
	}
	if err := u.SetPassword(senha, s.bcryptCost); err != nil {
		return nil, err
	}
	if err := s.usuarios.Create(u); err != nil {
		if errors.Is(err, repository.ErrUsuarioLoginExists) {
			return nil, ErrEmailAlreadyExists
		}
		return nil, err
	}
	return u, nil
}

// CreateTecnico cria um tecnico.
func (s *AdminService) CreateTecnico(ctx context.Context, req dto.CreateTecnicoRequest) (*model.Usuario, error) {
	return s.CreateUser(ctx, model.TipoTecnico, req.Nome, req.Email, req.Telefone, req.Senha)
}

// ListByTipo lista usuarios de um tipo.
func (s *AdminService) ListByTipo(ctx context.Context, tipo string, page, pageSize int) ([]model.Usuario, int64, error) {
	return s.usuarios.ListByTipo(ctx, tipo, page, pageSize)
}

func (s *AdminService) tecnico(ctx context.Context, id uuid.UUID) (*model.Usuario, error) {
	u, err := s.usuarios.FindAnyByID(ctx, id)
	if err != nil {
		if errors.Is(err, repository.ErrUsuarioNotFound) {
			return nil, ErrUserNotFound
		}
		return nil, err
	}
	if u.Tipo != model.TipoTecnico {
		return nil, ErrNotTecnico
	}
	return u, nil
}

// GetTecnico devolve um tecnico.
func (s *AdminService) GetTecnico(ctx context.Context, id uuid.UUID) (*model.Usuario, error) {
	return s.tecnico(ctx, id)
}

// UpdateTecnico altera nome, telefone e ativo. Desativar encerra as sessoes.
func (s *AdminService) UpdateTecnico(ctx context.Context, id uuid.UUID, req dto.UpdateTecnicoRequest) (*model.Usuario, error) {
	u, err := s.tecnico(ctx, id)
	if err != nil {
		return nil, err
	}
	if req.Nome != nil {
		u.Nome = strings.TrimSpace(*req.Nome)
	}
	if req.Telefone != nil {
		u.Telefone = strings.TrimSpace(*req.Telefone)
	}
	desativou := false
	if req.Ativo != nil {
		desativou = u.Ativo && !*req.Ativo
		u.Ativo = *req.Ativo
	}
	if err := s.usuarios.Update(u); err != nil {
		return nil, err
	}
	if desativou {
		if err := s.refresh.RevokeAllForUser(ctx, u.ID); err != nil {
			return nil, err
		}
	}
	return u, nil
}

// DeactivateTecnico desativa o tecnico (sem apagar historico de chat).
func (s *AdminService) DeactivateTecnico(ctx context.Context, id uuid.UUID) error {
	f := false
	_, err := s.UpdateTecnico(ctx, id, dto.UpdateTecnicoRequest{Ativo: &f})
	return err
}

// ListProdutoresDoTecnico lista os produtores vinculados.
func (s *AdminService) ListProdutoresDoTecnico(ctx context.Context, tecnicoID uuid.UUID) ([]model.Usuario, error) {
	if _, err := s.tecnico(ctx, tecnicoID); err != nil {
		return nil, err
	}
	return s.usuarios.FindProdutoresByTecnicoID(tecnicoID)
}

// Vincular liga o tecnico a um produtor ativo.
func (s *AdminService) Vincular(ctx context.Context, tecnicoID, produtorID uuid.UUID) error {
	if _, err := s.tecnico(ctx, tecnicoID); err != nil {
		return err
	}
	p, err := s.usuarios.FindAnyByID(ctx, produtorID)
	if err != nil {
		if errors.Is(err, repository.ErrUsuarioNotFound) {
			return ErrNotProdutor
		}
		return err
	}
	if p.Tipo != model.TipoProdutor || !p.Ativo {
		return ErrNotProdutor
	}
	return s.usuarios.VincularTecnico(ctx, tecnicoID, produtorID)
}

// Desvincular remove o vinculo.
func (s *AdminService) Desvincular(ctx context.Context, tecnicoID, produtorID uuid.UUID) error {
	if _, err := s.tecnico(ctx, tecnicoID); err != nil {
		return err
	}
	return s.usuarios.DesvincularTecnico(ctx, tecnicoID, produtorID)
}
