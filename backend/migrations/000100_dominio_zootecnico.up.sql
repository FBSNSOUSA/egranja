-- ============================================================================
-- eGranja - 000100: dominio zootecnico (P2-A)
-- ============================================================================
--   D27     fuso por granja (granjas.timezone)
--   D24     pesagem ave a ave ou em grupo, em gramas, com CV e uniformidade
--   DOM-018 unidades explicitas: colunas *_g em gramas
--   D25     causas de mortalidade com codigo estavel + tipo morte/eliminacao
--           (CHECK provisorio: o P2-E troca por FK para a tabela de causas)
--   D22     fechamento: peso entregue em gramas, sobra transferivel e snapshot
--           dos indicadores oficiais (lote_fechamentos)
--   D26     justificativa de carencia no fechamento
--   §4.10   alertas gravados com historico (tabela alertas)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- D27: fuso por granja
-- ----------------------------------------------------------------------------
ALTER TABLE granjas
    ADD COLUMN timezone VARCHAR(64) NOT NULL DEFAULT 'America/Sao_Paulo';

-- ----------------------------------------------------------------------------
-- D25: causas de mortalidade (codigos estaveis) e tipo morte/eliminacao
-- A lista e a uniao da especificacao (§4.8, EMBRAPA/UFFS) com as opcoes do
-- app: Natural -> indefinida, Descarte -> refugo, Outros -> outra.
-- ----------------------------------------------------------------------------
ALTER TABLE mortalidades DROP CONSTRAINT IF EXISTS mortalidades_causa_check;
ALTER TABLE mortalidades ALTER COLUMN causa DROP DEFAULT;
ALTER TABLE mortalidades ADD COLUMN tipo VARCHAR(12) NOT NULL DEFAULT 'morte'
    CONSTRAINT ck_mortalidades_tipo CHECK (tipo IN ('morte', 'eliminacao'));
UPDATE mortalidades SET causa = CASE causa
        WHEN 'Indefinida' THEN 'indefinida'
        WHEN 'Ascite' THEN 'ascite'
        WHEN 'Morte Subita' THEN 'morte_subita'
        WHEN 'Problemas Locomotores' THEN 'problemas_locomotores'
        WHEN 'Refugo' THEN 'refugo'
        WHEN 'Onfalite' THEN 'onfalite'
        WHEN 'Infecciosa' THEN 'infecciosa'
        ELSE 'outra' END;
UPDATE mortalidades SET causa = 'indefinida' WHERE causa IS NULL;
UPDATE mortalidades SET tipo = 'eliminacao' WHERE causa = 'refugo';
ALTER TABLE mortalidades ALTER COLUMN causa TYPE VARCHAR(40);
ALTER TABLE mortalidades ALTER COLUMN causa SET DEFAULT 'indefinida';
ALTER TABLE mortalidades ALTER COLUMN causa SET NOT NULL;
-- Provisorio (D25): o P2-E substitui este CHECK por FK para causas_mortalidade(codigo).
ALTER TABLE mortalidades ADD CONSTRAINT ck_mortalidades_causa CHECK (causa IN (
    'indefinida', 'ascite', 'morte_subita', 'problemas_locomotores', 'onfalite',
    'infecciosa', 'desidratacao', 'esmagamento', 'refugo', 'outra'));
ALTER TABLE mortalidades ADD CONSTRAINT ck_mortalidades_refugo_eliminacao
    CHECK (causa <> 'refugo' OR tipo = 'eliminacao');

-- ----------------------------------------------------------------------------
-- D24 / DOM-018: pesagens em gramas, metodo, CV e uniformidade
-- ----------------------------------------------------------------------------
ALTER TABLE pesagens RENAME COLUMN peso_total TO peso_total_g;
ALTER TABLE pesagens ALTER COLUMN peso_total_g TYPE BIGINT USING round(peso_total_g)::bigint;
ALTER TABLE pesagens RENAME COLUMN peso_medio TO peso_medio_g;
ALTER TABLE pesagens ALTER COLUMN peso_medio_g TYPE NUMERIC(10,2);
ALTER TABLE pesagens ADD COLUMN metodo VARCHAR(10) NOT NULL DEFAULT 'grupo'
    CONSTRAINT ck_pesagens_metodo CHECK (metodo IN ('ave_a_ave', 'grupo'));
ALTER TABLE pesagens ADD COLUMN cv_pct NUMERIC(6,2) CHECK (cv_pct >= 0);
ALTER TABLE pesagens ADD COLUMN uniformidade_pct NUMERIC(6,2) CHECK (uniformidade_pct BETWEEN 0 AND 100);
ALTER TABLE pesagens ADD CONSTRAINT ck_pesagens_cv_so_ave_a_ave
    CHECK (metodo = 'ave_a_ave' OR (cv_pct IS NULL AND uniformidade_pct IS NULL));
