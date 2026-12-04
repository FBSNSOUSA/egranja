-- P2-D: WhatsApp (D43, WA-001...011). Deep link continua o padrao; Cloud API
-- desligada ate configurar a WABA.

-- Destinatarios: numero canonico E.164 (so digitos), consentimento do
-- titular, opt-out e soft delete (WA-004, WA-008, WA-011).
ALTER TABLE whatsapp_recipients
    ADD COLUMN wa_id                VARCHAR(20),
    ADD COLUMN usuario_id           UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    ADD COLUMN criado_por           UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    ADD COLUMN consentimento_em     TIMESTAMPTZ,
    ADD COLUMN consentimento_origem VARCHAR(20)
        CHECK (consentimento_origem IN ('template_optin', 'inbound', 'app_titular')),
    ADD COLUMN opt_out_em           TIMESTAMPTZ,
    ADD COLUMN last_inbound_at      TIMESTAMPTZ,
    ADD COLUMN nao_entregavel_em    TIMESTAMPTZ,
    ADD COLUMN deleted_at           TIMESTAMPTZ;
ALTER TABLE whatsapp_recipients DROP CONSTRAINT IF EXISTS whatsapp_recipients_lote_id_numero_key;
CREATE UNIQUE INDEX uq_wa_recipient_lote_numero ON whatsapp_recipients (lote_id, numero) WHERE deleted_at IS NULL;
CREATE INDEX idx_wa_recipient_numero ON whatsapp_recipients (numero) WHERE deleted_at IS NULL;

-- Historico de compartilhamentos pelo deep link (WA-001: 'compartilhado'
-- so depois de o app abrir o WhatsApp). O numero fica desnormalizado.
ALTER TABLE whatsapp_send_histories
    ADD COLUMN lote_id    UUID REFERENCES lotes(id) ON DELETE CASCADE,
    ADD COLUMN usuario_id UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    ADD COLUMN numero     VARCHAR(20);
ALTER TABLE whatsapp_send_histories DROP CONSTRAINT IF EXISTS whatsapp_send_histories_status_check;
ALTER TABLE whatsapp_send_histories ADD CONSTRAINT whatsapp_send_histories_status_check
    CHECK (status IN ('compartilhado', 'enviado', 'falha'));
CREATE INDEX idx_wsh_lote ON whatsapp_send_histories (lote_id, created_at DESC) WHERE lote_id IS NOT NULL;

-- Outbox da Cloud API: idempotente, com retry e maquina de estados.
CREATE TABLE whatsapp_outbox (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    idempotency_key  VARCHAR(200) NOT NULL UNIQUE,
    recipient_id     UUID NOT NULL REFERENCES whatsapp_recipients(id) ON DELETE CASCADE,
    lote_id          UUID REFERENCES lotes(id) ON DELETE CASCADE,
    usuario_id       UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    numero           VARCHAR(20) NOT NULL,
    tipo             VARCHAR(20) NOT NULL CHECK (tipo IN ('template', 'text', 'document')),
    tipo_envio       VARCHAR(30) NOT NULL,
    template_name    VARCHAR(100),
    template_lang    VARCHAR(10),
    params           JSONB NOT NULL DEFAULT '{}',
    texto            TEXT,
    media_id         VARCHAR(100),
    status           VARCHAR(20) NOT NULL DEFAULT 'queued'
        CHECK (status IN ('queued', 'retry', 'sent_api', 'delivered', 'read', 'failed', 'cancelled')),
    wamid            VARCHAR(128) UNIQUE,
    attempts         INTEGER NOT NULL DEFAULT 0,
    next_attempt_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    last_error_code  INTEGER,
    last_error_title TEXT,
    pricing_category VARCHAR(30),
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_wa_outbox_pendentes ON whatsapp_outbox (next_attempt_at) WHERE status IN ('queued', 'retry');
CREATE INDEX idx_wa_outbox_lote ON whatsapp_outbox (lote_id, created_at DESC);
CREATE TRIGGER tr_whatsapp_outbox_updated_at BEFORE UPDATE ON whatsapp_outbox
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- Eventos do webhook gravados crus (idempotencia por sha256 do corpo).
CREATE TABLE whatsapp_webhook_events (
    id           VARCHAR(64) PRIMARY KEY,
    received_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    payload      JSONB NOT NULL,
    processed_at TIMESTAMPTZ,
    error        TEXT
);
CREATE INDEX idx_wa_webhook_pendentes ON whatsapp_webhook_events (received_at) WHERE processed_at IS NULL;

-- Mensagens recebidas ja tratadas (dedupe por message.id; sem o texto).
CREATE TABLE whatsapp_inbound_messages (
    message_id  VARCHAR(128) PRIMARY KEY,
    numero      VARCHAR(20) NOT NULL,
    tipo        VARCHAR(20) NOT NULL,
    acao        VARCHAR(20),
    received_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
