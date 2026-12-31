-- ============================================================================
-- Granjex - 001130: assistencia tecnica (Onda C1; D126 a D133)
-- ============================================================================
-- Adequa a visita do tecnico e o fechamento a Ficha de Acompanhamento do Lote
-- da integradora (PLAN_AGR_9014, pagina 4):
--   visitas_tecnicas      visita sincronizada: data/hora, idade gravada,
--                         retirada de racao e visto digital do tecnico (D126)
--   visita_avaliacoes     resultado por item do catalogo (D127)
--   visita_midias         fotos da visita e de cada item (D127)
--   mensagens.visita_id   card da visita no chat (D128)
--   orientacoes_tecnicas  orientacoes por data, tarefa gerada e ciencia (D130)
--   pragas                tipo cascudinho com contagem (D131)
--   lote_dossies          estado da ficha: rascunho, pronto, entregue (D132)
--   lote_ciencias         ciencia digital do fechamento com hash (D133)
--   midias                contextos 'visita' e 'fechamento'
--   lote_eventos          a visita vem de visitas_tecnicas (D128)
-- ============================================================================

CREATE TABLE visitas_tecnicas (
    id                 UUID PRIMARY KEY,
    lote_id            UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    tecnico_id         UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    modelo             VARCHAR(40) NOT NULL DEFAULT 'PLAN_AGR_9014_r12',
    realizada_em       TIMESTAMPTZ NOT NULL,
    idade_dias         INTEGER NOT NULL CHECK (idade_dias >= 0),
    observacoes        TEXT,
    retirada_racao_em  TIMESTAMPTZ,
    visto_em           TIMESTAMPTZ,
    visto_por          UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at         TIMESTAMPTZ,
    op_id              UUID UNIQUE,
    CONSTRAINT ck_visita_visto CHECK ((visto_em IS NULL) = (visto_por IS NULL))
);
CREATE INDEX idx_visitas_tecnicas_lote ON visitas_tecnicas (lote_id, realizada_em) WHERE deleted_at IS NULL;
CREATE INDEX idx_visitas_tecnicas_sync ON visitas_tecnicas (updated_at, id);
CREATE TRIGGER tr_visitas_tecnicas_sync_touch BEFORE INSERT OR UPDATE ON visitas_tecnicas
    FOR EACH ROW EXECUTE FUNCTION sync_touch();

CREATE TABLE visita_avaliacoes (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    visita_id   UUID NOT NULL REFERENCES visitas_tecnicas(id) ON DELETE CASCADE,
    item_codigo VARCHAR(40) NOT NULL,
    resultado   VARCHAR(14) NOT NULL CHECK (resultado IN ('ok', 'atencao', 'nao_conforme', 'na')),
    observacao  TEXT,
    UNIQUE (visita_id, item_codigo)
);

-- Fotos da visita: item_codigo nulo = foto geral da visita.
CREATE TABLE visita_midias (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    visita_id   UUID NOT NULL REFERENCES visitas_tecnicas(id) ON DELETE CASCADE,
    item_codigo VARCHAR(40),
    midia_id    UUID NOT NULL REFERENCES midias(id) ON DELETE CASCADE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (visita_id, midia_id)
);
CREATE INDEX idx_visita_midias_visita ON visita_midias (visita_id);

ALTER TABLE mensagens ADD COLUMN visita_id UUID REFERENCES visitas_tecnicas(id) ON DELETE SET NULL;
CREATE INDEX idx_mensagens_visita ON mensagens (visita_id) WHERE visita_id IS NOT NULL;

CREATE TABLE orientacoes_tecnicas (
    id           UUID PRIMARY KEY,
    lote_id      UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    visita_id    UUID REFERENCES visitas_tecnicas(id) ON DELETE SET NULL,
    data         DATE NOT NULL,
    texto        TEXT NOT NULL CHECK (length(btrim(texto)) > 0),
    autor_id     UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    tarefa_id    UUID REFERENCES tarefas(id) ON DELETE SET NULL,
    prazo_tarefa DATE,
    ciente_em    TIMESTAMPTZ,
    ciente_por   UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at   TIMESTAMPTZ,
    op_id        UUID UNIQUE
);
CREATE INDEX idx_orientacoes_lote ON orientacoes_tecnicas (lote_id, data) WHERE deleted_at IS NULL;
CREATE INDEX idx_orientacoes_sync ON orientacoes_tecnicas (updated_at, id);
CREATE TRIGGER tr_orientacoes_sync_touch BEFORE INSERT OR UPDATE ON orientacoes_tecnicas
    FOR EACH ROW EXECUTE FUNCTION sync_touch();

-- ----------------------------------------------------------------------------
-- Pragas (D131): armadilha de cascudinho com contagem de insetos.
-- ----------------------------------------------------------------------------
ALTER TABLE pontos_controle_pragas DROP CONSTRAINT IF EXISTS pontos_controle_pragas_tipo_check;
ALTER TABLE pontos_controle_pragas ADD CONSTRAINT pontos_controle_pragas_tipo_check
    CHECK (tipo IN ('isca', 'armadilha', 'cascudinho'));
