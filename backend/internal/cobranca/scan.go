package cobranca

import (
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// ScanIDs le uma coluna de UUIDs de uma consulta Raw. O gorm trata
// uuid.UUID ([16]byte) como array em Scan e tenta preencher byte a byte,
// entao a leitura e feita pelo database/sql.
func ScanIDs(q *gorm.DB) ([]uuid.UUID, error) {
	rows, err := q.Rows()
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		out = append(out, id)
	}
	return out, rows.Err()
}
