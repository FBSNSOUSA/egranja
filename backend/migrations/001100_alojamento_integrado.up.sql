-- ============================================================================
-- Granjex - 001100: alojamento integrado (Onda A; D102 a D109)
-- ============================================================================
-- Adequa o cadastro do lote a Ficha de Acompanhamento do Lote da integradora
-- (PLAN_AGR_9014, pagina 1) e a e-GTA:
--   granjas            identificacao na integradora e telefone de contato
--   galpaos            numero do aviario na integradora
--   lotes              numero do lote na integradora, tecnico e numero da cama
--   lote_origens       formacao do lote (N origens por lote), sincronizada
--   lote_recebimentos  recebimento dos pintos (1 por lote), sincronizada
--   vacinacoes         local (incubatorio/campo), origem, dose, fabricante,
--                      tipo de produto e colunas de sync
--   gtas               registro de GTA de entrada ou de saida, sincronizado
-- Limiares de dominio (temperaturas, tempo de transporte) ficam no codigo
-- como padrao A VALIDAR PELO VETERINARIO.
-- ============================================================================

ALTER TABLE granjas
    ADD COLUMN telefone                    VARCHAR(30),
    ADD COLUMN integradora_nome            VARCHAR(120),
    ADD COLUMN codigo_parceiro             VARCHAR(40),
    ADD COLUMN codigo_estabelecimento_oesa VARCHAR(40);

ALTER TABLE galpaos
    ADD COLUMN numero_aviario VARCHAR(20);

ALTER TABLE lotes
    ADD COLUMN codigo_integradora VARCHAR(40),
    ADD COLUMN tecnico_id         UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    ADD COLUMN cama_ciclo         INTEGER CHECK (cama_ciclo BETWEEN 1 AND 99);

