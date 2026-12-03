package repository

import (
	"context"
	"errors"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// ErrRefreshTokenNotFound indica hash desconhecido.
var ErrRefreshTokenNotFound = errors.New("refresh token nao encontrado")

// RefreshTokenRepository persiste refresh tokens (so o hash).
type RefreshTokenRepository struct {
	db *gorm.DB
}

// NewRefreshTokenRepository cria o repositorio.
func NewRefreshTokenRepository(db *gorm.DB) *RefreshTokenRepository {
	return &RefreshTokenRepository{db: db}
}

// Create grava um novo refresh token.
func (r *RefreshTokenRepository) Create(ctx context.Context, t *model.RefreshToken) error {
	return r.db.WithContext(ctx).Create(t).Error
}

// FindByHash busca pelo hash.
func (r *RefreshTokenRepository) FindByHash(ctx context.Context, hash string) (*model.RefreshToken, error) {
	var t model.RefreshToken
	err := r.db.WithContext(ctx).Where("token_hash = ?", hash).First(&t).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, ErrRefreshTokenNotFound
	}
	if err != nil {
		return nil, err
	}
	return &t, nil
}

// Rotate revoga atomicamente o token atual e grava o substituto. Devolve
// false se o token ja tinha sido revogado (corrida ou reuso).
func (r *RefreshTokenRepository) Rotate(ctx context.Context, current *model.RefreshToken, next *model.RefreshToken) (bool, error) {
	rotated := false
	err := r.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := tx.Create(next).Error; err != nil {
			return err
		}
		now := time.Now()
		res := tx.Model(&model.RefreshToken{}).
			Where("id = ? AND revoked_at IS NULL", current.ID).
			Updates(map[string]interface{}{"revoked_at": now, "replaced_by": next.ID})
		if res.Error != nil {
			return res.Error
		}
		if res.RowsAffected != 1 {
			return errAlreadyRevoked
		}
		rotated = true
		return nil
	})
	if errors.Is(err, errAlreadyRevoked) {
		return false, nil
	}
	return rotated, err
}

var errAlreadyRevoked = errors.New("refresh token ja revogado")

// RevokeFamily revoga todos os tokens ativos de uma familia (sessao).
func (r *RefreshTokenRepository) RevokeFamily(ctx context.Context, familiaID uuid.UUID) error {
	return r.db.WithContext(ctx).Model(&model.RefreshToken{}).
		Where("familia_id = ? AND revoked_at IS NULL", familiaID).
		Update("revoked_at", time.Now()).Error
}

// RevokeAllForUser revoga todas as sessoes do usuario.
func (r *RefreshTokenRepository) RevokeAllForUser(ctx context.Context, userID uuid.UUID) error {
	return r.db.WithContext(ctx).Model(&model.RefreshToken{}).
		Where("usuario_id = ? AND revoked_at IS NULL", userID).
		Update("revoked_at", time.Now()).Error
}

// DeleteExpired remove tokens expirados ha mais de "grace" (limpeza periodica).
func (r *RefreshTokenRepository) DeleteExpired(ctx context.Context, grace time.Duration) (int64, error) {
	res := r.db.WithContext(ctx).Where("expires_at < ?", time.Now().Add(-grace)).Delete(&model.RefreshToken{})
	return res.RowsAffected, res.Error
}
