-- P2-D: Registro de Provedores de IA (D40, ADR-011, INT-019, INT-020, INT-003/004)

CREATE TABLE ai_providers (
    id                     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    nome                   VARCHAR(100) NOT NULL,
    tipo_adaptador         VARCHAR(30)  NOT NULL
        CHECK (tipo_adaptador IN ('openai_compat', 'anthropic', 'gemini', 'mock')),
    base_url               TEXT,
    modelo                 VARCHAR(120) NOT NULL,
    capacidades            JSONB NOT NULL DEFAULT '[]',
    api_key_ciphertext     BYTEA,
    api_key_last4          VARCHAR(4),
    key_version            SMALLINT NOT NULL DEFAULT 1,
    opcoes                 JSONB NOT NULL DEFAULT '{}',
    timeout_ms             INTEGER NOT NULL DEFAULT 20000 CHECK (timeout_ms BETWEEN 1000 AND 120000),
    max_tokens             INTEGER NOT NULL DEFAULT 1024 CHECK (max_tokens BETWEEN 1 AND 128000),
    preco_entrada_por_mtok NUMERIC(12,6) CHECK (preco_entrada_por_mtok >= 0),
    preco_saida_por_mtok   NUMERIC(12,6) CHECK (preco_saida_por_mtok >= 0),
    moeda                  VARCHAR(3) NOT NULL DEFAULT 'USD',
    limite_custo_mensal    NUMERIC(12,2) CHECK (limite_custo_mensal >= 0),
    externo                BOOLEAN NOT NULL DEFAULT true,
    ativo                  BOOLEAN NOT NULL DEFAULT true,
    criado_por             UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    atualizado_por         UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at             TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at             TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at             TIMESTAMPTZ
);
CREATE UNIQUE INDEX uq_ai_providers_nome ON ai_providers (lower(nome)) WHERE deleted_at IS NULL;
CREATE TRIGGER tr_ai_providers_updated_at BEFORE UPDATE ON ai_providers
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- Ordem por capacidade e escopo (global; granja; cliente = futura Integradora).
CREATE TABLE ai_provider_ordem (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    escopo_tipo VARCHAR(20) NOT NULL CHECK (escopo_tipo IN ('global', 'granja', 'cliente')),
    escopo_id   UUID,
    capacidade  VARCHAR(20) NOT NULL CHECK (capacidade IN ('text', 'vision', 'audio', 'embeddings')),
    provider_id UUID NOT NULL REFERENCES ai_providers(id) ON DELETE CASCADE,
    posicao     SMALLINT NOT NULL CHECK (posicao >= 1),
    CHECK ((escopo_tipo = 'global') = (escopo_id IS NULL))
);
CREATE UNIQUE INDEX ux_ai_ordem_pos ON ai_provider_ordem
    (escopo_tipo, COALESCE(escopo_id, '00000000-0000-0000-0000-000000000000'), capacidade, posicao);
CREATE UNIQUE INDEX ux_ai_ordem_prov ON ai_provider_ordem
    (escopo_tipo, COALESCE(escopo_id, '00000000-0000-0000-0000-000000000000'), capacidade, provider_id);

-- Log de chamadas: sem texto de prompt nem de resposta (LGPD). Retencao
-- sugerida de 13 meses (expurgo pelo job de retencao do P2-E).
CREATE TABLE ai_call_log (
    id             BIGSERIAL PRIMARY KEY,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    provider_id    UUID REFERENCES ai_providers(id) ON DELETE SET NULL,
    provider_nome  VARCHAR(100) NOT NULL,
    modelo         VARCHAR(120) NOT NULL,
    capacidade     VARCHAR(20) NOT NULL,
    finalidade     VARCHAR(40) NOT NULL,
    prompt_nome    VARCHAR(80),
    prompt_versao  INTEGER,
    usuario_id     UUID,
    lote_id        UUID,
    granja_id      UUID,
    tentativa      SMALLINT NOT NULL,
    fallback       BOOLEAN NOT NULL,
    sucesso        BOOLEAN NOT NULL,
    erro_tipo      VARCHAR(30),
    latencia_ms    INTEGER NOT NULL,
    tokens_entrada INTEGER NOT NULL DEFAULT 0,
    tokens_saida   INTEGER NOT NULL DEFAULT 0,
    custo_estimado NUMERIC(14,6) NOT NULL DEFAULT 0
);
CREATE INDEX idx_ai_call_log_provider ON ai_call_log (provider_id, created_at);
CREATE INDEX idx_ai_call_log_created ON ai_call_log (created_at);

-- Auditoria de alteracoes do registro (a chave nunca entra; so last4).
CREATE TABLE ai_config_audit (
    id          BIGSERIAL PRIMARY KEY,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    usuario_id  UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    acao        VARCHAR(30) NOT NULL,
    entidade    VARCHAR(30) NOT NULL,
    entidade_id UUID,
    antes       JSONB,
    depois      JSONB
);
CREATE INDEX idx_ai_config_audit_created ON ai_config_audit (created_at DESC);

-- Configuracao global do registro (chave/valor).
CREATE TABLE ai_config (
    chave      VARCHAR(60) PRIMARY KEY,
    valor      TEXT NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Cota diaria por usuario com reserva atomica (INT-003, INT-004).
CREATE TABLE ai_uso_diario (
    usuario_id UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    dia        DATE NOT NULL,
    chamadas   INTEGER NOT NULL DEFAULT 0 CHECK (chamadas >= 0),
    PRIMARY KEY (usuario_id, dia)
);

-- Historico de conversa desacoplado do provedor (INT-019, INT-009).
ALTER TABLE ia_interacoes ADD COLUMN provider_id UUID REFERENCES ai_providers(id) ON DELETE SET NULL;
-- Fim do 'gemini-2.0-flash' fixo: o modelo real e gravado pelo servico; o
-- default neutro so atende inserts legados/de teste sem modelo.
ALTER TABLE ia_interacoes ALTER COLUMN modelo SET DEFAULT '';
ALTER TABLE ia_interacoes ALTER COLUMN modelo TYPE VARCHAR(120);
ALTER TABLE ia_interacoes DROP CONSTRAINT IF EXISTS ia_interacoes_tipo_check;
ALTER TABLE ia_interacoes ADD CONSTRAINT ia_interacoes_tipo_check
    CHECK (tipo IN ('predicao_peso', 'anomalia', 'recomendacao', 'analise', 'analise_foto', 'chat_assistente', 'transcricao'));
