package cobranca

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// ErrWebhookToken: token do webhook ausente ou errado (401).
var ErrWebhookToken = errors.New("token do webhook invalido")

// ResultadoWebhook informa o que aconteceu com o evento.
type ResultadoWebhook struct {
	Duplicado bool
	FaturaID  *uuid.UUID
}

// ProcessarWebhook valida o token, grava o evento (idempotencia por gateway
// + id do evento) e aplica o efeito na fatura (D92). Reenvio do mesmo evento
// nao faz nada de novo.
func (s *Service) ProcessarWebhook(ctx context.Context, gatewayNome string, h http.Header, body []byte) (*ResultadoWebhook, error) {
	if s.gw == nil || gatewayNome != s.gw.Nome() {
		return nil, ErrNaoEncontrado
	}
	if !s.gw.VerificarWebhook(h) {
		return nil, ErrWebhookToken
	}
	ev, err := s.gw.InterpretarWebhook(body)
	if err != nil {
		return nil, negocio(http.StatusBadRequest, "WEBHOOK_INVALIDO", "Evento ilegível.")
	}
	return s.aplicarEvento(ctx, gatewayNome, ev, body)
}

func (s *Service) aplicarEvento(ctx context.Context, gatewayNome string, ev *EventoWebhook, body []byte) (*ResultadoWebhook, error) {
	if !json.Valid(body) {
		body, _ = json.Marshal(map[string]string{"raw": string(body)})
	}
	out := &ResultadoWebhook{}
	var pagaAgora *Fatura
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		res := tx.Exec(`INSERT INTO gateway_eventos (gateway, evento_id, tipo, payload) VALUES (?, ?, ?, ?::jsonb)
			ON CONFLICT (gateway, evento_id) DO NOTHING`, gatewayNome, ev.ID, ev.Tipo, string(body))
		if res.Error != nil {
			return res.Error
		}
		if res.RowsAffected == 0 {
			out.Duplicado = true
			return nil
		}
		var f Fatura
		q := tx.Clauses().Where("gateway = ? AND gateway_cobranca_id = ?", gatewayNome, ev.CobrancaID)
		err := q.First(&f).Error
		if errors.Is(err, gorm.ErrRecordNotFound) && ev.Referencia != "" {
			if id, perr := uuid.Parse(ev.Referencia); perr == nil {
				err = tx.First(&f, "id = ?", id).Error
			}
		}
		if errors.Is(err, gorm.ErrRecordNotFound) {
			return tx.Exec(`UPDATE gateway_eventos SET processado_em = now(), erro = 'fatura nao encontrada' WHERE gateway = ? AND evento_id = ?`,
				gatewayNome, ev.ID).Error
		}
		if err != nil {
			return err
		}
		out.FaturaID = &f.ID
		upd := map[string]interface{}{}
		switch {
		case ev.Pago && f.Status != FaturaPaga:
			pagoEm := s.now()
			if ev.PagoEm != nil {
				pagoEm = *ev.PagoEm
			}
			upd["status"], upd["paga_em"] = FaturaPaga, pagoEm
			f.Status, f.PagaEm = FaturaPaga, &pagoEm
			pagaAgora = &f
		case ev.Cancelado && f.Status == FaturaPendente:
			upd["status"] = FaturaCancelada
		case ev.Estornado && f.Status == FaturaPaga:
			upd["status"] = FaturaEstornada
		}
		if len(upd) > 0 {
			if err := tx.Model(&Fatura{}).Where("id = ?", f.ID).Updates(upd).Error; err != nil {
				return err
			}
		}
		return tx.Exec(`UPDATE gateway_eventos SET processado_em = now() WHERE gateway = ? AND evento_id = ?`, gatewayNome, ev.ID).Error
	})
	if err != nil {
		return nil, err
	}
	if pagaAgora != nil {
		s.aposPagamento(ctx, pagaAgora)
	}
	return out, nil
}

// aposPagamento agenda a NFS-e (se ligada) e avisa o pagador.
func (s *Service) aposPagamento(ctx context.Context, f *Fatura) {
	if s.nfse && s.gw != nil && f.GatewayCobrancaID != nil {
		st, nid, url := "erro", "", ""
		n, err := s.gw.AgendarNFSe(ctx, PedidoNFSe{CobrancaID: *f.GatewayCobrancaID, ValorCentavos: f.ValorCentavos,
			Descricao: s.nfseD, Referencia: f.ID.String()})
		if err != nil {
			s.log.Warn("NFS-e nao agendada", slog.String("fatura", f.ID.String()), slog.Any("error", err))
		} else {
			st, nid, url = n.Status, n.ID, n.URL
		}
		_ = s.db.WithContext(ctx).Model(&Fatura{}).Where("id = ?", f.ID).
			Updates(map[string]interface{}{"nfse_status": st, "nfse_id": vazioNil(nid), "nfse_url": vazioNil(url)}).Error
	}
	var dest []uuid.UUID
	s.db.WithContext(ctx).Raw(`SELECT a.usuario_id FROM assinaturas a WHERE a.id = ? AND a.usuario_id IS NOT NULL
		UNION SELECT m.usuario_id FROM assinaturas a JOIN organizacao_membros m ON m.organizacao_id = a.organizacao_id AND m.papel = 'gestor'
		WHERE a.id = ?`, f.AssinaturaID, f.AssinaturaID).Scan(&dest)
	s.notificar(ctx, dest, "Pagamento confirmado", fmt.Sprintf("Recebemos o pagamento de %s. Obrigado!", Reais(f.ValorCentavos)))
}

