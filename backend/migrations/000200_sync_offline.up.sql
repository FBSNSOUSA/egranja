-- ============================================================================
-- eGranja - 000200: sync offline-first (P2-B; D30, D31; DB-010, ARQ-001)
-- ============================================================================
-- Colunas de sync nas tabelas sincronizaveis:
--   id          UUID gerado no cliente (a PK ja e UUID; o /sync/push aceita o
--               id do aparelho como definitivo, sem remapeamento - SYNC-007)
--   op_id       ultima operacao de sync que gravou a linha (UNIQUE; NULL
--               quando a linha veio da API REST)
--   updated_at  relogio do SERVIDOR, gravado por trigger em todo INSERT e
--               UPDATE com clock_timestamp(); o cliente nunca o define
--   deleted_at  tombstone: exclusao logica que o pull propaga aos aparelhos
-- Tabelas de controle:
--   sync_ops        uma linha por op_id aplicado (idempotencia do reenvio)
--   sync_conflicts  log das edicoes concorrentes resolvidas por LWW (D31)
-- ============================================================================

-- Relogio do servidor para o cursor do pull. clock_timestamp() (e nao now())
-- para que duas operacoes da mesma transacao tenham instantes distintos.
CREATE OR REPLACE FUNCTION sync_touch()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = clock_timestamp();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- registros_ambientais nao tinha updated_at (DB-010).
ALTER TABLE registros_ambientais
    ADD COLUMN updated_at TIMESTAMPTZ NOT NULL DEFAULT now();

-- Colunas, indice do pull e trigger em cada tabela sincronizavel.
DO $$
DECLARE
    t TEXT;
BEGIN
    FOREACH t IN ARRAY ARRAY[
        'granjas', 'galpaos', 'lotes', 'pesagens', 'mortalidades',
        'feed_receipts', 'feed_consumptions', 'water_consumptions',
        'registros_ambientais', 'checklists'
    ] LOOP
        EXECUTE format('ALTER TABLE %I ADD COLUMN op_id UUID', t);
        EXECUTE format('ALTER TABLE %I ADD CONSTRAINT %I UNIQUE (op_id)', t, 'uq_' || t || '_op_id');
        EXECUTE format('ALTER TABLE %I ADD COLUMN deleted_at TIMESTAMPTZ', t);
        EXECUTE format('CREATE INDEX %I ON %I (updated_at, id)', 'idx_' || t || '_sync', t);
        EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', 'tr_' || t || '_updated_at', t);
        EXECUTE format(
            'CREATE TRIGGER %I BEFORE INSERT OR UPDATE ON %I FOR EACH ROW EXECUTE FUNCTION sync_touch()',
            'tr_' || t || '_sync_touch', t);
    END LOOP;
END $$;

-- ----------------------------------------------------------------------------
-- Operacoes aplicadas (idempotencia: o mesmo op_id nunca e aplicado duas vezes)
-- ----------------------------------------------------------------------------
CREATE TABLE sync_ops (
    op_id             UUID PRIMARY KEY,
    usuario_id        UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    device_id         UUID,
    entity            VARCHAR(50) NOT NULL,
    entity_id         UUID NOT NULL,
    action            VARCHAR(10) NOT NULL CHECK (action IN ('upsert', 'delete')),
    conflict          BOOLEAN NOT NULL DEFAULT false,
    received_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_sync_ops_usuario ON sync_ops (usuario_id, received_at DESC);
CREATE INDEX idx_sync_ops_entity ON sync_ops (entity, entity_id);

-- ----------------------------------------------------------------------------
-- Conflitos resolvidos por "ultimo a escrever vence" (relogio do servidor)
-- ----------------------------------------------------------------------------
CREATE TABLE sync_conflicts (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    op_id          UUID NOT NULL,
    usuario_id     UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    device_id      UUID,
    entity         VARCHAR(50) NOT NULL,
    entity_id      UUID NOT NULL,
    base_version   TIMESTAMPTZ,
    server_version TIMESTAMPTZ NOT NULL,
    resolution     VARCHAR(30) NOT NULL
        CHECK (resolution IN ('lww', 'merge_mesmo_dia', 'tombstone')),
    overwritten    JSONB NOT NULL,
    incoming       JSONB,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_sync_conflicts_entity ON sync_conflicts (entity, entity_id, created_at DESC);