ALTER TABLE inspecoes_pragas ADD COLUMN contagem INTEGER CHECK (contagem >= 0);

-- ----------------------------------------------------------------------------
-- Fechamento (D132, D133): estado da ficha e ciencia digital.
-- ----------------------------------------------------------------------------
CREATE TABLE lote_dossies (
    lote_id              UUID PRIMARY KEY REFERENCES lotes(id) ON DELETE CASCADE,
    estado               VARCHAR(10) NOT NULL DEFAULT 'rascunho' CHECK (estado IN ('rascunho', 'pronto', 'entregue')),
    hash_documento       CHAR(64),
    pronto_em            TIMESTAMPTZ,
    pronto_por           UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    entregue_em          TIMESTAMPTZ,
    entregue_por         UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    comprovante_midia_id UUID REFERENCES midias(id) ON DELETE SET NULL,
    comprovante_em       TIMESTAMPTZ,
    created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at           TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE lote_ciencias (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id        UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    papel          VARCHAR(12) NOT NULL CHECK (papel IN ('tecnico', 'parceiro', 'veterinario')),
    usuario_id     UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    nome           VARCHAR(200) NOT NULL,
    crmv           VARCHAR(30),
    ciente_em      TIMESTAMPTZ NOT NULL DEFAULT now(),
    hash_documento CHAR(64) NOT NULL,
    registrado_por UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (lote_id, papel),
    CONSTRAINT ck_ciencia_veterinario CHECK (papel <> 'veterinario' OR crmv IS NOT NULL)
);

-- ----------------------------------------------------------------------------
-- Midias: fotos da visita e o comprovante do papel assinado (do lote).
-- ----------------------------------------------------------------------------
ALTER TABLE midias DROP CONSTRAINT IF EXISTS ck_midias_contexto;
ALTER TABLE midias ADD CONSTRAINT ck_midias_contexto
    CHECK (contexto IN ('chat', 'mortalidade', 'checklist', 'ia_campo', 'documento', 'visita', 'fechamento',
                        'granja', 'biosseguranca', 'perfil'));
ALTER TABLE midias DROP CONSTRAINT IF EXISTS ck_midias_alvo;
ALTER TABLE midias ADD CONSTRAINT ck_midias_alvo CHECK (
    (contexto = 'perfil' AND lote_id IS NULL AND granja_id IS NULL)
    OR (contexto IN ('granja', 'biosseguranca') AND granja_id IS NOT NULL AND lote_id IS NULL)
    OR (contexto IN ('chat', 'mortalidade', 'checklist', 'ia_campo', 'documento', 'visita', 'fechamento')
        AND lote_id IS NOT NULL AND granja_id IS NULL)
);

-- ----------------------------------------------------------------------------
-- Linha do tempo (D128): a visita vem de visitas_tecnicas; a solicitacao
-- continua no chat. Medicamento excluido (sync, D121) nao aparece.
-- ----------------------------------------------------------------------------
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
  FROM medicamentos m WHERE m.deleted_at IS NULL
UNION ALL
SELECT t.lote_id, e.executada_em, 'tarefa', 'Tarefa concluída: ' || t.titulo, e.observacao, e.id
  FROM tarefa_execucoes e JOIN tarefas t ON t.id = e.tarefa_id
 WHERE t.lote_id IS NOT NULL AND t.deleted_at IS NULL
UNION ALL
SELECT vt.lote_id, vt.realizada_em, 'visita',
       ('Visita técnica (' || vt.idade_dias || CASE WHEN vt.idade_dias = 1 THEN ' dia)' ELSE ' dias)' END)
         || COALESCE((SELECT ' · ' || count(*)
                             || CASE WHEN count(*) = 1 THEN ' não conforme' ELSE ' não conformes' END
                        FROM visita_avaliacoes va
                       WHERE va.visita_id = vt.id AND va.resultado = 'nao_conforme'
                      HAVING count(*) > 0), ''),
       vt.observacoes, vt.id
  FROM visitas_tecnicas vt WHERE vt.deleted_at IS NULL
UNION ALL
SELECT ms.lote_id, ms.created_at, 'visita', 'Solicitação do técnico', ms.conteudo, ms.id
  FROM mensagens ms WHERE ms.tipo = 'solicitacao'
UNION ALL
SELECT a.lote_id, a.primeira_ocorrencia, 'alerta', 'Alerta: ' || replace(a.tipo, '_', ' '), a.mensagem, a.id
  FROM alertas a
UNION ALL
SELECT p.lote_id, (p.data::timestamp AT TIME ZONE 'UTC'), 'pesagem',
       'Pesagem: peso médio ' || replace(to_char(round(p.peso_medio_g), 'FM999,999,990'), ',', '.') || ' g', NULL, p.id
  FROM pesagens p WHERE p.deleted_at IS NULL;
