package repository

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// SyncRepository guarda o SQL do sync offline (P2-B, D30/D31): log de
// operacoes aplicadas (idempotencia por op_id), log de conflitos, leitura
// das linhas sincronizaveis e o pull por delta no relogio do servidor.
type SyncRepository struct {
	db *gorm.DB
}

// NewSyncRepository cria o repositorio.
func NewSyncRepository(db *gorm.DB) *SyncRepository {
	return &SyncRepository{db: db}
}

// DB devolve a conexao (o service abre as transacoes por operacao).
func (r *SyncRepository) DB() *gorm.DB { return r.db }

// SyncTable descreve uma tabela sincronizavel para o SQL generico.
// Os fragmentos usam o alias "x" para a tabela.
type SyncTable struct {
	Entity       string // nome da entidade no protocolo
	Table        string // tabela no banco
	ParentColumn string // coluna com o id do pai (ou "id" para a raiz)
	RecordSQL    string // expressao JSONB do registro (ex.: to_jsonb(x))
	ScopeSQL     string // "FROM ... WHERE ..." restrito as granjas de vis(id)
}

// visibleGranjasSQL e o escopo de leitura do usuario @u, com a mesma regra
// de internal/authz (dono, colaborador ativo ou tecnico ativo vinculado ao
// dono). Mantenha as duas em sincronia; o teste BOLA do pull cobre a regra.
const visibleGranjasSQL = `
SELECT g.id FROM granjas g WHERE g.usuario_id = @u
UNION
SELECT gc.granja_id FROM granja_colaboradores gc
  JOIN usuarios cu ON cu.id = gc.usuario_id AND cu.ativo
 WHERE gc.usuario_id = @u
UNION
SELECT g.id FROM granjas g
  JOIN tecnico_produtores tp ON tp.produtor_id = g.usuario_id
  JOIN usuarios t ON t.id = tp.tecnico_id AND t.ativo AND t.tipo = 'tecnico'
 WHERE tp.tecnico_id = @u`

// InsertOp registra o op_id. Devolve false quando o op_id ja existia
// (reenvio: a operacao nao deve ser aplicada de novo).
func (r *SyncRepository) InsertOp(tx *gorm.DB, opID, userID uuid.UUID, deviceID *uuid.UUID, entity string, entityID uuid.UUID, action string) (bool, error) {
	res := tx.Exec(`INSERT INTO sync_ops (op_id, usuario_id, device_id, entity, entity_id, action)
	                VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT (op_id) DO NOTHING`,
		opID, userID, deviceID, entity, entityID, action)
	if res.Error != nil {
		return false, res.Error
	}
	return res.RowsAffected == 1, nil
}

// FinishOp grava o resultado final da operacao.
func (r *SyncRepository) FinishOp(tx *gorm.DB, opID, entityID uuid.UUID, conflict bool) error {
	return tx.Exec(`UPDATE sync_ops SET entity_id = ?, conflict = ? WHERE op_id = ?`,
		entityID, conflict, opID).Error
}

// SyncOpRow e uma operacao ja aplicada.
type SyncOpRow struct {
	OpID      uuid.UUID
	UsuarioID uuid.UUID
	Entity    string
	EntityID  uuid.UUID
	Action    string
	Conflict  bool
}

// GetOp busca uma operacao aplicada pelo op_id.
func (r *SyncRepository) GetOp(ctx context.Context, opID uuid.UUID) (*SyncOpRow, error) {
	var row SyncOpRow
	res := r.db.WithContext(ctx).Raw(`SELECT op_id, usuario_id, entity, entity_id, action, conflict
	                                    FROM sync_ops WHERE op_id = ?`, opID).Scan(&row)
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 {
		return nil, gorm.ErrRecordNotFound
	}
	return &row, nil
}

// SyncRowState e o estado de uma linha sincronizavel.
type SyncRowState struct {
	Found     bool
	ParentID  uuid.UUID
	UpdatedAt time.Time
	DeletedAt *time.Time
}

// RowState le pai, versao e tombstone da linha. Com forUpdate, trava a linha
// ate o fim da transacao (edicoes concorrentes do mesmo registro serializam).
func (r *SyncRepository) RowState(tx *gorm.DB, t SyncTable, id uuid.UUID, forUpdate bool) (SyncRowState, error) {
	q := fmt.Sprintf(`SELECT %s AS parent_id, updated_at, deleted_at FROM %s WHERE id = ?`, t.ParentColumn, t.Table)
	if forUpdate {
		q += " FOR UPDATE"
	}
	var row struct {
		ParentID  uuid.UUID
		UpdatedAt time.Time
		DeletedAt *time.Time
	}
	res := tx.Raw(q, id).Scan(&row)
	if res.Error != nil {
		return SyncRowState{}, res.Error
	}
	if res.RowsAffected == 0 {
		return SyncRowState{}, nil
	}
	return SyncRowState{Found: true, ParentID: row.ParentID, UpdatedAt: row.UpdatedAt, DeletedAt: row.DeletedAt}, nil
}

// Record devolve o registro no formato do protocolo (o mesmo do pull).
func (r *SyncRepository) Record(tx *gorm.DB, t SyncTable, id uuid.UUID) (json.RawMessage, error) {
	var raw []byte
	err := tx.Raw(fmt.Sprintf(`SELECT %s FROM %s x WHERE x.id = ?`, t.RecordSQL, t.Table), id).Row().Scan(&raw)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, gorm.ErrRecordNotFound
	}
	if err != nil {
		return nil, err
	}
	return json.RawMessage(raw), nil
}

