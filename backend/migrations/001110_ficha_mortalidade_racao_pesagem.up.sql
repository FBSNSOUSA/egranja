-- ============================================================================
-- Granjex - 001110: ficha do lote, pagina 2 (Onda B1; D110 a D117)
-- ============================================================================
-- Adequa mortalidade, racao e pesagem a Ficha de Acompanhamento do Lote da
-- integradora (PLAN_AGR_9014, pagina 2):
--   mortalidades        tipo de baixa (natural | eliminado)
--   causas_mortalidade  grupo da ficha e tipos aceitos; novas causas Caquetico
--                       e Eliminado - outros; sai a coluna categoria (D110)
--   retiradas_aves      aves vivas retiradas para consumo proprio (D113),
--                       sincronizada; reduz aves vivas, nao e mortalidade
--   feed_receipts       vira movimento de racao: tipo do movimento, NF digitada
--                       ou NF-e, contraparte entre criadores (D112)
--   feed_consumptions   tipo de racao consumida
--   tipos_racao         marca a racao final (Finalizacao)
--   lotes               data de inicio da racao final (editavel) e perfil de
--                       pesagem (leve | pesado)
--   pesagens            idade programada da ficha (D115)
-- Idades e limiares ficam no codigo como padrao A VALIDAR PELO VETERINARIO.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Mortalidade (D110): o tipo de baixa e do registro, o grupo da ficha e da causa.
-- ----------------------------------------------------------------------------
ALTER TABLE causas_mortalidade
    ADD COLUMN grupo_ficha   VARCHAR(20) NOT NULL DEFAULT 'natural'
        CHECK (grupo_ficha IN ('natural', 'locomotor', 'refugo_caquetico', 'outros')),
    ADD COLUMN tipos_aceitos VARCHAR(10) NOT NULL DEFAULT 'natural'
        CHECK (tipos_aceitos IN ('natural', 'eliminado', 'ambos'));

UPDATE causas_mortalidade SET tipos_aceitos = 'ambos' WHERE codigo IN ('Indefinida', 'Outra');
UPDATE causas_mortalidade SET grupo_ficha = 'outros' WHERE codigo = 'Outra';
UPDATE causas_mortalidade SET grupo_ficha = 'locomotor', tipos_aceitos = 'ambos', nome = 'Problema locomotor'
 WHERE codigo = 'Problemas Locomotores';
UPDATE causas_mortalidade SET grupo_ficha = 'refugo_caquetico', tipos_aceitos = 'eliminado' WHERE codigo = 'Refugo';
UPDATE causas_mortalidade SET grupo_ficha = 'outros', tipos_aceitos = 'eliminado' WHERE codigo = 'Descarte';
INSERT INTO causas_mortalidade (codigo, nome, categoria, ordem, grupo_ficha, tipos_aceitos) VALUES
    ('Caquetico',        'Caquético',          'eliminacao', 115, 'refugo_caquetico', 'eliminado'),
    ('Eliminado Outros', 'Eliminado – outros', 'eliminacao', 125, 'outros',           'eliminado')
ON CONFLICT (codigo) DO NOTHING;

ALTER TABLE mortalidades
    ADD COLUMN tipo_baixa VARCHAR(10) NOT NULL DEFAULT 'natural' CHECK (tipo_baixa IN ('natural', 'eliminado'));
UPDATE mortalidades m SET tipo_baixa = 'eliminado'
  FROM causas_mortalidade c WHERE c.codigo = m.causa AND c.categoria = 'eliminacao';
CREATE INDEX idx_mortalidades_lote_tipo ON mortalidades (lote_id, data, tipo_baixa) WHERE deleted_at IS NULL;

ALTER TABLE causas_mortalidade DROP COLUMN categoria;