// SimularPagamento (so desenvolvimento com o gateway fake) confirma uma
// fatura como se o webhook do gateway tivesse chegado.
func (s *Service) SimularPagamento(ctx context.Context, faturaID uuid.UUID) error {
	if s.gw == nil || s.gw.Nome() != "fake" {
		return ErrNaoEncontrado
	}
	var f Fatura
	if err := s.db.WithContext(ctx).First(&f, "id = ?", faturaID).Error; err != nil {
		return ErrNaoEncontrado
	}
	cob := ""
	if f.GatewayCobrancaID != nil {
		cob = *f.GatewayCobrancaID
	}
	ev := &EventoWebhook{ID: "evt_fake_" + uuid.NewString(), Tipo: "PAYMENT_RECEIVED", CobrancaID: cob, Referencia: f.ID.String(), Pago: true}
	body, _ := json.Marshal(map[string]interface{}{"id": ev.ID, "event": ev.Tipo, "payment": map[string]string{"id": cob, "externalReference": f.ID.String()}})
	_, err := s.aplicarEvento(ctx, "fake", ev, body)
	return err
}

// Ciclo gera as faturas do proximo periodo das assinaturas ativas vencidas
// (recorrencia feita pelo Granjex, D87) e tenta de novo as cobrancas que
// falharam no gateway. Roda todo dia.
func (s *Service) Ciclo(ctx context.Context) (int, error) {
	hoje := s.Hoje()
	var ids []uuid.UUID
	if err := s.db.WithContext(ctx).Raw(`SELECT id FROM assinaturas WHERE status = 'ativa' AND periodo_fim IS NOT NULL AND periodo_fim <= ?`,
		hoje).Scan(&ids).Error; err != nil {
		return 0, err
	}
	geradas := 0
	for _, id := range ids {
		var nova []*Fatura
		var cancelar []string
		err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
			if err := lockConta(tx, id); err != nil {
				return err
			}
			var a Assinatura
			if err := tx.First(&a, "id = ?", id).Error; err != nil {
				return err
			}
			for i := 0; i < 3 && a.Status == StatusAtiva && a.PeriodoFim != nil && !a.PeriodoFim.After(hoje); i++ {
				inicio := a.PeriodoFim.Time
				fim := inicio.AddDate(0, 1, 0)
				if err := tx.Model(&a).Updates(map[string]interface{}{"periodo_inicio": NovaData(inicio), "periodo_fim": NovaData(fim)}).Error; err != nil {
					return err
				}
				a.PeriodoInicio, a.PeriodoFim = PData(inicio), PData(fim)
				var f *Fatura
				var canc []string
				var err error
				if a.PagadorTipo == PagadorProdutor {
					var p Plano
					if err := tx.First(&p, "id = ?", a.PlanoID).Error; err != nil {
						return err
					}
					f, canc, err = s.reprecificarPeriodo(ctx, tx, &a, p.PrecoCentavos,
						Itens{{Descricao: "Plano " + p.Nome + " (" + p.FaixaTexto() + ")"}}, "Granjex: plano "+p.Nome)
				} else {
					f, canc, err = s.reprecificarPatrocinio(ctx, tx, &a)
				}
				if err != nil {
					return err
				}
				if f != nil {
					nova = append(nova, f)
				}
				cancelar = append(cancelar, canc...)
			}
			return nil
		})
		if err != nil {
			s.log.Error("ciclo de cobranca falhou para a assinatura", slog.String("assinatura", id.String()), slog.Any("error", err))
			continue
		}
		s.cancelarNoGateway(ctx, cancelar)
		for _, f := range nova {
			s.cobrarNoGateway(ctx, f)
			geradas++
		}
	}
	// Cobrancas sem id no gateway (falha anterior): nova tentativa.
	var pendentes []Fatura
	s.db.WithContext(ctx).Where("status = 'pendente' AND gateway_cobranca_id IS NULL AND created_at < ?", s.now().Add(-10*time.Minute)).
		Limit(100).Find(&pendentes)
	for i := range pendentes {
		s.cobrarNoGateway(ctx, &pendentes[i])
	}
	return geradas, nil
}
