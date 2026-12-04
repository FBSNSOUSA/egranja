package service

import (
	"context"
	"time"

	"github.com/google/uuid"
)

// ResumoCampo fornece ao assistente as medicoes estimadas da IA de campo
// (P3-B): linhas de texto com selo Beta e precisao medida, sem midia.
type ResumoCampo interface {
	ResumoAssistente(ctx context.Context, loteID uuid.UUID) []string
}

// WithCampo liga o resumo da IA de campo ao contexto do assistente.
func (s *IAService) WithCampo(c ResumoCampo) *IAService {
	s.campo = c
	return s
}

func (s *IAService) resumoCampo(loteID uuid.UUID) []string {
	if s.campo == nil {
		return nil
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	return s.campo.ResumoAssistente(ctx, loteID)
}
