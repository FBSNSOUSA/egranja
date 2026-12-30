-- Reverte 001130 (assistencia tecnica). Visitas, orientacoes, ciencias e o
-- estado da ficha sao apagados; armadilhas de cascudinho tambem.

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

DELETE FROM midias WHERE contexto IN ('visita', 'fechamento');
ALTER TABLE midias DROP CONSTRAINT IF EXISTS ck_midias_contexto;
ALTER TABLE midias ADD CONSTRAINT ck_midias_contexto
    CHECK (contexto IN ('chat', 'mortalidade', 'checklist', 'ia_campo', 'documento', 'granja', 'biosseguranca', 'perfil'));
ALTER TABLE midias DROP CONSTRAINT IF EXISTS ck_midias_alvo;
ALTER TABLE midias ADD CONSTRAINT ck_midias_alvo CHECK (
    (contexto = 'perfil' AND lote_id IS NULL AND granja_id IS NULL)
    OR (contexto IN ('granja', 'biosseguranca') AND granja_id IS NOT NULL AND lote_id IS NULL)
    OR (contexto IN ('chat', 'mortalidade', 'checklist', 'ia_campo', 'documento') AND lote_id IS NOT NULL AND granja_id IS NULL)
);

DROP TABLE IF EXISTS lote_ciencias;
DROP TABLE IF EXISTS lote_dossies;

ALTER TABLE inspecoes_pragas DROP COLUMN IF EXISTS contagem;
DELETE FROM pontos_controle_pragas WHERE tipo = 'cascudinho';
ALTER TABLE pontos_controle_pragas DROP CONSTRAINT IF EXISTS pontos_controle_pragas_tipo_check;
ALTER TABLE pontos_controle_pragas ADD CONSTRAINT pontos_controle_pragas_tipo_check CHECK (tipo IN ('isca', 'armadilha'));

DROP TABLE IF EXISTS orientacoes_tecnicas;
DROP INDEX IF EXISTS idx_mensagens_visita;
ALTER TABLE mensagens DROP COLUMN IF EXISTS visita_id;
DROP TABLE IF EXISTS visita_midias;
DROP TABLE IF EXISTS visita_avaliacoes;
DROP TABLE IF EXISTS visitas_tecnicas;
