package service

import (
	"database/sql"
	"errors"
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Identificacao do lote na integradora (D102): numero do lote, tecnico,
// numero da cama e intervalo (dias de vazio). O intervalo e calculado, nunca
// gravado.

// ErrTecnicoInvalido: tecnico_id nao e de um usuario tecnico.
var ErrTecnicoInvalido = errors.New("tecnico_id nao e de um usuario tecnico")

// CamaPadrao devolve o numero da cama sugerido para um lote novo do galpao:
// a cama do lote anterior + 1. Sem cama anterior informada, conta os lotes
// anteriores do galpao (o primeiro lote usa a cama 1). Limite 99.
func CamaPadrao(tx *gorm.DB, galpaoID, loteID uuid.UUID, alojamento time.Time) (int, error) {
	var cama sql.NullInt64
	err := tx.Raw(`SELECT cama_ciclo FROM lotes WHERE galpao_id = ? AND id <> ? AND data_alojamento <= ?
	               ORDER BY data_alojamento DESC, created_at DESC LIMIT 1`, galpaoID, loteID, alojamento).Row().Scan(&cama)
	switch {
	case errors.Is(err, sql.ErrNoRows):
		return 1, nil
	case err != nil:
		return 0, err
	}
	n := 0
	if cama.Valid {
		n = int(cama.Int64) + 1
	} else {
		var anteriores int
		if err := tx.Raw(`SELECT count(*) FROM lotes WHERE galpao_id = ? AND id <> ? AND data_alojamento <= ?`,
			galpaoID, loteID, alojamento).Row().Scan(&anteriores); err != nil {
			return 0, err
		}
		n = anteriores + 1
	}
	if n > 99 {
		n = 99
	}
	return n, nil
}

// IntervaloDias devolve os dias de vazio entre a saida do lote anterior do
// galpao (data de finalizacao) e o alojamento deste. Nil quando nao ha lote
// anterior finalizado.
func IntervaloDias(db *gorm.DB, galpaoID, loteID uuid.UUID, alojamento time.Time) (*int, error) {
	var dias sql.NullInt64
	err := db.Raw(`SELECT ?::date - max(data_finalizacao) FROM lotes
	               WHERE galpao_id = ? AND id <> ? AND data_finalizacao IS NOT NULL AND data_finalizacao <= ?::date`,
		alojamento, galpaoID, loteID, alojamento).Row().Scan(&dias)
	if err != nil {
		return nil, err
	}
	if !dias.Valid {
		return nil, nil
	}
	d := int(dias.Int64)
	return &d, nil
}

// SQLIntervaloDias e a mesma conta em SQL (alias x = lotes), para o registro
// do lote no sync.
const SQLIntervaloDias = `(SELECT x.data_alojamento - max(p.data_finalizacao) FROM lotes p
    WHERE p.galpao_id = x.galpao_id AND p.id <> x.id AND p.data_finalizacao IS NOT NULL AND p.data_finalizacao <= x.data_alojamento)`

// ValidarTecnico confere que o usuario existe e e tecnico.
func ValidarTecnico(tx *gorm.DB, id *uuid.UUID) error {
	if id == nil || *id == uuid.Nil {
		return nil
	}
	var n int64
	if err := tx.Raw(`SELECT count(*) FROM usuarios WHERE id = ? AND tipo = 'tecnico'`, *id).Row().Scan(&n); err != nil {
		return err
	}
	if n == 0 {
		return ErrTecnicoInvalido
	}
	return nil
}
