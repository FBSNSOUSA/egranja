package dto

import (
	"encoding/json"
	"time"

	"github.com/google/uuid"
)

// Trilha de auditoria do lote (D17). O nome "blockchain" foi aposentado: a
// cadeia de hashes garante integridade interna, nao ancoragem externa.

// TrilhaItemResponse e um elo da trilha.
type TrilhaItemResponse struct {
	ID           uuid.UUID       `json:"id"`
	Seq          int64           `json:"seq"`
	Evento       string          `json:"evento"`
	Dados        json.RawMessage `json:"dados"`
	HashAtual    string          `json:"hash_atual"`
	HashAnterior *string         `json:"hash_anterior,omitempty"`
	CreatedAt    time.Time       `json:"created_at"`
}

// TrilhaCadeiaResponse e a trilha completa, com o resultado da verificacao
// real (SHA-256 recalculado).
type TrilhaCadeiaResponse struct {
	LoteID    uuid.UUID            `json:"lote_id"`
	Integra   bool                 `json:"integra"`
	TotalElos int                  `json:"total_elos"`
	Cadeia    []TrilhaItemResponse `json:"cadeia"`
}

// TrilhaProblema e uma falha de integridade encontrada.
type TrilhaProblema struct {
	Seq      int64  `json:"seq"`
	Evento   string `json:"evento"`
	Codigo   string `json:"codigo"`
	Mensagem string `json:"mensagem"`
}

// TrilhaVerificacaoResponse e o resultado da verificacao.
type TrilhaVerificacaoResponse struct {
	LoteID       uuid.UUID        `json:"lote_id"`
	Integra      bool             `json:"integra"`
	TotalElos    int              `json:"total_elos"`
	HashFinal    string           `json:"hash_final,omitempty"`
	VerificadoEm time.Time        `json:"verificado_em"`
	Problemas    []TrilhaProblema `json:"problemas"`
}

// TrilhaCertificadoResponse e o certificado da trilha. Diz o que garante e o
// que nao garante.
type TrilhaCertificadoResponse struct {
	LoteID         uuid.UUID        `json:"lote_id"`
	Tipo           string           `json:"tipo"`
	Integra        bool             `json:"integra"`
	VerificadoEm   time.Time        `json:"verificado_em"`
	TotalEventos   int              `json:"total_eventos"`
	PrimeiroEvento time.Time        `json:"primeiro_evento"`
	UltimoEvento   time.Time        `json:"ultimo_evento"`
	HashRaiz       string           `json:"hash_raiz"`
	HashFinal      string           `json:"hash_final"`
	QRCodeData     string           `json:"qr_code_data"`
	Resumo         map[string]int   `json:"resumo"` // contagem por tipo de evento
	AncoraExterna  bool             `json:"ancora_externa"`
	Garantias      []string         `json:"garantias"`
	Limitacoes     []string         `json:"limitacoes"`
	Problemas      []TrilhaProblema `json:"problemas"`
}
