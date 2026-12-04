package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/google/uuid"
)

// Ponte alertas zootecnicos (P2-A) -> notificacoes (P2-C, D42).

// PendentesNotificacao devolve os alertas ativos ainda nao notificados,
// inclusive os gravados fora do job (ao abrir a tela de alertas).
func (s *AlertaService) PendentesNotificacao() ([]model.AlertaRegistro, error) {
	var regs []model.AlertaRegistro
	err := s.db.Where("status = 'ativo' AND notificado_em IS NULL").Order("primeira_ocorrencia").Find(&regs).Error
	return regs, err
}

// AlertasNotificador entrega os alertas (notificacao.Service).
type AlertasNotificador interface {
	DestinatariosLote(ctx context.Context, loteID uuid.UUID, incluirTecnicos bool) ([]uuid.UUID, error)
	EnviarParaUsuarios(ctx context.Context, usuarios []uuid.UUID, m notificacao.Mensagem) error
}

// AlertasJob avalia os lotes ativos, envia cada alerta novo uma unica vez a
// quem acompanha a granja e marca notificado_em. Alertas CRITICA vao tambem
// aos tecnicos vinculados ao produtor.
type AlertasJob struct {
	Alertas *AlertaService
	Notif   AlertasNotificador
	Logger  *slog.Logger
}

// Run executa o job (agendado pelo scheduler, com lock de lider).
func (j *AlertasJob) Run(ctx context.Context) error {
	if _, err := j.Alertas.AvaliarLotesAtivos(); err != nil {
		return fmt.Errorf("avaliar lotes ativos: %w", err)
	}
	pendentes, err := j.Alertas.PendentesNotificacao()
	if err != nil {
		return err
	}
	var enviados []uuid.UUID
	var errs []error
	for _, a := range pendentes {
		if ctx.Err() != nil {
			break
		}
		critico := a.Prioridade == string(PrioridadeCritica)
		ids, err := j.Notif.DestinatariosLote(ctx, a.LoteID, critico)
		if err == nil {
			err = j.Notif.EnviarParaUsuarios(ctx, ids, MensagemAlerta(a))
		}
		if err != nil {
			errs = append(errs, err)
			j.Logger.Warn("alerta nao notificado; nova tentativa no proximo ciclo",
				slog.String("alerta_id", a.ID.String()), slog.Any("error", err))
			continue
		}
		enviados = append(enviados, a.ID)
	}
	if err := j.Alertas.MarcarNotificados(enviados); err != nil {
		errs = append(errs, err)
	}
	return errors.Join(errs...)
}

// MensagemAlerta monta a notificacao de um alerta gravado.
func MensagemAlerta(a model.AlertaRegistro) notificacao.Mensagem {
	titulo, prio := "Alerta do lote", notificacao.PrioridadeNormal
	switch AlertaPrioridade(a.Prioridade) {
	case PrioridadeCritica:
		titulo, prio = "Alerta critico do lote", notificacao.PrioridadeCritica
	case PrioridadeAlta:
		prio = notificacao.PrioridadeAlta
	}
	return notificacao.Mensagem{
		Tipo:       notificacao.TipoAlertaZootecnico,
		Titulo:     titulo,
		Corpo:      a.Mensagem,
		Prioridade: prio,
		Dados: map[string]interface{}{
			"lote_id": a.LoteID.String(), "alerta_id": a.ID.String(), "tipo": a.Tipo,
			"prioridade": a.Prioridade, "rota": "/lotes/" + a.LoteID.String(),
		},
	}
}
