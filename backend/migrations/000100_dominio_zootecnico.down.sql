-- Reverte 000100_dominio_zootecnico.
DROP TABLE IF EXISTS alertas;
DROP TABLE IF EXISTS lote_fechamentos;

ALTER TABLE lotes DROP COLUMN IF EXISTS sobra_transferida_lote_id;
ALTER TABLE lotes DROP COLUMN IF EXISTS sobra_transferir;
ALTER TABLE lotes ALTER COLUMN peso_entregue_g TYPE NUMERIC(12,3) USING (peso_entregue_g / 1000.0);
ALTER TABLE lotes RENAME COLUMN peso_entregue_g TO peso_total_entregue;

ALTER TABLE pesagem_items ALTER COLUMN peso_medio_g TYPE NUMERIC(12,3);
ALTER TABLE pesagem_items RENAME COLUMN peso_medio_g TO peso_medio;
ALTER TABLE pesagem_items ALTER COLUMN peso_g TYPE NUMERIC(12,3);
ALTER TABLE pesagem_items RENAME COLUMN peso_g TO peso;

DROP INDEX IF EXISTS idx_pesagens_lote_data;
CREATE INDEX idx_pesagens_lote_data ON pesagens (lote_id, data DESC);
ALTER TABLE pesagens DROP CONSTRAINT IF EXISTS ck_pesagens_cv_so_ave_a_ave;
ALTER TABLE pesagens DROP COLUMN IF EXISTS uniformidade_pct;
ALTER TABLE pesagens DROP COLUMN IF EXISTS cv_pct;
ALTER TABLE pesagens DROP COLUMN IF EXISTS metodo;
ALTER TABLE pesagens ALTER COLUMN peso_medio_g TYPE NUMERIC(12,3);
ALTER TABLE pesagens RENAME COLUMN peso_medio_g TO peso_medio;
ALTER TABLE pesagens ALTER COLUMN peso_total_g TYPE NUMERIC(12,3);
ALTER TABLE pesagens RENAME COLUMN peso_total_g TO peso_total;

ALTER TABLE granjas DROP COLUMN IF EXISTS timezone;
