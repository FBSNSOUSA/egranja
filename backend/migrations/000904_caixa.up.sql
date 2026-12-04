-- ============================================================================
-- eGranja - 000904: caixa geral da propriedade com rateio por lote (L1)
-- ============================================================================
-- Dado financeiro: nao entra no sync de campo nem no pull do operador.
CREATE TABLE caixa_lancamentos (
    id         UUID PRIMARY KEY,
    granja_id  UUID NOT NULL REFERENCES granjas(id) ON DELETE CASCADE,
    tipo       VARCHAR(10) NOT NULL CHECK (tipo IN ('despesa', 'receita')),
    categoria  VARCHAR(40) NOT NULL CHECK (categoria IN (
        'mao_de_obra', 'energia', 'aquecimento', 'cama', 'manutencao', 'depreciacao', 'agua',
        'venda_cama_esterco', 'insumos', 'outros')),
    valor      NUMERIC(14,2) NOT NULL CHECK (valor > 0),
    data       DATE NOT NULL,
    descricao  VARCHAR(200),
    midia_id   UUID REFERENCES midias(id) ON DELETE SET NULL,
    criado_por UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at TIMESTAMPTZ
);
CREATE INDEX idx_caixa_granja_data ON caixa_lancamentos (granja_id, data DESC) WHERE deleted_at IS NULL;

CREATE TABLE caixa_rateios (
    id            UUID PRIMARY KEY,
    lancamento_id UUID NOT NULL REFERENCES caixa_lancamentos(id) ON DELETE CASCADE,
    lote_id       UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    percentual    NUMERIC(5,2) NOT NULL CHECK (percentual > 0 AND percentual <= 100),
    valor         NUMERIC(14,2) NOT NULL CHECK (valor >= 0),
    UNIQUE (lancamento_id, lote_id)
);

-- O rateio gera o custo do lote pelo mesmo registro (nunca duplica o valor).
ALTER TABLE custos_lote ADD COLUMN caixa_rateio_id UUID UNIQUE REFERENCES caixa_rateios(id) ON DELETE CASCADE;
