ALTER TABLE granjas DROP COLUMN IF EXISTS foto_midia_id;
ALTER TABLE usuarios DROP COLUMN IF EXISTS foto_midia_id;

DROP INDEX IF EXISTS idx_midias_usuario;
DROP INDEX IF EXISTS idx_midias_granja;
-- Midias sem lote nao cabem no schema anterior (os objetos no storage ficam
-- orfaos e saem pelo expurgo).
DELETE FROM midias WHERE lote_id IS NULL;
ALTER TABLE midias DROP CONSTRAINT IF EXISTS ck_midias_alvo;
ALTER TABLE midias DROP CONSTRAINT IF EXISTS ck_midias_contexto;
ALTER TABLE midias ADD CONSTRAINT midias_contexto_check
    CHECK (contexto IN ('chat', 'mortalidade', 'checklist', 'ia_campo'));
ALTER TABLE midias DROP COLUMN IF EXISTS granja_id;
ALTER TABLE midias ALTER COLUMN lote_id SET NOT NULL;
