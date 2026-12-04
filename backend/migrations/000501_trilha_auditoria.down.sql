DROP TRIGGER IF EXISTS tr_chain_imutavel ON rastreabilidade_chain;
DROP FUNCTION IF EXISTS trilha_somente_insercao();
ALTER TABLE rastreabilidade_chain
    DROP CONSTRAINT IF EXISTS uq_chain_lote_seq,
    DROP CONSTRAINT IF EXISTS ck_chain_seq,
    DROP COLUMN IF EXISTS dados_canonicos,
    DROP COLUMN IF EXISTS seq;
