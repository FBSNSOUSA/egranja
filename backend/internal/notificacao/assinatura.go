package notificacao

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm/clause"
)

// ErrPushDesligado indica ntfy nao configurado.
var ErrPushDesligado = errors.New("push nao configurado no servidor")

// ValidadeTokenPush e a validade do token de leitura emitido ao app.
const ValidadeTokenPush = 90 * 24 * time.Hour

// AssinaturaPush e o que o app precisa para assinar o proprio topico no ntfy.
type AssinaturaPush struct {
	ServidorURL string    `json:"servidor_url"`
	Topico      string    `json:"topico"`
	Token       string    `json:"token"`
	ExpiraEm    time.Time `json:"expira_em"`
}

// EmitirAssinaturaPush cria (ou rotaciona) o usuario so-leitura do ntfy do
// usuario e devolve um token novo. O topico e estavel e impossivel de adivinhar;
// com deny-all, so esse token le o topico e so o backend publica.
func (s *Service) EmitirAssinaturaPush(ctx context.Context, assinante Assinante, publicURL string, usuarioID uuid.UUID) (*AssinaturaPush, error) {
	if assinante == nil || s.opt.Pusher == nil {
		return nil, ErrPushDesligado
	}
	var a model.NtfyAssinatura
	res := s.db.WithContext(ctx).Where("usuario_id = ?", usuarioID).Limit(1).Find(&a)
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 {
		rnd, err := randomString(22)
		if err != nil {
			return nil, err
		}
		a = model.NtfyAssinatura{
			UsuarioID:   usuarioID,
			Topico:      "egr-" + rnd,
			NtfyUsuario: "egr-u-" + strings.ReplaceAll(usuarioID.String(), "-", "")[:20],
			CreatedAt:   time.Now().UTC(),
		}
	}
	token, expira, err := assinante.CriarLeitor(ctx, a.NtfyUsuario, a.Topico, ValidadeTokenPush)
	if err != nil {
		return nil, err
	}
	a.TokenExpiraEm = &expira
	a.UpdatedAt = time.Now().UTC()
	if err := s.db.WithContext(ctx).Clauses(clause.OnConflict{
		Columns:   []clause.Column{{Name: "usuario_id"}},
		DoUpdates: clause.AssignmentColumns([]string{"token_expira_em", "updated_at"}),
	}).Create(&a).Error; err != nil {
		return nil, err
	}
	return &AssinaturaPush{ServidorURL: strings.TrimRight(publicURL, "/"), Topico: a.Topico, Token: token, ExpiraEm: expira}, nil
}

// RevogarAssinaturaPush apaga o usuario ntfy e a assinatura (logout do aparelho).
func (s *Service) RevogarAssinaturaPush(ctx context.Context, assinante Assinante, usuarioID uuid.UUID) error {
	var a model.NtfyAssinatura
	res := s.db.WithContext(ctx).Where("usuario_id = ?", usuarioID).Limit(1).Find(&a)
	if res.Error != nil || res.RowsAffected == 0 {
		return res.Error
	}
	if assinante != nil {
		if err := assinante.RemoverLeitor(ctx, a.NtfyUsuario); err != nil {
			s.log.Warn("falha ao remover leitor ntfy", "error", err)
		}
	}
	return s.db.WithContext(ctx).Delete(&model.NtfyAssinatura{}, "usuario_id = ?", usuarioID).Error
}
