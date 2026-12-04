DROP TABLE IF EXISTS whatsapp_inbound_messages;
DROP TABLE IF EXISTS whatsapp_webhook_events;
DROP TABLE IF EXISTS whatsapp_outbox;

DROP INDEX IF EXISTS idx_wsh_lote;
DELETE FROM whatsapp_send_histories WHERE status = 'compartilhado';
ALTER TABLE whatsapp_send_histories DROP CONSTRAINT IF EXISTS whatsapp_send_histories_status_check;
ALTER TABLE whatsapp_send_histories ADD CONSTRAINT whatsapp_send_histories_status_check
    CHECK (status IN ('enviado', 'falha'));
ALTER TABLE whatsapp_send_histories
    DROP COLUMN IF EXISTS numero,
    DROP COLUMN IF EXISTS usuario_id,
    DROP COLUMN IF EXISTS lote_id;

DELETE FROM whatsapp_recipients WHERE deleted_at IS NOT NULL;
DROP INDEX IF EXISTS idx_wa_recipient_numero;
DROP INDEX IF EXISTS uq_wa_recipient_lote_numero;
ALTER TABLE whatsapp_recipients ADD CONSTRAINT whatsapp_recipients_lote_id_numero_key UNIQUE (lote_id, numero);
ALTER TABLE whatsapp_recipients
    DROP COLUMN IF EXISTS deleted_at,
    DROP COLUMN IF EXISTS nao_entregavel_em,
    DROP COLUMN IF EXISTS last_inbound_at,
    DROP COLUMN IF EXISTS opt_out_em,
    DROP COLUMN IF EXISTS consentimento_origem,
    DROP COLUMN IF EXISTS consentimento_em,
    DROP COLUMN IF EXISTS criado_por,
    DROP COLUMN IF EXISTS usuario_id,
    DROP COLUMN IF EXISTS wa_id;
