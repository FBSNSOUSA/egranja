package service

import (
	"context"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
)

// Acesso ao conteudo da midia para a IA de campo (P3-B): o worker le o
// arquivo no backend e o envia ao servico de inferencia na rede interna
// (o servico nunca recebe URL nem credencial do storage).

// Conteudo le o arquivo inteiro de uma midia ativa (ate o limite da midia).
func (s *MidiaService) Conteudo(ctx context.Context, m *model.Midia) ([]byte, error) {
	if !s.Habilitado() {
		return nil, ErrStorageOff
	}
	if m.Status != "ativo" {
		return nil, ErrMidiaPendente
	}
	info, err := s.store.Head(ctx, m.ObjectKey)
	if err != nil {
		return nil, err
	}
	if info.Size > limiteDe(m.ContentType) {
		return nil, ErrMidiaTamanho
	}
	return s.store.ReadPrefix(ctx, m.ObjectKey, info.Size)
}

// Apagar remove a midia do storage e do banco (ex.: audio com voz humana
// depois de extraidas as features, LGPD).
func (s *MidiaService) Apagar(ctx context.Context, id uuid.UUID) error {
	m, err := s.Buscar(ctx, id)
	if err != nil {
		return err
	}
	if s.Habilitado() {
		if err := s.store.Delete(ctx, m.ObjectKey); err != nil {
			return err
		}
	}
	return s.db.WithContext(ctx).Delete(&model.Midia{}, "id = ?", id).Error
}
