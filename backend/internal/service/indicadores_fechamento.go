package service

import (
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
	"gorm.io/gorm/clause"
)

// ResultadoFinalizacao e o lote finalizado com o snapshot oficial.
type ResultadoFinalizacao struct {
	Lote       *model.Lote
	Fechamento model.LoteFechamento
	// SobraTransferidaPara e o lote que recebeu a sobra (nil se pendente/sem sobra).
	SobraTransferidaPara *uuid.UUID
	EmCarencia           []MedicamentoCarencia
}

// FinalizarLote fecha o lote numa unica transacao (D22, GO-005):
//  1. trava o lote e confere que esta ativo;
//  2. valida data, aves entregues e carencia (D26: bloqueia sem justificativa);
//  3. grava a sobra como feed_receipt origem 'sobra_final';
//  4. calcula e grava o snapshot oficial (lote_fechamentos);
//  5. atualiza o lote e resolve os alertas ativos;
//  6. com transferir_sobra, lanca a sobra como 'remanescente_anterior' no lote
//     ativo do mesmo galpao, ou deixa pendente para o proximo lote criado.
func (s *IndicadoresService) FinalizarLote(lote *model.Lote, req dto.FinalizarLoteRequest, usuarioID uuid.UUID) (*ResultadoFinalizacao, error) {
	data, err := time.Parse("2006-01-02", req.DataFinalizacao)
	if err != nil {
		return nil, erroDominio(http.StatusBadRequest, CodeDataFormatoInvalid, "Data de finalizacao invalida. Use AAAA-MM-DD.", nil)
	}
	sobra := 0.0
	if req.SobraRacaoKg != nil {
		sobra = *req.SobraRacaoKg
	}
	justificativa := ""
	if req.CarenciaJustificativa != nil {
		justificativa = strings.TrimSpace(*req.CarenciaJustificativa)
	}

	res := &ResultadoFinalizacao{}
	err = s.db.Transaction(func(tx *gorm.DB) error {
		var l model.Lote
		if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).Where("id = ?", lote.ID).First(&l).Error; err != nil {
			return err
		}
		l.Galpao = lote.Galpao
		if !l.IsAtivo() {
			return erroDominio(http.StatusConflict, CodeLoteFinalizado, "Lote ja foi finalizado.", nil)
		}

		d, loc, err := s.carregarDados(tx, &l)
		if err != nil {
			return err
		}
		hoje := model.DataCivil(s.agora(), loc)
		if data.Before(l.DataAlojamento) || data.After(hoje) {
			return erroDominio(http.StatusUnprocessableEntity, CodeDataForaDoLote,
				"A data de finalizacao deve estar entre o alojamento e hoje.",
				map[string]interface{}{"data_minima": l.DataAlojamento.Format("2006-01-02"), "data_maxima": hoje.Format("2006-01-02")})
		}
		vivas := l.Quantidade - baixasAte(d.Baixas, data)
		if req.AvesEntregues > vivas {
			return erroDominio(http.StatusUnprocessableEntity, CodeEntreguesExcede,
				fmt.Sprintf("Aves entregues (%d) maior que as aves vivas registradas (%d).", req.AvesEntregues, vivas),
				map[string]interface{}{"aves_vivas": vivas})
		}

		meds, err := medicamentosDoLote(tx, l.ID)
		if err != nil {
			return err
		}
		res.EmCarencia = MedicamentosEmCarencia(meds, data)
		if len(res.EmCarencia) > 0 && len([]rune(justificativa)) < 10 {
			return erroDominio(http.StatusConflict, CodeLoteEmCarencia,
				"Lote com medicamento em periodo de carencia na data do abate. Informe a justificativa (minimo 10 caracteres) para finalizar.",
				map[string]interface{}{"medicamentos": res.EmCarencia})
		}

		if sobra > 0 {
			fr := model.FeedReceipt{LoteID: l.ID, QuantidadeKg: sobra, DataRecebimento: data, Origem: "sobra_final"}
			if err := tx.Create(&fr).Error; err != nil {
				return err
			}
		}

		fe := CalcularFechamento(d, DadosFechamento{Data: data, AvesEntregues: req.AvesEntregues, PesoEntregueG: req.PesoEntregueG, SobraKg: sobra})
		fe.LoteID = l.ID
		fe.FinalizadoPor = &usuarioID
		if len(res.EmCarencia) > 0 {
			fe.CarenciaJustificativa = &justificativa
		}
		if err := tx.Create(&fe).Error; err != nil {
			return err
		}
		res.Fechamento = fe

		l.Status = "finalizado"
		l.DataFinalizacao = &data
		l.AvesEntregues = &req.AvesEntregues
		l.PesoEntregueG = &req.PesoEntregueG
		l.SobraTransferir = req.TransferirSobra && sobra > 0
		if err := tx.Model(&model.Lote{}).Where("id = ?", l.ID).Updates(map[string]interface{}{
			"status": l.Status, "data_finalizacao": data, "aves_entregues": req.AvesEntregues,
			"peso_entregue_g": req.PesoEntregueG, "sobra_transferir": l.SobraTransferir,
		}).Error; err != nil {
			return err
		}

		agora := s.agora()
		if err := tx.Model(&model.AlertaRegistro{}).Where("lote_id = ? AND status = 'ativo'", l.ID).
			Updates(map[string]interface{}{"status": "resolvido", "resolvido_em": agora}).Error; err != nil {
			return err
		}

		if l.SobraTransferir {
			var destino model.Lote
			q := tx.Where("galpao_id = ? AND status = 'ativo' AND id <> ?", l.GalpaoID, l.ID).Order("data_alojamento DESC").Limit(1).Find(&destino)
			if q.Error != nil {
				return q.Error
			}
			if q.RowsAffected > 0 {
				if err := transferirSobra(tx, &l, &destino, sobra); err != nil {
					return err
				}
				res.SobraTransferidaPara = &destino.ID
				l.SobraTransferidaLoteID = &destino.ID
			}
		}
		res.Lote = &l
		return nil
	})
	if err != nil {
		return nil, err
	}
	return res, nil
}