-- ----------------------------------------------------------------------------
-- Formacao do lote: cada linha e uma origem (incubatorio + lote de matrizes).
-- lotes.quantidade passa a ser a soma das alojadas menos os mortos na chegada
-- quando houver origens (D103).
-- ----------------------------------------------------------------------------
CREATE TABLE lote_origens (
    id                    UUID PRIMARY KEY,
    lote_id               UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    incubatorio           VARCHAR(120) NOT NULL,
    lote_recria           VARCHAR(40),
    recria_global_gap     BOOLEAN NOT NULL DEFAULT false,
    lote_producao         VARCHAR(40),
    producao_global_gap   BOOLEAN NOT NULL DEFAULT false,
    quantidade_programada INTEGER CHECK (quantidade_programada > 0),
    quantidade_alojada    INTEGER NOT NULL CHECK (quantidade_alojada > 0),
    idade_matriz_semanas  INTEGER CHECK (idade_matriz_semanas BETWEEN 18 AND 80),
    linhagem_codigo       VARCHAR(40),
    linhagem              VARCHAR(50),
    sexo                  VARCHAR(10) NOT NULL CHECK (sexo IN ('Femea', 'Macho', 'Misto')),
    created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at            TIMESTAMPTZ,
    op_id                 UUID UNIQUE
);
CREATE INDEX idx_lote_origens_lote ON lote_origens (lote_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_lote_origens_sync ON lote_origens (updated_at, id);
CREATE TRIGGER tr_lote_origens_sync_touch BEFORE INSERT OR UPDATE ON lote_origens
    FOR EACH ROW EXECUTE FUNCTION sync_touch();

-- ----------------------------------------------------------------------------
-- Recebimento dos pintos (um por lote). Horarios em hora civil da granja,
-- gravados como UTC sem conversao (DB-007 exige timestamptz).
-- mortos_chegada (DOA) NAO e mortalidade do lote (D104).
-- ----------------------------------------------------------------------------
CREATE TABLE lote_recebimentos (
    id                         UUID PRIMARY KEY,
    lote_id                    UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    carregamento_em            TIMESTAMPTZ,
    temp_pinteira_carregamento NUMERIC(4,1) CHECK (temp_pinteira_carregamento BETWEEN -10 AND 60),
    chegada_em                 TIMESTAMPTZ,
    temp_pinteira_chegada      NUMERIC(4,1) CHECK (temp_pinteira_chegada BETWEEN -10 AND 60),
    pessoas_descarregamento    SMALLINT CHECK (pessoas_descarregamento BETWEEN 0 AND 100),
    temp_aviario               NUMERIC(4,1) CHECK (temp_aviario BETWEEN -10 AND 60),
    peso_medio_pinto_g         NUMERIC(6,1) CHECK (peso_medio_pinto_g > 0),
    mortos_chegada             INTEGER NOT NULL DEFAULT 0 CHECK (mortos_chegada >= 0),
    uniformidade               VARCHAR(10) CHECK (uniformidade IN ('bom', 'regular', 'ruim')),
    aspecto                    VARCHAR(10) CHECK (aspecto IN ('bom', 'regular', 'ruim')),
    racao_comedouro            BOOLEAN,
    campanulas_ligadas         BOOLEAN,
    agua_bebedouro             BOOLEAN,
    placa                      VARCHAR(10),
    motorista                  VARCHAR(120),
    observacao                 TEXT,
    responsavel_id             UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at                 TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at                 TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at                 TIMESTAMPTZ,
    op_id                      UUID UNIQUE,
    CONSTRAINT ck_recebimento_horarios CHECK (chegada_em IS NULL OR carregamento_em IS NULL OR chegada_em >= carregamento_em)
);
CREATE UNIQUE INDEX uq_lote_recebimentos_lote ON lote_recebimentos (lote_id) WHERE deleted_at IS NULL;
CREATE INDEX idx_lote_recebimentos_sync ON lote_recebimentos (updated_at, id);
CREATE TRIGGER tr_lote_recebimentos_sync_touch BEFORE INSERT OR UPDATE ON lote_recebimentos
    FOR EACH ROW EXECUTE FUNCTION sync_touch();

-- ----------------------------------------------------------------------------
-- Vacinas do incubatorio e do campo (D105), agora sincronizadas.
-- ----------------------------------------------------------------------------
ALTER TABLE vacinacoes
    ADD COLUMN local          VARCHAR(12) NOT NULL DEFAULT 'campo' CHECK (local IN ('incubatorio', 'campo')),
    ADD COLUMN lote_origem_id UUID REFERENCES lote_origens(id) ON DELETE SET NULL,
    ADD COLUMN dose           VARCHAR(60),
    ADD COLUMN fabricante     VARCHAR(120),
    ADD COLUMN tipo_produto   VARCHAR(12) NOT NULL DEFAULT 'vacina' CHECK (tipo_produto IN ('vacina', 'probiotico', 'outro')),
    ADD COLUMN updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    ADD COLUMN deleted_at     TIMESTAMPTZ,
    ADD COLUMN op_id          UUID UNIQUE;
CREATE INDEX idx_vacinacoes_sync ON vacinacoes (updated_at, id);
CREATE TRIGGER tr_vacinacoes_sync_touch BEFORE INSERT OR UPDATE ON vacinacoes
    FOR EACH ROW EXECUTE FUNCTION sync_touch();

-- ----------------------------------------------------------------------------
-- GTA como registro (D106, D107): entrada de pintos ou saida para abate. O
-- Granjex nunca emite GTA; registra a guia emitida pelo orgao estadual.
-- ----------------------------------------------------------------------------
ALTER TABLE gtas RENAME COLUMN origem TO procedencia_nome;
ALTER TABLE gtas RENAME COLUMN destino TO destino_nome;
ALTER TABLE gtas RENAME COLUMN emitido_por TO registrado_por;
ALTER TABLE gtas ALTER COLUMN data_abate DROP NOT NULL;
ALTER TABLE gtas
    ADD COLUMN direcao                            VARCHAR(10) NOT NULL DEFAULT 'saida' CHECK (direcao IN ('entrada', 'saida')),
    ADD COLUMN status                             VARCHAR(40),
    ADD COLUMN emissor_nome                       VARCHAR(200),
    ADD COLUMN validade                           DATE,
    ADD COLUMN municipio_emissao                  VARCHAR(100),
    ADD COLUMN meio_transporte                    VARCHAR(40),
    ADD COLUMN placa                              VARCHAR(10),
    ADD COLUMN lacre                              VARCHAR(40),
    ADD COLUMN procedencia_documento              VARCHAR(18),
    ADD COLUMN procedencia_estabelecimento        VARCHAR(200),
    ADD COLUMN procedencia_propriedade            VARCHAR(40),
    ADD COLUMN procedencia_codigo_estabelecimento VARCHAR(40),
    ADD COLUMN procedencia_nucleo_mapa            VARCHAR(40),
    ADD COLUMN procedencia_uf                     CHAR(2),
    ADD COLUMN destino_documento                  VARCHAR(18),
    ADD COLUMN destino_estabelecimento            VARCHAR(200),
    ADD COLUMN destino_uf                         CHAR(2),
    ADD COLUMN categoria                          VARCHAR(100),
    ADD COLUMN machos                             INTEGER CHECK (machos >= 0),
    ADD COLUMN femeas                             INTEGER CHECK (femeas >= 0),
    ADD COLUMN vacinacoes                         JSONB NOT NULL DEFAULT '[]'::jsonb,
    ADD COLUMN observacoes                        TEXT,
    ADD COLUMN codigo_autenticidade               VARCHAR(80),
    ADD COLUMN midia_id                           UUID REFERENCES midias(id) ON DELETE SET NULL,
    ADD COLUMN updated_at                         TIMESTAMPTZ NOT NULL DEFAULT now(),
    ADD COLUMN deleted_at                         TIMESTAMPTZ,
    ADD COLUMN op_id                              UUID UNIQUE;
ALTER TABLE gtas ADD CONSTRAINT ck_gta_abate_direcao
    CHECK ((direcao = 'saida' AND data_abate IS NOT NULL) OR (direcao = 'entrada' AND data_abate IS NULL));
ALTER TABLE gtas ADD CONSTRAINT ck_gta_validade CHECK (validade IS NULL OR validade >= data_emissao);
ALTER TABLE gtas ADD CONSTRAINT ck_gta_sexos
    CHECK (machos IS NULL OR femeas IS NULL OR quantidade = machos + femeas);
CREATE INDEX idx_gtas_sync ON gtas (updated_at, id);
CREATE TRIGGER tr_gtas_sync_touch BEFORE INSERT OR UPDATE ON gtas
    FOR EACH ROW EXECUTE FUNCTION sync_touch();

-- Linha do tempo: vacinacao excluida (tombstone do sync) nao aparece.
CREATE OR REPLACE VIEW lote_eventos AS
SELECT l.id AS lote_id, (l.data_alojamento::timestamp AT TIME ZONE 'UTC') AS ocorrido_em, 'alojamento'::text AS tipo,
       ('Alojamento de ' || replace(to_char(l.quantidade, 'FM999,999,990'), ',', '.') || ' aves')::text AS titulo,
       NULL::text AS detalhe, l.id AS ref_id
  FROM lotes l
UNION ALL
SELECT v.lote_id, (v.data::timestamp AT TIME ZONE 'UTC'), 'vacina', 'Vacina: ' || v.vacina, v.observacao, v.id
  FROM vacinacoes v WHERE v.deleted_at IS NULL
UNION ALL
SELECT m.lote_id, (m.data_inicio::timestamp AT TIME ZONE 'UTC'), 'medicacao', 'Medicação: ' || m.medicamento, m.dosagem, m.id
  FROM medicamentos m
UNION ALL
SELECT t.lote_id, e.executada_em, 'tarefa', 'Tarefa concluída: ' || t.titulo, e.observacao, e.id
  FROM tarefa_execucoes e JOIN tarefas t ON t.id = e.tarefa_id
 WHERE t.lote_id IS NOT NULL AND t.deleted_at IS NULL
UNION ALL
SELECT ms.lote_id, ms.created_at, 'visita',
       CASE WHEN ms.tipo = 'visita' THEN 'Visita técnica' ELSE 'Solicitação do técnico' END, ms.conteudo, ms.id
  FROM mensagens ms WHERE ms.tipo IN ('visita', 'solicitacao')
UNION ALL
SELECT a.lote_id, a.primeira_ocorrencia, 'alerta', 'Alerta: ' || replace(a.tipo, '_', ' '), a.mensagem, a.id
  FROM alertas a
UNION ALL
SELECT p.lote_id, (p.data::timestamp AT TIME ZONE 'UTC'), 'pesagem',
       'Pesagem: peso médio ' || replace(to_char(round(p.peso_medio_g), 'FM999,999,990'), ',', '.') || ' g', NULL, p.id
  FROM pesagens p WHERE p.deleted_at IS NULL;
