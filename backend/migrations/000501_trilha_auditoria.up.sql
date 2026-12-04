-- ============================================================================
-- eGranja - 000501 (P2-E): trilha de auditoria integra (D17, SEC-019, GO-006, DB-011)
--   * seq por lote com UNIQUE (lote_id, seq): a insercao e serializada por
--     advisory lock na aplicacao e o banco rejeita forks;
--   * dados_canonicos: bytes exatos que entram no SHA-256 (o jsonb normaliza chaves);
--   * somente insercao: UPDATE e DELETE sao recusados por trigger.
-- ============================================================================

ALTER TABLE rastreabilidade_chain
    ADD COLUMN seq             BIGINT,
    ADD COLUMN dados_canonicos TEXT;

-- Elos antigos (se houver): numera por ordem de criacao. Os hashes antigos usavam
-- outro formato e vao aparecer como nao verificaveis, o que e o comportamento honesto.
UPDATE rastreabilidade_chain c
   SET seq = x.rn, dados_canonicos = c.dados::text
  FROM (SELECT id, row_number() OVER (PARTITION BY lote_id ORDER BY created_at, id) AS rn
          FROM rastreabilidade_chain) x
 WHERE x.id = c.id;

ALTER TABLE rastreabilidade_chain
    ALTER COLUMN seq SET NOT NULL,
    ALTER COLUMN dados_canonicos SET NOT NULL,
    ADD CONSTRAINT ck_chain_seq CHECK (seq >= 1),
    ADD CONSTRAINT uq_chain_lote_seq UNIQUE (lote_id, seq);

CREATE OR REPLACE FUNCTION trilha_somente_insercao() RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'rastreabilidade_chain e somente de insercao (trilha de auditoria)';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER tr_chain_imutavel BEFORE UPDATE OR DELETE ON rastreabilidade_chain
    FOR EACH ROW EXECUTE FUNCTION trilha_somente_insercao();
