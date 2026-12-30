-- Reverte 001110 (ficha do lote, pagina 2). Movimentos de racao entre
-- criadores e retiradas de aves nao cabem no formato antigo e sao apagados.

ALTER TABLE pesagens DROP COLUMN IF EXISTS idade_programada;

ALTER TABLE lotes
    DROP COLUMN IF EXISTS data_inicio_racao_final,
    DROP COLUMN IF EXISTS perfil_pesagem;

ALTER TABLE feed_consumptions DROP COLUMN IF EXISTS tipo_racao_id;

DELETE FROM feed_receipts WHERE movimento IN ('recebido_criador', 'transferido_criador');
ALTER TABLE feed_receipts
    DROP CONSTRAINT IF EXISTS ck_feed_receipts_movimento,
    DROP CONSTRAINT IF EXISTS ck_feed_receipts_tipo_fabrica,
    DROP CONSTRAINT IF EXISTS ck_feed_receipts_contraparte,
    DROP COLUMN IF EXISTS nf_numero,
    DROP COLUMN IF EXISTS nf_serie,
    DROP COLUMN IF EXISTS documento_fiscal_id,
    DROP COLUMN IF EXISTS contraparte_nome,
    DROP COLUMN IF EXISTS contraparte_codigo,
    DROP COLUMN IF EXISTS observacao;
UPDATE feed_receipts SET movimento = CASE movimento
    WHEN 'recebimento_fabrica' THEN 'compra'
    WHEN 'sobra_lote_anterior' THEN 'remanescente_anterior'
    ELSE movimento END;
ALTER TABLE feed_receipts RENAME COLUMN movimento TO origem;
ALTER TABLE feed_receipts ALTER COLUMN origem SET DEFAULT 'compra';
ALTER TABLE feed_receipts ADD CONSTRAINT feed_receipts_origem_check
    CHECK (origem IN ('compra', 'remanescente_anterior', 'sobra_final'));

ALTER TABLE tipos_racao DROP COLUMN IF EXISTS final;

DROP TABLE IF EXISTS retiradas_aves;

ALTER TABLE causas_mortalidade
    ADD COLUMN categoria VARCHAR(20) NOT NULL DEFAULT 'mortalidade' CHECK (categoria IN ('mortalidade', 'eliminacao'));
UPDATE causas_mortalidade SET categoria = 'eliminacao' WHERE codigo IN ('Refugo', 'Descarte', 'Caquetico', 'Eliminado Outros');
ALTER TABLE causas_mortalidade ALTER COLUMN categoria DROP DEFAULT;

DROP INDEX IF EXISTS idx_mortalidades_lote_tipo;
ALTER TABLE mortalidades DROP COLUMN IF EXISTS tipo_baixa;
UPDATE mortalidades SET causa = 'Refugo' WHERE causa = 'Caquetico';
UPDATE mortalidades SET causa = 'Descarte' WHERE causa = 'Eliminado Outros';
DELETE FROM causas_mortalidade WHERE codigo IN ('Caquetico', 'Eliminado Outros');
UPDATE causas_mortalidade SET nome = 'Problemas locomotores' WHERE codigo = 'Problemas Locomotores';
ALTER TABLE causas_mortalidade
    DROP COLUMN IF EXISTS grupo_ficha,
    DROP COLUMN IF EXISTS tipos_aceitos;
