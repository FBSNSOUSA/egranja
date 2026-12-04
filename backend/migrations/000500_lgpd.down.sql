DROP INDEX IF EXISTS idx_mensagens_midia_created;
DROP INDEX IF EXISTS idx_visitantes_entrada;
DROP TABLE IF EXISTS lgpd_solicitacoes;
DROP TABLE IF EXISTS consentimento_eventos;
DROP TABLE IF EXISTS consentimentos;
ALTER TABLE usuarios
    DROP COLUMN IF EXISTS anonimizado_em,
    DROP COLUMN IF EXISTS termos_aceitos_em,
    DROP COLUMN IF EXISTS termos_versao;
