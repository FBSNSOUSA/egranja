-- ============================================================================
-- eGranja - 000907: ciclo do galpao e vazio sanitario (I1)
-- ============================================================================
-- Estados (calculados): alojado -> saida -> limpeza -> desinfeccao/vazio -> pronto.
-- Os dias minimos do vazio sao A VALIDAR PELO VETERINARIO e configuraveis por granja.

ALTER TABLE granjas
    ADD COLUMN vazio_sanitario_dias integer NOT NULL DEFAULT 14 CHECK (vazio_sanitario_dias BETWEEN 0 AND 60);

CREATE TABLE galpao_ciclo_etapas (
    id             UUID PRIMARY KEY,
    galpao_id      UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    -- lote que saiu do galpao (a etapa pertence ao vazio depois dele)
    lote_id        UUID REFERENCES lotes(id) ON DELETE SET NULL,
    etapa          VARCHAR(20) NOT NULL CHECK (etapa IN ('limpeza', 'desinfeccao', 'override_vazio')),
    data           DATE NOT NULL,
    produto        VARCHAR(120),
    observacao     TEXT,
    responsavel_id UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at     TIMESTAMPTZ
);
CREATE INDEX idx_galpao_ciclo_galpao ON galpao_ciclo_etapas (galpao_id, data DESC);
