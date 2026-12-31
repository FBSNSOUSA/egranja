-- Plural correto no titulo da visita na linha do tempo ("1 nao conforme" /
-- "2 nao conformes"), em vez de "nao conforme(s)". Recria a view de 001130.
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
