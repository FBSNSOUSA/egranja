-- ============================================================================
-- eGranja - 000903: tarefas da equipe e linha do tempo do lote (L3)
-- ============================================================================
CREATE TABLE tarefas (
    id                    UUID PRIMARY KEY,
    granja_id             UUID NOT NULL REFERENCES granjas(id) ON DELETE CASCADE,
    galpao_id             UUID REFERENCES galpaos(id) ON DELETE CASCADE,
    lote_id               UUID REFERENCES lotes(id) ON DELETE CASCADE,
    titulo                VARCHAR(160) NOT NULL,
    descricao             TEXT,
    responsavel_id        UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    prazo                 TIMESTAMPTZ,
    -- Recorrencia RRULE simples: FREQ=DAILY|WEEKLY|MONTHLY[;INTERVAL=n]
    recorrencia           VARCHAR(60),
    critica               BOOLEAN NOT NULL DEFAULT FALSE,
    status                VARCHAR(12) NOT NULL DEFAULT 'pendente' CHECK (status IN ('pendente', 'concluida', 'cancelada')),
    concluida_em          TIMESTAMPTZ,
    concluida_por         UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    evidencia_midia_id    UUID REFERENCES midias(id) ON DELETE SET NULL,
    atraso_notificado_em  TIMESTAMPTZ,
    criada_por            UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at            TIMESTAMPTZ,
    op_id                 UUID UNIQUE
);
CREATE INDEX idx_tarefas_granja ON tarefas (granja_id, status, prazo);
CREATE INDEX idx_tarefas_lote ON tarefas (lote_id) WHERE lote_id IS NOT NULL;
CREATE INDEX idx_tarefas_sync ON tarefas (updated_at, id);
CREATE TRIGGER tr_tarefas_sync_touch BEFORE INSERT OR UPDATE ON tarefas
    FOR EACH ROW EXECUTE FUNCTION sync_touch();

CREATE TABLE tarefa_execucoes (
    id           UUID PRIMARY KEY,
    tarefa_id    UUID NOT NULL REFERENCES tarefas(id) ON DELETE CASCADE,
    executada_em TIMESTAMPTZ NOT NULL DEFAULT now(),
    executada_por UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    observacao   TEXT,
    midia_id     UUID REFERENCES midias(id) ON DELETE SET NULL,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_tarefa_execucoes ON tarefa_execucoes (tarefa_id, executada_em DESC);

-- Linha do tempo do lote: consulta unificada (alojamento, vacina, medicacao,
-- tarefa, visita, alerta e pesagem).
CREATE VIEW lote_eventos AS
SELECT l.id AS lote_id, (l.data_alojamento::timestamp AT TIME ZONE 'UTC') AS ocorrido_em, 'alojamento'::text AS tipo,
       ('Alojamento de ' || l.quantidade || ' aves')::text AS titulo, NULL::text AS detalhe, l.id AS ref_id
  FROM lotes l
UNION ALL
SELECT v.lote_id, (v.data::timestamp AT TIME ZONE 'UTC'), 'vacina', 'Vacina: ' || v.vacina, v.observacao, v.id
  FROM vacinacoes v
UNION ALL
SELECT m.lote_id, (m.data_inicio::timestamp AT TIME ZONE 'UTC'), 'medicacao', 'Medicacao: ' || m.medicamento, m.dosagem, m.id
  FROM medicamentos m
UNION ALL
SELECT t.lote_id, e.executada_em, 'tarefa', 'Tarefa concluida: ' || t.titulo, e.observacao, e.id
  FROM tarefa_execucoes e JOIN tarefas t ON t.id = e.tarefa_id
 WHERE t.lote_id IS NOT NULL AND t.deleted_at IS NULL
UNION ALL
SELECT ms.lote_id, ms.created_at, 'visita',
       CASE WHEN ms.tipo = 'visita' THEN 'Visita tecnica' ELSE 'Solicitacao do tecnico' END, ms.conteudo, ms.id
  FROM mensagens ms WHERE ms.tipo IN ('visita', 'solicitacao')
UNION ALL
SELECT a.lote_id, a.primeira_ocorrencia, 'alerta', 'Alerta: ' || a.tipo, a.mensagem, a.id
  FROM alertas a
UNION ALL
SELECT p.lote_id, (p.data::timestamp AT TIME ZONE 'UTC'), 'pesagem',
       'Pesagem: peso medio ' || round(p.peso_medio_g) || ' g', NULL, p.id
  FROM pesagens p WHERE p.deleted_at IS NULL;
