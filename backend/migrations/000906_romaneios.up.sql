-- ============================================================================
-- eGranja - 000906: romaneio de apanha e entrega (I2)
-- ============================================================================
-- Pesos em gramas inteiras. Os totais dos romaneios alimentam o fechamento do
-- lote (D22: aves e peso entregues).
CREATE TABLE romaneios (
    id               UUID PRIMARY KEY,
    lote_id          UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    data             DATE NOT NULL,
    veiculo          VARCHAR(40),
    aves_carregadas  INTEGER NOT NULL CHECK (aves_carregadas > 0),
    peso_bruto_g     BIGINT CHECK (peso_bruto_g > 0),
    peso_liquido_g   BIGINT NOT NULL CHECK (peso_liquido_g > 0),
    mortas_chegada   INTEGER NOT NULL DEFAULT 0 CHECK (mortas_chegada >= 0),
    condenadas       INTEGER NOT NULL DEFAULT 0 CHECK (condenadas >= 0),
    observacoes      TEXT,
    midia_id         UUID REFERENCES midias(id) ON DELETE SET NULL,
    responsavel_id   UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at       TIMESTAMPTZ,
    op_id            UUID UNIQUE,
    CONSTRAINT ck_romaneio_perdas CHECK (mortas_chegada + condenadas <= aves_carregadas),
    CONSTRAINT ck_romaneio_pesos CHECK (peso_bruto_g IS NULL OR peso_bruto_g >= peso_liquido_g)
);
CREATE INDEX idx_romaneios_lote ON romaneios (lote_id, data DESC);
CREATE INDEX idx_romaneios_sync ON romaneios (updated_at, id);
CREATE TRIGGER tr_romaneios_sync_touch BEFORE INSERT OR UPDATE ON romaneios
    FOR EACH ROW EXECUTE FUNCTION sync_touch();
