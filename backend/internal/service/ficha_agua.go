package service

import (
	"math"
	"net/http"
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Consumo de agua da ficha do lote (Onda B2, D118): o consumo pode ser
// informado direto em litros ou vir da leitura do hidrometro (m3 acumulado).
// Na leitura, o consumo e a diferenca para a leitura anterior do mesmo lote
// (ordem de lido_em) x 1000; a primeira leitura, e a primeira depois de uma
// troca de hidrometro, nao tem consumo.

// CodeLeituraHidrometro: leitura menor que a anterior (ou maior que a
// seguinte) sem troca de hidrometro.
const CodeLeituraHidrometro = "LEITURA_HIDROMETRO_INVALIDA"

// ConsumoAguaInput e o corpo de POST /lotes/:id/water_consumptions e o
// payload do sync (consumo_agua).
type ConsumoAguaInput struct {
	Data                string     `json:"data" validate:"required"`
	QuantidadeLitros    *float64   `json:"quantidade_litros" validate:"omitempty,gt=0,lte=10000000"`
	LeituraHidrometroM3 *float64   `json:"leitura_hidrometro_m3" validate:"omitempty,gte=0,lte=9999999"`
	LidoEm              *time.Time `json:"lido_em"`
	TrocaHidrometro     bool       `json:"troca_hidrometro"`
}

// ConsumoAguaRow e a linha gravada.
type ConsumoAguaRow struct {
	ID                  uuid.UUID  `json:"id"`
	LoteID              uuid.UUID  `json:"lote_id"`
	Data                time.Time  `json:"data"`
	QuantidadeLitros    *float64   `json:"quantidade_litros"`
	LeituraHidrometroM3 *float64   `json:"leitura_hidrometro_m3,omitempty"`
	LidoEm              *time.Time `json:"lido_em,omitempty"`
	TrocaHidrometro     bool       `json:"troca_hidrometro"`
}

// GravarConsumoAgua grava (ou edita) o consumo e recalcula o consumo derivado
// das leituras do lote. A validacao do lote e da data e feita antes pelo
// chamador (REST: IndicadoresService; sync: ApplyCtx).
func GravarConsumoAgua(tx *gorm.DB, loteID, id uuid.UUID, opID *uuid.UUID, exists bool, in ConsumoAguaInput, data time.Time) (*ConsumoAguaRow, error) {
	row := &ConsumoAguaRow{ID: id, LoteID: loteID, Data: data, TrocaHidrometro: in.TrocaHidrometro}
	if in.LeituraHidrometroM3 == nil {
		if in.QuantidadeLitros == nil {
			return nil, erroDominio(http.StatusUnprocessableEntity, "VALIDATION_ERROR",
				"Informe a quantidade em litros ou a leitura do hidrômetro.",
				map[string]interface{}{"quantidade_litros": "required"})
		}
		q := math.Round(*in.QuantidadeLitros*1000) / 1000
		row.QuantidadeLitros = &q
		row.TrocaHidrometro = false
	} else {
		leitura := math.Round(*in.LeituraHidrometroM3*1000) / 1000
		lido := time.Date(data.Year(), data.Month(), data.Day(), 12, 0, 0, 0, time.UTC)
		if in.LidoEm != nil {
			lido = in.LidoEm.UTC()
		}
		row.LeituraHidrometroM3, row.LidoEm = &leitura, &lido
		if err := validarVizinhasHidrometro(tx, loteID, id, leitura, lido, in.TrocaHidrometro); err != nil {
			return nil, err
		}
	}
	var err error
	if exists {
		err = tx.Exec(`UPDATE water_consumptions SET data = ?, quantidade_litros = ?, leitura_hidrometro_m3 = ?, lido_em = ?,
		               troca_hidrometro = ?, op_id = ? WHERE id = ?`,
			data, row.QuantidadeLitros, row.LeituraHidrometroM3, row.LidoEm, row.TrocaHidrometro, opID, id).Error
	} else {
		err = tx.Exec(`INSERT INTO water_consumptions (id, lote_id, data, quantidade_litros, leitura_hidrometro_m3, lido_em,
		               troca_hidrometro, op_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
			id, loteID, data, row.QuantidadeLitros, row.LeituraHidrometroM3, row.LidoEm, row.TrocaHidrometro, opID).Error
	}
	if err != nil {
		return nil, err
	}
	if err := RecalcularHidrometro(tx, loteID); err != nil {
		return nil, err
	}
	if row.LeituraHidrometroM3 != nil {
		if err := tx.Raw(`SELECT quantidade_litros FROM water_consumptions WHERE id = ?`, id).Row().Scan(&row.QuantidadeLitros); err != nil {
			return nil, err
		}
	}
	return row, nil
}

// validarVizinhasHidrometro: o hidrometro so anda para frente. A leitura nao
// pode ser menor que a anterior nem maior que a seguinte, a nao ser que haja
// troca de hidrometro entre elas.
func validarVizinhasHidrometro(tx *gorm.DB, loteID, id uuid.UUID, leitura float64, lido time.Time, troca bool) error {
	type viz struct {
		Leitura float64
		Troca   bool
	}
	var ant, prox []viz
	base := `SELECT leitura_hidrometro_m3 AS leitura, troca_hidrometro AS troca FROM water_consumptions
	          WHERE lote_id = ? AND id <> ? AND deleted_at IS NULL AND leitura_hidrometro_m3 IS NOT NULL `
	if err := tx.Raw(base+`AND lido_em < ? ORDER BY lido_em DESC LIMIT 1`, loteID, id, lido).Scan(&ant).Error; err != nil {
		return err
	}
	if err := tx.Raw(base+`AND lido_em > ? ORDER BY lido_em LIMIT 1`, loteID, id, lido).Scan(&prox).Error; err != nil {
		return err
	}
	if !troca && len(ant) == 1 && leitura < ant[0].Leitura {
		return erroDominio(http.StatusUnprocessableEntity, CodeLeituraHidrometro,
			"A leitura é menor que a anterior. Confira o número ou marque a troca do hidrômetro.",
			map[string]interface{}{"leitura_anterior_m3": ant[0].Leitura})
	}
	if len(prox) == 1 && !prox[0].Troca && leitura > prox[0].Leitura {
		return erroDominio(http.StatusUnprocessableEntity, CodeLeituraHidrometro,
			"A leitura é maior que a leitura seguinte já registrada.",
			map[string]interface{}{"leitura_seguinte_m3": prox[0].Leitura})
	}
	return nil
}

// ConsumoDerivado e a regra pura do consumo de uma leitura (D118), em litros.
// Sem leitura anterior, ou com troca de hidrometro, nao ha consumo (nil).
func ConsumoDerivado(anterior *float64, leitura float64, troca bool) *float64 {
	if anterior == nil || troca || leitura < *anterior {
		return nil
	}
	l := math.Round((leitura-*anterior)*1000*1000) / 1000
	return &l
}

// RecalcularHidrometro refaz o consumo derivado de todas as leituras do lote,
// em ordem de lido_em. So atualiza as linhas que mudaram (o pull leva a
// mudanca aos outros aparelhos).
func RecalcularHidrometro(tx *gorm.DB, loteID uuid.UUID) error {
	var linhas []struct {
		ID         uuid.UUID
		Leitura    float64
		Troca      bool
		Quantidade *float64
	}
	if err := tx.Raw(`SELECT id, leitura_hidrometro_m3 AS leitura, troca_hidrometro AS troca, quantidade_litros AS quantidade
	                    FROM water_consumptions WHERE lote_id = ? AND deleted_at IS NULL AND leitura_hidrometro_m3 IS NOT NULL
	                   ORDER BY lido_em, created_at, id`, loteID).Scan(&linhas).Error; err != nil {
		return err
	}
	var anterior *float64
	for i := range linhas {
		l := linhas[i]
		q := ConsumoDerivado(anterior, l.Leitura, l.Troca)
		igual := (q == nil && l.Quantidade == nil) || (q != nil && l.Quantidade != nil && math.Abs(*q-*l.Quantidade) < 0.0005)
		if !igual {
			if err := tx.Exec(`UPDATE water_consumptions SET quantidade_litros = ? WHERE id = ?`, q, l.ID).Error; err != nil {
				return err
			}
		}
		v := l.Leitura
		anterior = &v
	}
	return nil
}
