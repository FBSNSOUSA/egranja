-- ============================================================================
-- Granjex - 001120: ficha do lote, pagina 3 (Onda B2; D118 a D125)
-- ============================================================================
-- Adequa agua, sanidade, ambiencia e intervalo a Ficha de Acompanhamento do
-- Lote da integradora (PLAN_AGR_9014, pagina 3; cloro e pH da pagina 2):
--   water_consumptions   leitura do hidrometro (m3 acumulado) e horario da
--                        leitura; consumo derivado da leitura anterior (D118)
--   galpaos              horario fixo da leitura do hidrometro (D119)
--   medicoes_cloro       pH e acao corretiva (D120)
--   granjas              faixa de pH da agua (D120)
--   medicamentos         quantidade, partida, validade, veterinario, prescricao;
--                        entra no sync (deleted_at, op_id, updated_at) (D121)
--   produtos_quimicos    nova entidade sincronizada (D122)
--   registros_ambientais acao Registro no sync (operador registra) (D123)
--   acoes_ambiente       acoes por equipamento por dia, sincronizada (D124)
--   galpao_ciclo_etapas  alvo da desinfeccao: galpao, silo ou caixa d'agua (D125)
--   lotes                observacoes do parceiro (D125)
-- Faixas e limiares ficam no codigo como padrao A VALIDAR PELO VETERINARIO.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Agua (D118, D119): o consumo pode vir da leitura do hidrometro. A primeira
-- leitura do lote nao tem consumo (quantidade_litros nula).
-- ----------------------------------------------------------------------------
ALTER TABLE water_consumptions DROP CONSTRAINT IF EXISTS water_consumptions_quantidade_litros_check;
ALTER TABLE water_consumptions
    ALTER COLUMN quantidade_litros DROP NOT NULL,
    ADD COLUMN leitura_hidrometro_m3 NUMERIC(12,3) CHECK (leitura_hidrometro_m3 >= 0),
    ADD COLUMN lido_em               TIMESTAMPTZ,
    ADD COLUMN troca_hidrometro      BOOLEAN NOT NULL DEFAULT false,
    ADD CONSTRAINT ck_water_quantidade CHECK (quantidade_litros IS NULL OR quantidade_litros >= 0),
    ADD CONSTRAINT ck_water_origem CHECK (quantidade_litros IS NOT NULL OR leitura_hidrometro_m3 IS NOT NULL);
CREATE INDEX idx_water_hidrometro ON water_consumptions (lote_id, lido_em)
    WHERE leitura_hidrometro_m3 IS NOT NULL AND deleted_at IS NULL;

ALTER TABLE galpaos ADD COLUMN hora_leitura_agua TIME;

-- ----------------------------------------------------------------------------
-- Cloro e pH (D120).
-- ----------------------------------------------------------------------------
ALTER TABLE medicoes_cloro
    ADD COLUMN ph             NUMERIC(4,2) CHECK (ph BETWEEN 0 AND 14),
    ADD COLUMN acao_corretiva TEXT;

ALTER TABLE granjas
    ADD COLUMN ph_min NUMERIC(4,2) NOT NULL DEFAULT 6.00 CHECK (ph_min BETWEEN 0 AND 14),
    ADD COLUMN ph_max NUMERIC(4,2) NOT NULL DEFAULT 7.50 CHECK (ph_max BETWEEN 0 AND 14),
    ADD CONSTRAINT ck_granjas_ph_faixa CHECK (ph_max > ph_min);

-- ----------------------------------------------------------------------------
-- Medicamentos terapeuticos (D121): campos da ficha e sync.
-- ----------------------------------------------------------------------------
ALTER TABLE medicamentos
    ADD COLUMN quantidade       NUMERIC(12,3) CHECK (quantidade > 0),
    ADD COLUMN unidade          VARCHAR(10) CHECK (unidade IN ('kg', 'g', 'L', 'mL', 'un', 'dose')),
    ADD COLUMN partida          VARCHAR(60),
    ADD COLUMN validade         DATE,
    ADD COLUMN veterinario_id   UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    ADD COLUMN veterinario_nome VARCHAR(200),
    ADD COLUMN veterinario_crmv VARCHAR(30),
    ADD COLUMN prescricao       VARCHAR(200),
    ADD COLUMN responsavel_id   UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    ADD COLUMN updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    ADD COLUMN deleted_at       TIMESTAMPTZ,
    ADD COLUMN op_id            UUID UNIQUE;