func transferirSobra(tx *gorm.DB, origem, destino *model.Lote, kg float64) error {
	forn := "Sobra do lote anterior"
	ref := "lote " + origem.ID.String()[:8]
	data := destino.DataAlojamento
	if origem.DataFinalizacao != nil && origem.DataFinalizacao.After(data) {
		data = *origem.DataFinalizacao
	}
	fr := model.FeedReceipt{LoteID: destino.ID, QuantidadeKg: kg, DataRecebimento: data,
		Fornecedor: &forn, LoteRacao: &ref, Origem: "remanescente_anterior"}
	if err := tx.Create(&fr).Error; err != nil {
		return err
	}
	return tx.Model(&model.Lote{}).Where("id = ?", origem.ID).Update("sobra_transferida_lote_id", destino.ID).Error
}

// TransferirSobraPendente lanca no lote recem-criado a sobra que o lote
// anterior do mesmo galpao marcou para transferir (D22). Idempotente.
func (s *IndicadoresService) TransferirSobraPendente(novo *model.Lote) (bool, error) {
	transferiu := false
	err := s.db.Transaction(func(tx *gorm.DB) error {
		var origem model.Lote
		q := tx.Clauses(clause.Locking{Strength: "UPDATE"}).
			Where("galpao_id = ? AND status = 'finalizado' AND sobra_transferir AND sobra_transferida_lote_id IS NULL AND id <> ?", novo.GalpaoID, novo.ID).
			Order("data_finalizacao DESC").Limit(1).Find(&origem)
		if q.Error != nil || q.RowsAffected == 0 {
			return q.Error
		}
		var sobra float64
		if err := tx.Raw(`SELECT COALESCE(SUM(quantidade_kg), 0) FROM feed_receipts WHERE lote_id = ? AND origem = 'sobra_final'`, origem.ID).Scan(&sobra).Error; err != nil {
			return err
		}
		if sobra <= 0 {
			return nil
		}
		transferiu = true
		return transferirSobra(tx, &origem, novo, sobra)
	})
	return transferiu, err
}
