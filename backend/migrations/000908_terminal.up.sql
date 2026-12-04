-- ============================================================================
-- eGranja - 000908: modo terminal para tablet (L7)
-- ============================================================================
-- Dispositivo = tablet fixo num galpao. A chave do dispositivo e guardada so
-- como SHA-256. O PIN e por operador e por granja, guardado como bcrypt.

CREATE TABLE terminal_dispositivos (
    id         UUID PRIMARY KEY,
    granja_id  UUID NOT NULL REFERENCES granjas(id) ON DELETE CASCADE,
    galpao_id  UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    nome       VARCHAR(80) NOT NULL,
    chave_hash CHAR(64) NOT NULL UNIQUE,
    criado_por UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    ultimo_uso TIMESTAMPTZ,
    revogado_em TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_terminal_disp_galpao ON terminal_dispositivos (galpao_id);

CREATE TABLE terminal_pins (
    granja_id     UUID NOT NULL REFERENCES granjas(id) ON DELETE CASCADE,
    usuario_id    UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    pin_hash      VARCHAR(100) NOT NULL,
    falhas        INTEGER NOT NULL DEFAULT 0,
    bloqueado_ate TIMESTAMPTZ,
    updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (granja_id, usuario_id)
);