-- ----------------------------------------------------------------------------
-- Retirada de aves vivas (D113): frangos para consumo proprio da ficha.
-- ----------------------------------------------------------------------------
CREATE TABLE retiradas_aves (
    id             UUID PRIMARY KEY,
    lote_id        UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    data           DATE NOT NULL,
    quantidade     INTEGER NOT NULL CHECK (quantidade > 0),
    motivo         VARCHAR(20) NOT NULL DEFAULT 'consumo_proprio' CHECK (motivo IN ('consumo_proprio', 'outro')),
    observacao     TEXT,
    responsavel_id UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at     TIMESTAMPTZ,
    op_id          UUID UNIQUE
);
CREATE INDEX idx_retiradas_aves_lote ON retiradas_aves (lote_id, data) WHERE deleted_at IS NULL;
CREATE INDEX idx_retiradas_aves_sync ON retiradas_aves (updated_at, id);
CREATE TRIGGER tr_retiradas_aves_sync_touch BEFORE INSERT OR UPDATE ON retiradas_aves
    FOR EACH ROW EXECUTE FUNCTION sync_touch();

-- ----------------------------------------------------------------------------
-- Movimentos de racao (D111, D112).
-- ----------------------------------------------------------------------------
ALTER TABLE tipos_racao ADD COLUMN final BOOLEAN NOT NULL DEFAULT false;
UPDATE tipos_racao SET final = true WHERE nome = 'Finalizacao';

ALTER TABLE feed_receipts DROP CONSTRAINT IF EXISTS feed_receipts_origem_check;
ALTER TABLE feed_receipts RENAME COLUMN origem TO movimento;
ALTER TABLE feed_receipts ALTER COLUMN movimento SET DEFAULT 'recebimento_fabrica';
UPDATE feed_receipts SET movimento = CASE movimento
    WHEN 'compra' THEN 'recebimento_fabrica'
    WHEN 'remanescente_anterior' THEN 'sobra_lote_anterior'
    ELSE movimento END;
-- Recebimento da fabrica sem tipo (registros antigos) fica com a racao inicial.
UPDATE feed_receipts SET tipo_racao_id = (SELECT id FROM tipos_racao ORDER BY ordem LIMIT 1)
 WHERE movimento = 'recebimento_fabrica' AND tipo_racao_id IS NULL;
ALTER TABLE feed_receipts
    ADD COLUMN nf_numero           VARCHAR(20),
    ADD COLUMN nf_serie            VARCHAR(5),
    ADD COLUMN documento_fiscal_id UUID REFERENCES documentos_fiscais(id) ON DELETE SET NULL,
    ADD COLUMN contraparte_nome    VARCHAR(120),
    ADD COLUMN contraparte_codigo  VARCHAR(40),
    ADD COLUMN observacao          TEXT,
    ADD CONSTRAINT ck_feed_receipts_movimento CHECK (movimento IN
        ('recebimento_fabrica', 'sobra_lote_anterior', 'recebido_criador', 'transferido_criador', 'sobra_final')),
    ADD CONSTRAINT ck_feed_receipts_tipo_fabrica CHECK (movimento <> 'recebimento_fabrica' OR tipo_racao_id IS NOT NULL),
    ADD CONSTRAINT ck_feed_receipts_contraparte CHECK (
        movimento NOT IN ('recebido_criador', 'transferido_criador') OR contraparte_nome IS NOT NULL);

ALTER TABLE feed_consumptions
    ADD COLUMN tipo_racao_id UUID REFERENCES tipos_racao(id) ON DELETE SET NULL;

-- ----------------------------------------------------------------------------
-- Lote: inicio da racao final (editavel; sem ela, derivada) e perfil de pesagem.
-- ----------------------------------------------------------------------------
ALTER TABLE lotes
    ADD COLUMN data_inicio_racao_final DATE,
    ADD COLUMN perfil_pesagem          VARCHAR(10) CHECK (perfil_pesagem IN ('leve', 'pesado'));

-- ----------------------------------------------------------------------------
-- Pesagem programada (D115): a idade da ficha a que a pesagem corresponde.
-- ----------------------------------------------------------------------------
ALTER TABLE pesagens
    ADD COLUMN idade_programada SMALLINT CHECK (idade_programada BETWEEN 1 AND 70);
