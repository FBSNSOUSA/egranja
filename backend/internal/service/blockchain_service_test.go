package service

import (
	"encoding/json"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
)

func TestCalcularHash_Deterministico(t *testing.T) {
	loteID := uuid.MustParse("11111111-1111-1111-1111-111111111111")
	evento := "alojamento"
	dados := json.RawMessage(`{"quantidade":10000}`)
	createdAt := time.Date(2026, 3, 1, 10, 0, 0, 0, time.UTC)

	chain := &model.RastreabilidadeChain{
		LoteID:       loteID,
		Evento:       evento,
		Dados:        dados,
		HashAnterior: nil,
		CreatedAt:    createdAt,
	}

	hash1 := chain.CalculaHash()
	hash2 := chain.CalculaHash()

	assert.Equal(t, hash1, hash2, "O hash deve ser deterministico")
	assert.Len(t, hash1, 64, "SHA-256 deve gerar hash de 64 caracteres hexadecimais")
}

func TestCalcularHash_MudaDadosMudaHash(t *testing.T) {
	loteID := uuid.MustParse("11111111-1111-1111-1111-111111111111")
	createdAt := time.Date(2026, 3, 1, 10, 0, 0, 0, time.UTC)

	chain1 := &model.RastreabilidadeChain{
		LoteID:    loteID,
		Evento:    "alojamento",
		Dados:     json.RawMessage(`{"quantidade":10000}`),
		CreatedAt: createdAt,
	}

	chain2 := &model.RastreabilidadeChain{
		LoteID:    loteID,
		Evento:    "alojamento",
		Dados:     json.RawMessage(`{"quantidade":9999}`),
		CreatedAt: createdAt,
	}

	assert.NotEqual(t, chain1.CalculaHash(), chain2.CalculaHash(),
		"Dados diferentes devem produzir hashes diferentes")
}
