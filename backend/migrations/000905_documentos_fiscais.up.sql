-- ============================================================================
-- eGranja - 000905: importacao de NF-e por XML ou chave de acesso (L6)
-- ============================================================================
-- O XML tem dado pessoal e fiscal: retencao de 5 anos configuravel (D63).
-- O XML bruto fica na coluna (limite de 2 MB); migrar para o storage S3 e
-- pendencia registrada no relatorio do pacote.
CREATE TABLE documentos_fiscais (
    id                    UUID PRIMARY KEY,
    granja_id             UUID NOT NULL REFERENCES granjas(id) ON DELETE CASCADE,
    chave                 CHAR(44) NOT NULL,
    origem                VARCHAR(8) NOT NULL CHECK (origem IN ('xml', 'chave')),
    status                VARCHAR(12) NOT NULL DEFAULT 'rascunho' CHECK (status IN ('rascunho', 'confirmado')),
    emitente_cnpj         VARCHAR(14),
    emitente_nome         VARCHAR(200),
    numero                VARCHAR(12),
    serie                 VARCHAR(4),
    emitido_em            TIMESTAMPTZ,
    valor_total           NUMERIC(14,2),
    itens                 JSONB NOT NULL DEFAULT '[]',
    xml_bruto             TEXT,
    feed_receipt_id       UUID REFERENCES feed_receipts(id) ON DELETE SET NULL,
    caixa_lancamento_id   UUID REFERENCES caixa_lancamentos(id) ON DELETE SET NULL,
    retencao_ate          DATE NOT NULL DEFAULT (current_date + 1826),
    criado_por            UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at            TIMESTAMPTZ
);
CREATE UNIQUE INDEX uq_documentos_fiscais_chave ON documentos_fiscais (granja_id, chave) WHERE deleted_at IS NULL;
CREATE INDEX idx_documentos_fiscais_granja ON documentos_fiscais (granja_id, emitido_em DESC);
