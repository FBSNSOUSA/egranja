package server

import (
	"time"

	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Regressao (achado no E2E do P4): o app envia o tipo de racao pelo NOME
// (tipo_racao_nome) e o servidor respondia INTERNAL_ERROR ao buscar o id, porque
// o Scan do GORM nao le uuid.UUID. O recebimento nunca chegava ao servidor.
func TestSyncRecebimentoRacaoPorNomeDoTipo(t *testing.T) {
	e := newEnv(t)
	dev := uuid.New()
	lote := e.seed.LoteAtivoA
	dia := time.Now().Format("2006-01-02")

	id := uuid.New()
	r := e.push(atorA, dev, op("recebimento_racao", "upsert", id, map[string]interface{}{
		"lote_id": lote.String(), "data_recebimento": dia, "quantidade_kg": 12000,
		"tipo_racao_nome": "inicial", "fornecedor": "Cooperativa E2E", "movimento": "recebimento_fabrica"}))[0]
	require.Equal(t, "applied", r.Status, r.Error)
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM feed_receipts fr JOIN tipos_racao t ON t.id = fr.tipo_racao_id
		WHERE fr.id = ? AND lower(t.nome) = 'inicial' AND fr.fornecedor = 'Cooperativa E2E'`, id))

	// nome que nao existe continua sendo rejeitado como erro de validacao
	ruim := e.push(atorA, dev, op("recebimento_racao", "upsert", uuid.New(), map[string]interface{}{
		"lote_id": lote.String(), "data_recebimento": dia, "quantidade_kg": 100,
		"tipo_racao_nome": "racao que nao existe", "movimento": "recebimento_fabrica"}))[0]
	require.Equal(t, "rejected", ruim.Status)
	assert.Equal(t, "VALIDATION_ERROR", ruim.Error.Code)
}
