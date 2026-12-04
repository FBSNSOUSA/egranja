-- ============================================================================
-- eGranja - 000503 (P2-E): sanidade (REQ-006, DOM-013)
--   gtas                      GTA com destino, finalidade e certificado
--   biosseguranca_checklists  checklist de biosseguridade por granja, com score
--   vacinas_programadas       calendario e lembretes de vacina
-- ============================================================================
CREATE TABLE gtas (
    id                     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id                UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    numero                 VARCHAR(40),
    origem                 VARCHAR(200) NOT NULL,
    destino                VARCHAR(200) NOT NULL,
    finalidade             VARCHAR(100) NOT NULL,
    especie                VARCHAR(60) NOT NULL DEFAULT 'Gallus gallus domesticus',
    quantidade             INTEGER NOT NULL CHECK (quantidade > 0),
    data_emissao           DATE NOT NULL,
    data_abate             DATE NOT NULL,
    certificado_sanitario  VARCHAR(100),
    justificativa_carencia TEXT,
    emitido_por            UUID NOT NULL REFERENCES usuarios(id) ON DELETE RESTRICT,
    created_at             TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_gtas_lote ON gtas (lote_id, data_emissao DESC);

CREATE TABLE biosseguranca_checklists (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    granja_id      UUID NOT NULL REFERENCES granjas(id) ON DELETE CASCADE,
    data           DATE NOT NULL,
    itens          JSONB NOT NULL,
    conformes      INTEGER NOT NULL CHECK (conformes >= 0),
    total          INTEGER NOT NULL CHECK (total > 0),
    score          NUMERIC(5,2) NOT NULL CHECK (score BETWEEN 0 AND 100),
    responsavel_id UUID NOT NULL REFERENCES usuarios(id) ON DELETE RESTRICT,
    observacao     TEXT,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_bio_conformes CHECK (conformes <= total)
);
CREATE INDEX idx_biosseg_granja ON biosseguranca_checklists (granja_id, data DESC);

CREATE TABLE vacinas_programadas (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id             UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    vacina              VARCHAR(200) NOT NULL,
    data_prevista       DATE NOT NULL,
    status              VARCHAR(20) NOT NULL DEFAULT 'pendente'
        CHECK (status IN ('pendente', 'aplicada', 'cancelada')),
    vacinacao_id        UUID REFERENCES vacinacoes(id) ON DELETE SET NULL,
    lembrete_enviado_em TIMESTAMPTZ,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_vac_prog_lote ON vacinas_programadas (lote_id, data_prevista);
CREATE INDEX idx_vac_prog_pendentes ON vacinas_programadas (data_prevista) WHERE status = 'pendente';
