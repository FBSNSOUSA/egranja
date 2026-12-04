-- ============================================================================
-- eGranja - 000900: papel operador (L3) + cloro e higienizacao da caixa (L5)
-- ============================================================================
-- P3-D. Limiares padrao marcados como A VALIDAR PELO VETERINARIO: o app nao
-- faz diagnostico, apenas compara com a faixa configurada na granja.

ALTER TABLE granja_colaboradores DROP CONSTRAINT IF EXISTS granja_colaboradores_permissao_check;
ALTER TABLE granja_colaboradores ADD CONSTRAINT granja_colaboradores_permissao_check
    CHECK (permissao IN ('editor', 'visualizador', 'operador'));

-- Faixa-alvo de cloro e intervalo de limpeza, configuraveis por granja.
ALTER TABLE granjas
    ADD COLUMN cloro_min_ppm numeric(5,2) NOT NULL DEFAULT 1.00 CHECK (cloro_min_ppm >= 0),
    ADD COLUMN cloro_max_ppm numeric(5,2) NOT NULL DEFAULT 3.00 CHECK (cloro_max_ppm > 0),
    ADD COLUMN higienizacao_intervalo_dias integer NOT NULL DEFAULT 90 CHECK (higienizacao_intervalo_dias BETWEEN 7 AND 365),
    ADD CONSTRAINT ck_granjas_cloro_faixa CHECK (cloro_max_ppm > cloro_min_ppm);

CREATE TABLE medicoes_cloro (
    id             UUID PRIMARY KEY,
    galpao_id      UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    ponto          VARCHAR(20) NOT NULL CHECK (ponto IN ('caixa', 'ponta_linha')),
    ppm            NUMERIC(5,2) NOT NULL CHECK (ppm >= 0 AND ppm <= 20),
    medido_em      TIMESTAMPTZ NOT NULL,
    origem         VARCHAR(10) NOT NULL DEFAULT 'manual' CHECK (origem IN ('manual', 'iot')),
    responsavel_id UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    observacao     TEXT,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at     TIMESTAMPTZ,
    op_id          UUID UNIQUE
);
CREATE INDEX idx_medicoes_cloro_galpao ON medicoes_cloro (galpao_id, medido_em DESC);
CREATE INDEX idx_medicoes_cloro_sync ON medicoes_cloro (updated_at, id);
CREATE TRIGGER tr_medicoes_cloro_sync_touch BEFORE INSERT OR UPDATE ON medicoes_cloro
    FOR EACH ROW EXECUTE FUNCTION sync_touch();

CREATE TABLE higienizacoes_caixa (
    id               UUID PRIMARY KEY,
    galpao_id        UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    data             DATE NOT NULL,
    produto          VARCHAR(120) NOT NULL,
    responsavel_id   UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    midia_id         UUID REFERENCES midias(id) ON DELETE SET NULL,
    proxima_prevista DATE,
    observacao       TEXT,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at       TIMESTAMPTZ,
    op_id            UUID UNIQUE
);
CREATE INDEX idx_higienizacoes_galpao ON higienizacoes_caixa (galpao_id, data DESC);
CREATE INDEX idx_higienizacoes_sync ON higienizacoes_caixa (updated_at, id);
CREATE TRIGGER tr_higienizacoes_caixa_sync_touch BEFORE INSERT OR UPDATE ON higienizacoes_caixa
    FOR EACH ROW EXECUTE FUNCTION sync_touch();
