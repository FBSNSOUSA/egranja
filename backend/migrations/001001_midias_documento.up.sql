-- ============================================================================
-- Granjex - 001001: midia de foto de anotacao (D101)
-- ============================================================================
--   A foto de uma anotacao ou ficha de papel (pesagem, mortalidade, nota de
--   racao) lida pela IA fica no lote como evidencia, no contexto 'documento'.
--   Ela nasce pendente e so fica ativa se o usuario confirmar os registros;
--   a pendente sai pelo job midias-pendentes e a ativa pela retencao (D63).
-- ============================================================================

ALTER TABLE midias DROP CONSTRAINT IF EXISTS ck_midias_contexto;
ALTER TABLE midias ADD CONSTRAINT ck_midias_contexto
    CHECK (contexto IN ('chat', 'mortalidade', 'checklist', 'ia_campo', 'documento', 'granja', 'biosseguranca', 'perfil'));
ALTER TABLE midias DROP CONSTRAINT IF EXISTS ck_midias_alvo;
ALTER TABLE midias ADD CONSTRAINT ck_midias_alvo CHECK (
    (contexto = 'perfil' AND lote_id IS NULL AND granja_id IS NULL)
    OR (contexto IN ('granja', 'biosseguranca') AND granja_id IS NOT NULL AND lote_id IS NULL)
    OR (contexto IN ('chat', 'mortalidade', 'checklist', 'ia_campo', 'documento') AND lote_id IS NOT NULL AND granja_id IS NULL)
);
