package model

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// HashVersao identifica o formato do payload que entra no SHA-256.
const HashVersao = "v1"

// RastreabilidadeChain e um elo da trilha de auditoria do lote (D17).
//
// A trilha encadeia o SHA-256 de cada evento ao do anterior. Ela garante a
// integridade interna (alteracao, remocao ou reordenacao de elos sao
// detectadas), mas nao e ancorada fora do banco: quem controla o banco por
// completo pode reescrever a cadeia inteira.
type RastreabilidadeChain struct {
	ID     uuid.UUID `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	LoteID uuid.UUID `gorm:"type:uuid;not null;uniqueIndex:uq_chain_lote_seq" json:"lote_id"`
	// Seq e a posicao do elo na trilha do lote (1, 2, 3...).
	Seq    int64  `gorm:"not null;uniqueIndex:uq_chain_lote_seq" json:"seq"`
	Evento string `gorm:"type:varchar(50);not null" json:"evento"`
	// Dados e a copia jsonb, usada para consulta. O hash usa DadosCanonicos.
	Dados json.RawMessage `gorm:"type:jsonb;not null" json:"dados"`
	// DadosCanonicos sao os bytes exatos do payload (chaves ordenadas), em text.
	DadosCanonicos string    `gorm:"type:text;not null" json:"-"`
	HashAtual      string    `gorm:"type:varchar(64);not null;column:hash_atual" json:"hash_atual"`
	HashAnterior   *string   `gorm:"type:varchar(64);column:hash_anterior" json:"hash_anterior,omitempty"`
	CreatedAt      time.Time `gorm:"not null;default:now()" json:"created_at"`

	Lote Lote `gorm:"foreignKey:LoteID" json:"-"`
}

func (RastreabilidadeChain) TableName() string {
	return "rastreabilidade_chain"
}

func (r *RastreabilidadeChain) BeforeCreate(tx *gorm.DB) error {
	if r.ID == uuid.Nil {
		r.ID = uuid.New()
	}
	return nil
}

// CalculaHash e o unico lugar que calcula o hash de um elo (GO-006). Usa os
// bytes canonicos guardados em text e o horario truncado em microssegundos, a
// precisao da coluna timestamptz, para que o recalculo na verificacao bata.
// O payload e um array JSON, sem ambiguidade de delimitador.
func (r *RastreabilidadeChain) CalculaHash() string {
	anterior := ""
	if r.HashAnterior != nil {
		anterior = *r.HashAnterior
	}
	payload, _ := json.Marshal([]interface{}{
		HashVersao,
		r.LoteID.String(),
		r.Seq,
		r.Evento,
		r.DadosCanonicos,
		anterior,
		r.CreatedAt.UTC().Truncate(time.Microsecond).Format("2006-01-02T15:04:05.000000Z"),
	})
	sum := sha256.Sum256(payload)
	return hex.EncodeToString(sum[:])
}