-- DOM-026: desempate por created_at na "ultima pesagem".
DROP INDEX IF EXISTS idx_pesagens_lote_data;
CREATE INDEX idx_pesagens_lote_data ON pesagens (lote_id, data DESC, created_at DESC);

ALTER TABLE pesagem_items RENAME COLUMN peso TO peso_g;
ALTER TABLE pesagem_items ALTER COLUMN peso_g TYPE INTEGER USING round(peso_g)::integer;
ALTER TABLE pesagem_items RENAME COLUMN peso_medio TO peso_medio_g;
ALTER TABLE pesagem_items ALTER COLUMN peso_medio_g TYPE NUMERIC(10,2);

-- ----------------------------------------------------------------------------
-- D22: fechamento do lote
-- ----------------------------------------------------------------------------
ALTER TABLE lotes RENAME COLUMN peso_total_entregue TO peso_entregue_g;
ALTER TABLE lotes ALTER COLUMN peso_entregue_g TYPE BIGINT USING round(peso_entregue_g * 1000)::bigint;
ALTER TABLE lotes ADD COLUMN sobra_transferir BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE lotes ADD COLUMN sobra_transferida_lote_id UUID REFERENCES lotes(id) ON DELETE SET NULL;

CREATE TABLE lote_fechamentos (
    lote_id                UUID PRIMARY KEY REFERENCES lotes(id) ON DELETE CASCADE,
    data_fechamento        DATE NOT NULL,
    idade_dias             INTEGER NOT NULL CHECK (idade_dias >= 0),
    aves_alojadas          INTEGER NOT NULL CHECK (aves_alojadas > 0),
    aves_entregues         INTEGER NOT NULL CHECK (aves_entregues > 0),
    mortalidade_registrada INTEGER NOT NULL CHECK (mortalidade_registrada >= 0),
    peso_entregue_g        BIGINT NOT NULL CHECK (peso_entregue_g > 0),
    peso_medio_entregue_g  NUMERIC(10,2) NOT NULL,
    racao_recebida_kg      NUMERIC(14,3) NOT NULL DEFAULT 0,
    sobra_racao_kg         NUMERIC(14,3) NOT NULL DEFAULT 0 CHECK (sobra_racao_kg >= 0),
    consumo_liquido_kg     NUMERIC(14,3) NOT NULL DEFAULT 0,
    viabilidade_pct        NUMERIC(6,2) NOT NULL,
    mortalidade_pct        NUMERIC(6,2) NOT NULL,
    gpd_g                  NUMERIC(8,2),
    ca                     NUMERIC(6,3),
    iea                    NUMERIC(6,3),
    iep                    NUMERIC(8,1),
    classificacao_iep      VARCHAR(20),
    densidade_kg_m2        NUMERIC(8,2),
    carencia_justificativa TEXT,
    finalizado_por         UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at             TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- §4.10: alertas gravados (historico por lote)
-- Um alerta "ativo" por (lote, tipo); quando a condicao some, vira "resolvido".
-- notificado_em e preenchido por quem envia o push (P2-C), para deduplicar.
-- ----------------------------------------------------------------------------
CREATE TABLE alertas (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id             UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    tipo                VARCHAR(40) NOT NULL,
    prioridade          VARCHAR(10) NOT NULL CHECK (prioridade IN ('CRITICA', 'ALTA', 'MEDIA')),
    condicao            TEXT NOT NULL,
    mensagem            TEXT NOT NULL,
    valor               NUMERIC(14,3),
    limite              NUMERIC(14,3),
    dias_de_vida        INTEGER,
    status              VARCHAR(10) NOT NULL DEFAULT 'ativo' CHECK (status IN ('ativo', 'resolvido')),
    primeira_ocorrencia TIMESTAMPTZ NOT NULL DEFAULT now(),
    ultima_ocorrencia   TIMESTAMPTZ NOT NULL DEFAULT now(),
    resolvido_em        TIMESTAMPTZ,
    notificado_em       TIMESTAMPTZ,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_alertas_resolvido CHECK ((status = 'resolvido') = (resolvido_em IS NOT NULL))
);
CREATE UNIQUE INDEX uq_alertas_ativo ON alertas (lote_id, tipo) WHERE status = 'ativo';
CREATE INDEX idx_alertas_lote ON alertas (lote_id, primeira_ocorrencia DESC);
CREATE INDEX idx_alertas_pendentes_notificacao ON alertas (prioridade) WHERE status = 'ativo' AND notificado_em IS NULL;
