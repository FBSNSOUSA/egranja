package server

import (
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/service"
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
