package server

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Ligacoes cruzadas entre os pacotes da Fase 2, feitas na integracao.

// jobsIntegracao devolve os jobs que ligam um pacote a outro.
func (s *Server) jobsIntegracao() []service.Job {
	var jobs []service.Job
	if s.alertas != nil && s.Notificacoes != nil {
		// Alertas zootecnicos (P2-A) -> central + push (P2-C). Cada alerta
		// e notificado uma vez (notificado_em); falha tenta no proximo ciclo.
		aj := &service.AlertasJob{Alertas: s.alertas, Notif: s.Notificacoes, Logger: s.logger}
		jobs = append(jobs, service.Job{Nome: "alertas-zootecnicos-notificar", Spec: "*/30 * * * *", Timeout: 10 * time.Minute, Run: aj.Run})
	}
	return jobs
}

// notificadorAdmins entrega os alertas operacionais do registro de IA e do
// WhatsApp (P2-D) aos administradores ativos pela central + push (P2-C, D42).
// Implementa ai.Notifier / service.AdminNotifier.
type notificadorAdmins struct {
	db     *gorm.DB
	notif  *notificacao.Service
	tipo   notificacao.Tipo
	logger *slog.Logger
}

func (n notificadorAdmins) NotificarAdmins(ctx context.Context, titulo, mensagem string) {
	n.logger.Warn("alerta para administradores", slog.String("titulo", titulo), slog.String("mensagem", mensagem))
	if n.notif == nil {
		return
	}
	var ids []uuid.UUID
	if err := n.db.WithContext(ctx).Raw(`SELECT id FROM usuarios WHERE tipo = ? AND ativo`, model.TipoAdmin).Scan(&ids).Error; err != nil {
		n.logger.Error("admins nao encontrados para o alerta", slog.Any("error", err))
		return
	}
	m := notificacao.Mensagem{Tipo: n.tipo, Titulo: titulo, Corpo: mensagem, Prioridade: notificacao.PrioridadeAlta,
		Dados: map[string]interface{}{"rota": "/admin"}}
	if err := n.notif.EnviarParaUsuarios(ctx, ids, m); err != nil {
		n.logger.Error("falha ao notificar admins", slog.Any("error", err))
	}
}

// pdfFechamento entrega ao WhatsApp (template de fechamento da Cloud API,
// P2-D) o PDF real do relatorio de fechamento do P2-A (REQ-004).
type pdfFechamento struct {
	lotes      *repository.LoteRepository
	relatorios *service.RelatorioService
}

func (p pdfFechamento) PDFFechamento(_ context.Context, loteID uuid.UUID) ([]byte, error) {
	lote, err := p.lotes.FindByID(loteID)
	if err != nil {
		return nil, err
	}
	if lote.Status != "finalizado" || lote.DataFinalizacao == nil {
		return nil, errors.New("lote sem fechamento")
	}
	return p.relatorios.GerarRelatorioPDF(lote)
}

// registrarRetencaoSync expurga o log do protocolo de sync (P2-B): operacoes
// aplicadas (idempotencia por op_id) e conflitos resolvidos. Depois do prazo
// (RETENCAO_SYNC_DIAS, padrao 90), reenviar um op_id antigo vira uma edicao
// comum do mesmo registro (o id e do cliente), sem duplicar.
func (s *Server) registrarRetencaoSync() {
	if s.retencao == nil {
		return
	}
	dias := func(p privacidade.Politica) int { return p.SyncDias }
	s.retencao.Registrar(privacidade.Expurgador{
		Nome: "sync_ops", Dias: dias,
		Expurgar: func(ctx context.Context, db *gorm.DB, corte time.Time) (int64, error) {
			res := db.WithContext(ctx).Exec(`DELETE FROM sync_ops WHERE received_at < ?`, corte)
			return res.RowsAffected, res.Error
		},
	})
	s.retencao.Registrar(privacidade.Expurgador{
		Nome: "sync_conflicts", Dias: dias,
		Expurgar: func(ctx context.Context, db *gorm.DB, corte time.Time) (int64, error) {
			res := db.WithContext(ctx).Exec(`DELETE FROM sync_conflicts WHERE created_at < ?`, corte)
			return res.RowsAffected, res.Error
		},
	})
}
