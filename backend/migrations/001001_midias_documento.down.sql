DELETE FROM midias WHERE contexto = 'documento';
ALTER TABLE midias DROP CONSTRAINT IF EXISTS ck_midias_alvo;
ALTER TABLE midias ADD CONSTRAINT ck_midias_alvo CHECK (
    (contexto = 'perfil' AND lote_id IS NULL AND granja_id IS NULL)
    OR (contexto IN ('granja', 'biosseguranca') AND granja_id IS NOT NULL AND lote_id IS NULL)
    OR (contexto IN ('chat', 'mortalidade', 'checklist', 'ia_campo') AND lote_id IS NOT NULL AND granja_id IS NULL)
);
ALTER TABLE midias DROP CONSTRAINT IF EXISTS ck_midias_contexto;
ALTER TABLE midias ADD CONSTRAINT ck_midias_contexto
    CHECK (contexto IN ('chat', 'mortalidade', 'checklist', 'ia_campo', 'granja', 'biosseguranca', 'perfil'));