// SoftDelete grava o tombstone.
func (r *SyncRepository) SoftDelete(tx *gorm.DB, t SyncTable, id, opID uuid.UUID) error {
	return tx.Exec(fmt.Sprintf(`UPDATE %s SET deleted_at = clock_timestamp(), op_id = ? WHERE id = ?`, t.Table), opID, id).Error
}

// SyncConflict e uma linha do log de conflitos.
type SyncConflict struct {
	OpID          uuid.UUID
	UsuarioID     uuid.UUID
	DeviceID      *uuid.UUID
	Entity        string
	EntityID      uuid.UUID
	BaseVersion   *time.Time
	ServerVersion time.Time
	Resolution    string
	Overwritten   json.RawMessage
	Incoming      json.RawMessage
}

// InsertConflict grava o log do conflito resolvido (D31).
func (r *SyncRepository) InsertConflict(tx *gorm.DB, c SyncConflict) error {
	var incoming interface{}
	if len(c.Incoming) > 0 {
		incoming = string(c.Incoming)
	}
	return tx.Exec(`INSERT INTO sync_conflicts
	   (op_id, usuario_id, device_id, entity, entity_id, base_version, server_version, resolution, overwritten, incoming)
	   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?::jsonb, ?::jsonb)`,
		c.OpID, c.UsuarioID, c.DeviceID, c.Entity, c.EntityID, c.BaseVersion, c.ServerVersion,
		c.Resolution, string(c.Overwritten), incoming).Error
}

// PullCursor e a posicao (relogio do servidor, entidade, id) da ultima
// mudanca entregue. A ordem total (updated_at, entity, id) permite paginar.
type PullCursor struct {
	UpdatedAt time.Time
	Entity    string
	ID        uuid.UUID
}

// PullRow e uma mudanca do pull.
type PullRow struct {
	Entity    string
	ID        uuid.UUID
	UpdatedAt time.Time
	Deleted   bool
	Record    json.RawMessage
}

// Pull devolve ate limit mudancas posteriores ao cursor (nil = carga
// completa, sem tombstones) visiveis ao usuario. Linhas mais novas que
// settle ficam para o proximo pull: uma transacao que ainda nao confirmou
// pode ter updated_at menor que uma ja confirmada, e o cursor nao pode
// passar por cima dela.
func (r *SyncRepository) Pull(ctx context.Context, userID uuid.UUID, tables []SyncTable, cursor *PullCursor, limit int, settle time.Duration) ([]PullRow, error) {
	parts := make([]string, 0, len(tables))
	for _, t := range tables {
		parts = append(parts, fmt.Sprintf(
			`SELECT %s::text AS entity, x.id, x.updated_at, (x.deleted_at IS NOT NULL) AS deleted,
			        CASE WHEN x.deleted_at IS NULL THEN %s END AS record %s`,
			quoteLiteral(t.Entity), t.RecordSQL, t.ScopeSQL))
	}
	full := cursor == nil
	c := PullCursor{UpdatedAt: time.Unix(0, 0).UTC()}
	if cursor != nil {
		c = *cursor
	}
	q := `WITH vis AS (` + visibleGranjasSQL + `)
SELECT entity, id, updated_at, deleted, record FROM (
` + strings.Join(parts, "\nUNION ALL\n") + `
) s
WHERE s.updated_at < now() - (CAST(@settle AS float8) * interval '1 millisecond')
  AND (CAST(@full AS bool) OR (s.updated_at, s.entity, s.id) > (CAST(@ts AS timestamptz), CAST(@ent AS text), CAST(@cid AS uuid)))
  AND NOT (CAST(@full AS bool) AND s.deleted)
ORDER BY s.updated_at, s.entity, s.id
LIMIT @lim`
	rows, err := r.db.WithContext(ctx).Raw(q,
		sql.Named("u", userID),
		sql.Named("settle", float64(settle.Milliseconds())),
		sql.Named("full", full),
		sql.Named("ts", c.UpdatedAt),
		sql.Named("ent", c.Entity),
		sql.Named("cid", c.ID),
		sql.Named("lim", limit),
	).Rows()
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]PullRow, 0, limit)
	for rows.Next() {
		var pr PullRow
		var rec []byte
		if err := rows.Scan(&pr.Entity, &pr.ID, &pr.UpdatedAt, &pr.Deleted, &rec); err != nil {
			return nil, err
		}
		if rec != nil {
			pr.Record = json.RawMessage(rec)
		}
		out = append(out, pr)
	}
	return out, rows.Err()
}

// VisibleGranjas lista as granjas que o usuario le (o app apaga do aparelho
// os dados de granjas que sairam desta lista).
func (r *SyncRepository) VisibleGranjas(ctx context.Context, userID uuid.UUID) ([]uuid.UUID, error) {
	var ids []uuid.UUID
	err := r.db.WithContext(ctx).Raw(`SELECT id FROM (`+visibleGranjasSQL+`) v ORDER BY id`, sql.Named("u", userID)).Scan(&ids).Error
	return ids, err
}

// ServerNow devolve o relogio do banco (a mesma fonte de updated_at).
func (r *SyncRepository) ServerNow(ctx context.Context) (time.Time, error) {
	var t time.Time
	err := r.db.WithContext(ctx).Raw(`SELECT clock_timestamp()`).Row().Scan(&t)
	return t, err
}

func quoteLiteral(s string) string {
	return "'" + strings.ReplaceAll(s, "'", "''") + "'"
}
