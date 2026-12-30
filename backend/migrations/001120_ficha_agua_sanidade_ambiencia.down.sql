-- Reverte 001120 (ficha do lote, pagina 3). Leituras do hidrometro sem
-- consumo, produtos quimicos, acoes de ambiente e medicamentos excluidos sao
-- apagados.

ALTER TABLE lotes DROP COLUMN IF EXISTS observacoes_parceiro;

DELETE FROM galpao_ciclo_etapas WHERE alvo <> 'galpao';
ALTER TABLE galpao_ciclo_etapas DROP COLUMN IF EXISTS alvo;

DROP TABLE IF EXISTS acoes_ambiente;
DROP TABLE IF EXISTS produtos_quimicos;

DELETE FROM medicamentos WHERE deleted_at IS NOT NULL;
DROP TRIGGER IF EXISTS tr_medicamentos_sync_touch ON medicamentos;
DROP INDEX IF EXISTS idx_medicamentos_sync;
ALTER TABLE medicamentos
    DROP COLUMN IF EXISTS quantidade,
    DROP COLUMN IF EXISTS unidade,
    DROP COLUMN IF EXISTS partida,
    DROP COLUMN IF EXISTS validade,
    DROP COLUMN IF EXISTS veterinario_id,
    DROP COLUMN IF EXISTS veterinario_nome,
    DROP COLUMN IF EXISTS veterinario_crmv,
    DROP COLUMN IF EXISTS prescricao,
    DROP COLUMN IF EXISTS responsavel_id,
    DROP COLUMN IF EXISTS updated_at,
    DROP COLUMN IF EXISTS deleted_at,
    DROP COLUMN IF EXISTS op_id;

ALTER TABLE granjas
    DROP CONSTRAINT IF EXISTS ck_granjas_ph_faixa,
    DROP COLUMN IF EXISTS ph_min,
    DROP COLUMN IF EXISTS ph_max;

ALTER TABLE medicoes_cloro
    DROP COLUMN IF EXISTS ph,
    DROP COLUMN IF EXISTS acao_corretiva;

ALTER TABLE galpaos DROP COLUMN IF EXISTS hora_leitura_agua;

DELETE FROM water_consumptions WHERE quantidade_litros IS NULL OR quantidade_litros = 0;
DROP INDEX IF EXISTS idx_water_hidrometro;
ALTER TABLE water_consumptions
    DROP CONSTRAINT IF EXISTS ck_water_quantidade,
    DROP CONSTRAINT IF EXISTS ck_water_origem,
    DROP COLUMN IF EXISTS leitura_hidrometro_m3,
    DROP COLUMN IF EXISTS lido_em,
    DROP COLUMN IF EXISTS troca_hidrometro,
    ALTER COLUMN quantidade_litros SET NOT NULL,
    ADD CONSTRAINT water_consumptions_quantidade_litros_check CHECK (quantidade_litros > 0);