CREATE INDEX idx_medicamentos_sync ON medicamentos (updated_at, id);
CREATE TRIGGER tr_medicamentos_sync_touch BEFORE INSERT OR UPDATE ON medicamentos
    FOR EACH ROW EXECUTE FUNCTION sync_touch();

-- ----------------------------------------------------------------------------
-- Produtos quimicos (D122): desinfetantes, detergentes e similares usados no lote.
-- ----------------------------------------------------------------------------
CREATE TABLE produtos_quimicos (
    id             UUID PRIMARY KEY,
    lote_id        UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    data           DATE NOT NULL,
    produto        VARCHAR(120) NOT NULL,
    quantidade     NUMERIC(12,3) CHECK (quantidade > 0),
    unidade        VARCHAR(10) CHECK (unidade IN ('kg', 'g', 'L', 'mL', 'un')),
    partida        VARCHAR(60),
    diluicao       VARCHAR(60),
    finalidade     VARCHAR(20) NOT NULL DEFAULT 'desinfeccao'
        CHECK (finalidade IN ('desinfeccao', 'limpeza', 'tratamento_agua', 'controle_pragas', 'cama', 'outro')),
    responsavel    VARCHAR(120),
    responsavel_id UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    observacao     TEXT,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at     TIMESTAMPTZ,
    op_id          UUID UNIQUE
);
CREATE INDEX idx_produtos_quimicos_lote ON produtos_quimicos (lote_id, data) WHERE deleted_at IS NULL;
CREATE INDEX idx_produtos_quimicos_sync ON produtos_quimicos (updated_at, id);
CREATE TRIGGER tr_produtos_quimicos_sync_touch BEFORE INSERT OR UPDATE ON produtos_quimicos
    FOR EACH ROW EXECUTE FUNCTION sync_touch();

-- ----------------------------------------------------------------------------
-- Ambiencia (D123, D124): acoes tomadas por equipamento quando a temperatura
-- ou a umidade sai da faixa. Duplicata do mesmo dia e equipamento (dois
-- aparelhos offline) e aceita: a grade mostra um X por celula.
-- ----------------------------------------------------------------------------
CREATE TABLE acoes_ambiente (
    id             UUID PRIMARY KEY,
    lote_id        UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    data           DATE NOT NULL,
    equipamento    VARCHAR(12) NOT NULL
        CHECK (equipamento IN ('exaustor', 'nebulizador', 'ventilador', 'cortina', 'aquecedor')),
    motivo         VARCHAR(20) CHECK (motivo IN ('temperatura_alta', 'temperatura_baixa', 'umidade_alta', 'umidade_baixa', 'outro')),
    observacao     TEXT,
    responsavel_id UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at     TIMESTAMPTZ,
    op_id          UUID UNIQUE
);
CREATE INDEX idx_acoes_ambiente_lote ON acoes_ambiente (lote_id, data) WHERE deleted_at IS NULL;
CREATE INDEX idx_acoes_ambiente_sync ON acoes_ambiente (updated_at, id);
CREATE TRIGGER tr_acoes_ambiente_sync_touch BEFORE INSERT OR UPDATE ON acoes_ambiente
    FOR EACH ROW EXECUTE FUNCTION sync_touch();

-- ----------------------------------------------------------------------------
-- Intervalo entre lotes (D125): a desinfeccao tem alvo (galpao, silo, caixa
-- d'agua); as tres entram juntas no bloco da ficha.
-- ----------------------------------------------------------------------------
ALTER TABLE galpao_ciclo_etapas
    ADD COLUMN alvo VARCHAR(12) NOT NULL DEFAULT 'galpao' CHECK (alvo IN ('galpao', 'silo', 'caixa_agua'));

ALTER TABLE lotes ADD COLUMN observacoes_parceiro TEXT;
