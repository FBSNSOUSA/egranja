-- ============================================================================
-- eGranja - 000901: pragas e roedores (L4)
-- ============================================================================
-- Periodicidade padrao (7 dias): A VALIDAR PELO VETERINARIO.
CREATE TABLE pontos_controle_pragas (
    id                 UUID PRIMARY KEY,
    galpao_id          UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    tipo               VARCHAR(12) NOT NULL CHECK (tipo IN ('isca', 'armadilha')),
    codigo             VARCHAR(30) NOT NULL,
    posicao            VARCHAR(120),
    periodicidade_dias INTEGER NOT NULL DEFAULT 7 CHECK (periodicidade_dias BETWEEN 1 AND 90),
    ativo              BOOLEAN NOT NULL DEFAULT TRUE,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at         TIMESTAMPTZ,
    op_id              UUID UNIQUE
);
CREATE UNIQUE INDEX uq_pragas_ponto_codigo ON pontos_controle_pragas (galpao_id, codigo) WHERE deleted_at IS NULL;
CREATE INDEX idx_pragas_pontos_sync ON pontos_controle_pragas (updated_at, id);
CREATE TRIGGER tr_pontos_pragas_sync_touch BEFORE INSERT OR UPDATE ON pontos_controle_pragas
    FOR EACH ROW EXECUTE FUNCTION sync_touch();

CREATE TABLE inspecoes_pragas (
    id             UUID PRIMARY KEY,
    ponto_id       UUID NOT NULL REFERENCES pontos_controle_pragas(id) ON DELETE CASCADE,
    galpao_id      UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    data           DATE NOT NULL,
    atividade      BOOLEAN NOT NULL,
    isca_trocada   BOOLEAN NOT NULL DEFAULT FALSE,
    midia_id       UUID REFERENCES midias(id) ON DELETE SET NULL,
    responsavel_id UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    observacao     TEXT,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at     TIMESTAMPTZ,
    op_id          UUID UNIQUE
);
CREATE INDEX idx_inspecoes_pragas_ponto ON inspecoes_pragas (ponto_id, data DESC);
CREATE INDEX idx_inspecoes_pragas_sync ON inspecoes_pragas (updated_at, id);
CREATE TRIGGER tr_inspecoes_pragas_sync_touch BEFORE INSERT OR UPDATE ON inspecoes_pragas
    FOR EACH ROW EXECUTE FUNCTION sync_touch();
