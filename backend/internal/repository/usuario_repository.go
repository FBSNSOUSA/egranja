package repository

import (
	"context"
	"errors"
	"strings"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"gorm.io/gorm"
)

var (
	ErrUsuarioNotFound    = errors.New("usuario nao encontrado")
	ErrUsuarioLoginExists = errors.New("login ja cadastrado")
	ErrVinculoNotFound    = errors.New("vinculo tecnico-produtor nao encontrado")
)

// UsuarioRepository acessa a tabela usuarios e o vinculo tecnico-produtor.
type UsuarioRepository struct {
	db *gorm.DB
}

func NewUsuarioRepository(db *gorm.DB) *UsuarioRepository {
	return &UsuarioRepository{db: db}
}

// IsUniqueViolation reconhece violacao de UNIQUE do PostgreSQL (23505).
func IsUniqueViolation(err error) bool {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		return pgErr.Code == "23505"
	}
	return errors.Is(err, gorm.ErrDuplicatedKey)
}

// FindByLogin busca usuario ativo pelo login (sem diferenciar caixa).
func (r *UsuarioRepository) FindByLogin(login string) (*model.Usuario, error) {
	var usuario model.Usuario
	result := r.db.Where("lower(login) = lower(?) AND ativo = true", strings.TrimSpace(login)).First(&usuario)
	if result.Error != nil {
		if errors.Is(result.Error, gorm.ErrRecordNotFound) {
			return nil, ErrUsuarioNotFound
		}
		return nil, result.Error
	}
	return &usuario, nil
}

// FindByID busca usuario ativo pelo ID.
func (r *UsuarioRepository) FindByID(id uuid.UUID) (*model.Usuario, error) {
	var usuario model.Usuario
	result := r.db.Where("id = ? AND ativo = true", id).First(&usuario)
	if result.Error != nil {
		if errors.Is(result.Error, gorm.ErrRecordNotFound) {
			return nil, ErrUsuarioNotFound
		}
		return nil, result.Error
	}
	return &usuario, nil
}

// FindAnyByID busca usuario pelo ID, ativo ou nao (administracao).
func (r *UsuarioRepository) FindAnyByID(ctx context.Context, id uuid.UUID) (*model.Usuario, error) {
	var usuario model.Usuario
	err := r.db.WithContext(ctx).Where("id = ?", id).First(&usuario).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, ErrUsuarioNotFound
	}
	if err != nil {
		return nil, err
	}
	return &usuario, nil
}

// Create insere o usuario. Login ou e-mail repetido (sem caixa) -> ErrUsuarioLoginExists.
func (r *UsuarioRepository) Create(usuario *model.Usuario) error {
	err := r.db.Create(usuario).Error
	if err != nil && IsUniqueViolation(err) {
		return ErrUsuarioLoginExists
	}
	return err
}

// Update grava todas as colunas do usuario. E-mail repetido -> ErrUsuarioLoginExists.
func (r *UsuarioRepository) Update(usuario *model.Usuario) error {
	err := r.db.Save(usuario).Error
	if err != nil && IsUniqueViolation(err) {
		return ErrUsuarioLoginExists
	}
	return err
}

// FindByEmail busca usuario ativo pelo e-mail (sem diferenciar caixa).
func (r *UsuarioRepository) FindByEmail(email string) (*model.Usuario, error) {
	var usuario model.Usuario
	result := r.db.Where("lower(email) = lower(?) AND ativo = true", strings.TrimSpace(email)).First(&usuario)
	if result.Error != nil {
		if errors.Is(result.Error, gorm.ErrRecordNotFound) {
			return nil, ErrUsuarioNotFound
		}
		return nil, result.Error
	}
	return &usuario, nil
}

// FindByResetTokenHash busca usuario ativo com o hash de reset informado.
func (r *UsuarioRepository) FindByResetTokenHash(ctx context.Context, hash string) (*model.Usuario, error) {
	var usuario model.Usuario
	err := r.db.WithContext(ctx).Where("reset_token_hash = ? AND ativo = true", hash).First(&usuario).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, ErrUsuarioNotFound
	}
	if err != nil {
		return nil, err
	}
	return &usuario, nil
}

// ListByTipo lista usuarios de um tipo (admin), com paginacao.
func (r *UsuarioRepository) ListByTipo(ctx context.Context, tipo string, page, pageSize int) ([]model.Usuario, int64, error) {
	var (
		users []model.Usuario
		total int64
	)
	q := r.db.WithContext(ctx).Model(&model.Usuario{}).Where("tipo = ?", tipo)
	if err := q.Count(&total).Error; err != nil {
		return nil, 0, err
	}
	err := q.Order("nome ASC").Offset((page - 1) * pageSize).Limit(pageSize).Find(&users).Error
	return users, total, err
}

// FindProdutoresByTecnicoID lista os produtores ativos vinculados ao tecnico.
func (r *UsuarioRepository) FindProdutoresByTecnicoID(tecnicoID uuid.UUID) ([]model.Usuario, error) {
	var usuarios []model.Usuario
	result := r.db.
		Joins("JOIN tecnico_produtores ON tecnico_produtores.produtor_id = usuarios.id").
		Where("tecnico_produtores.tecnico_id = ? AND usuarios.ativo = true", tecnicoID).
		Order("usuarios.nome ASC").
		Find(&usuarios)
	if result.Error != nil {
		return nil, result.Error
	}
	return usuarios, nil
}

// VincularTecnico cria o vinculo tecnico-produtor (idempotente).
func (r *UsuarioRepository) VincularTecnico(ctx context.Context, tecnicoID, produtorID uuid.UUID) error {
	return r.db.WithContext(ctx).Exec(
		`INSERT INTO tecnico_produtores (tecnico_id, produtor_id) VALUES (?, ?)
		 ON CONFLICT (tecnico_id, produtor_id) DO NOTHING`, tecnicoID, produtorID).Error
}

// DesvincularTecnico remove o vinculo tecnico-produtor.
func (r *UsuarioRepository) DesvincularTecnico(ctx context.Context, tecnicoID, produtorID uuid.UUID) error {
	res := r.db.WithContext(ctx).Where("tecnico_id = ? AND produtor_id = ?", tecnicoID, produtorID).
		Delete(&model.TecnicoProdutor{})
	if res.Error != nil {
		return res.Error
	}
	if res.RowsAffected == 0 {
		return ErrVinculoNotFound
	}
	return nil
}
