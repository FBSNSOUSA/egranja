-- Reverte 001100 (alojamento integrado). Registros de GTA de entrada e
-- vacinacoes excluidas pelo sync nao cabem no formato antigo e sao apagados.

CREATE OR REPLACE VIEW lote_eventos AS
SELECT l.id AS lote_id, (l.data_alojamento::timestamp AT TIME ZONE 'UTC') AS ocorrido_em, 'alojamento'::text AS tipo,
       ('Alojamento de ' || replace(to_char(l.quantidade, 'FM999,999,990'), ',', '.') || ' aves')::text AS titulo,
       NULL::text AS detalhe, l.id AS ref_id
  FROM lotes l
UNION ALL
SELECT v.lote_id, (v.data::timestamp AT TIME ZONE 'UTC'), 'vacina', 'Vacina: ' || v.vacina, v.observacao, v.id
  FROM vacinacoes v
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

DELETE FROM gtas WHERE direcao = 'entrada' OR deleted_at IS NOT NULL;
DROP TRIGGER IF EXISTS tr_gtas_sync_touch ON gtas;
DROP INDEX IF EXISTS idx_gtas_sync;
ALTER TABLE gtas DROP CONSTRAINT IF EXISTS ck_gta_sexos;
ALTER TABLE gtas DROP CONSTRAINT IF EXISTS ck_gta_validade;
ALTER TABLE gtas DROP CONSTRAINT IF EXISTS ck_gta_abate_direcao;
ALTER TABLE gtas
    DROP COLUMN op_id,
    DROP COLUMN deleted_at,
    DROP COLUMN updated_at,
    DROP COLUMN midia_id,
    DROP COLUMN codigo_autenticidade,
    DROP COLUMN observacoes,
    DROP COLUMN vacinacoes,
    DROP COLUMN femeas,
    DROP COLUMN machos,
    DROP COLUMN categoria,
    DROP COLUMN destino_uf,
    DROP COLUMN destino_estabelecimento,
    DROP COLUMN destino_documento,
    DROP COLUMN procedencia_uf,
    DROP COLUMN procedencia_nucleo_mapa,
    DROP COLUMN procedencia_codigo_estabelecimento,
    DROP COLUMN procedencia_propriedade,
    DROP COLUMN procedencia_estabelecimento,
    DROP COLUMN procedencia_documento,
    DROP COLUMN lacre,
    DROP COLUMN placa,
    DROP COLUMN meio_transporte,
    DROP COLUMN municipio_emissao,
    DROP COLUMN validade,
    DROP COLUMN emissor_nome,
    DROP COLUMN status,
    DROP COLUMN direcao;
ALTER TABLE gtas ALTER COLUMN data_abate SET NOT NULL;
ALTER TABLE gtas RENAME COLUMN registrado_por TO emitido_por;
ALTER TABLE gtas RENAME COLUMN destino_nome TO destino;
ALTER TABLE gtas RENAME COLUMN procedencia_nome TO origem;

DELETE FROM vacinacoes WHERE deleted_at IS NOT NULL;
DROP TRIGGER IF EXISTS tr_vacinacoes_sync_touch ON vacinacoes;
DROP INDEX IF EXISTS idx_vacinacoes_sync;
ALTER TABLE vacinacoes
    DROP COLUMN op_id,
    DROP COLUMN deleted_at,
    DROP COLUMN updated_at,
    DROP COLUMN tipo_produto,
    DROP COLUMN fabricante,
    DROP COLUMN dose,
    DROP COLUMN lote_origem_id,
    DROP COLUMN local;

DROP TABLE IF EXISTS lote_recebimentos;
DROP TABLE IF EXISTS lote_origens;

ALTER TABLE lotes
    DROP COLUMN cama_ciclo,
    DROP COLUMN tecnico_id,
    DROP COLUMN codigo_integradora;

ALTER TABLE galpaos DROP COLUMN numero_aviario;

ALTER TABLE granjas
    DROP COLUMN codigo_estabelecimento_oesa,
    DROP COLUMN codigo_parceiro,
    DROP COLUMN integradora_nome,
    DROP COLUMN telefone;
