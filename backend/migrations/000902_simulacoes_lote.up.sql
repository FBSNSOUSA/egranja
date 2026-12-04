-- ============================================================================
-- eGranja - 000902: cenarios salvos do simulador de resultado do lote (L2)
-- ============================================================================
CREATE TABLE simulacoes_lote (
    id         UUID PRIMARY KEY,
    lote_id    UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    nome       VARCHAR(80) NOT NULL,
    premissas  JSONB NOT NULL,
    resultado  JSONB NOT NULL,
    criado_por UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_simulacoes_lote ON simulacoes_lote (lote_id, created_at DESC);
