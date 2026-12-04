-- ============================================================================
-- eGranja - 000301: midia com contexto de granja e de usuario (P2-C, integracao)
-- ============================================================================
--   INT-001/SEC-016  a midia pertence a um lote (chat, mortalidade, checklist,
--                    ia_campo), a uma granja (foto da granja, fotos do checklist
--                    de biosseguridade) ou ao proprio usuario (foto de perfil).
--                    A authz segue o dono: lote, granja ou usuario.
--   Quem guarda a foto guarda o midia_id (a URL pre-assinada expira em 15 min).
-- ============================================================================

ALTER TABLE midias ALTER COLUMN lote_id DROP NOT NULL;
ALTER TABLE midias ADD COLUMN granja_id UUID REFERENCES granjas(id) ON DELETE CASCADE;

ALTER TABLE midias DROP CONSTRAINT IF EXISTS midias_contexto_check;
ALTER TABLE midias ADD CONSTRAINT ck_midias_contexto
    CHECK (contexto IN ('chat', 'mortalidade', 'checklist', 'ia_campo', 'granja', 'biosseguranca', 'perfil'));
ALTER TABLE midias ADD CONSTRAINT ck_midias_alvo CHECK (
    (contexto = 'perfil' AND lote_id IS NULL AND granja_id IS NULL)
    OR (contexto IN ('granja', 'biosseguranca') AND granja_id IS NOT NULL AND lote_id IS NULL)
    OR (contexto IN ('chat', 'mortalidade', 'checklist', 'ia_campo') AND lote_id IS NOT NULL AND granja_id IS NULL)
);
CREATE INDEX idx_midias_granja ON midias (granja_id, created_at DESC) WHERE granja_id IS NOT NULL;
CREATE INDEX idx_midias_usuario ON midias (usuario_id);

-- Foto de perfil e foto da granja apontam para a midia (nunca para uma URL).
ALTER TABLE usuarios ADD COLUMN foto_midia_id UUID REFERENCES midias(id) ON DELETE SET NULL;
ALTER TABLE granjas ADD COLUMN foto_midia_id UUID REFERENCES midias(id) ON DELETE SET NULL;
