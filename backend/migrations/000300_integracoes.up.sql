-- ============================================================================
-- eGranja - 000300: integracoes de infraestrutura (P2-C)
--   INT-001/SEC-016  midias no storage S3, com dono e lote (authz por objeto)
--   D42/INT-002      central de notificacoes, preferencias e assinatura ntfy
--   D45/IOT-010      gateways IoT (API key + MQTT), sensores e status
--   IOT-005          alertas de sensor com estado (histerese/debounce)
--   IOT-007/018 D45  leituras particionadas por mes, sem duplicata, e
--                    agregados horarios permanentes
--   MET-004/INT-013  alertas de clima gravados (dedupe por granja/tipo/dia)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- MIDIAS (bucket privado; a chave nunca e exposta como URL publica)
-- ----------------------------------------------------------------------------
CREATE TABLE midias (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    usuario_id    UUID NOT NULL REFERENCES usuarios(id) ON DELETE RESTRICT,
    lote_id       UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    contexto      VARCHAR(20) NOT NULL
        CHECK (contexto IN ('chat', 'mortalidade', 'checklist', 'ia_campo')),
    object_key    TEXT NOT NULL UNIQUE,
    content_type  VARCHAR(100) NOT NULL,
    tamanho       BIGINT NOT NULL DEFAULT 0 CHECK (tamanho >= 0),
    status        VARCHAR(12) NOT NULL DEFAULT 'pendente'
        CHECK (status IN ('pendente', 'ativo')),
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    confirmado_em TIMESTAMPTZ
);
CREATE INDEX idx_midias_lote ON midias (lote_id, created_at DESC);
CREATE INDEX idx_midias_pendentes ON midias (created_at) WHERE status = 'pendente';

-- Chat: a mensagem referencia a midia do proprio storage (IOT-016), nunca uma URL externa.
ALTER TABLE mensagens ADD COLUMN midia_id UUID REFERENCES midias(id) ON DELETE SET NULL;

-- ----------------------------------------------------------------------------
-- NOTIFICACOES (D42): in-app sempre; push (ntfy) e e-mail conforme preferencias
-- ----------------------------------------------------------------------------
CREATE TABLE notificacoes (
    id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    usuario_id   UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    tipo         VARCHAR(40) NOT NULL,
    prioridade   VARCHAR(10) NOT NULL DEFAULT 'normal'
        CHECK (prioridade IN ('baixa', 'normal', 'alta', 'critica')),
    titulo       VARCHAR(200) NOT NULL,
    corpo        TEXT NOT NULL,
    dados        JSONB NOT NULL DEFAULT '{}',
    push_status  VARCHAR(12) NOT NULL DEFAULT 'desligado'
        CHECK (push_status IN ('desligado', 'pendente', 'enviado', 'falha')),
    email_status VARCHAR(12) NOT NULL DEFAULT 'desligado'
        CHECK (email_status IN ('desligado', 'pendente', 'enviado', 'falha')),
    lida_em      TIMESTAMPTZ,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_notificacoes_usuario ON notificacoes (usuario_id, created_at DESC);
CREATE INDEX idx_notificacoes_nao_lidas ON notificacoes (usuario_id) WHERE lida_em IS NULL;

-- Sem linha = padrao do tipo (definido no codigo, internal/notificacao).
CREATE TABLE notificacao_preferencias (
    usuario_id UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    tipo       VARCHAR(40) NOT NULL,
    push       BOOLEAN NOT NULL,
    email      BOOLEAN NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (usuario_id, tipo)
);

-- Assinatura push no ntfy em deny-all: um topico impossivel de adivinhar e um
-- usuario ntfy so-leitura por usuario do eGranja. O token nao e guardado.
CREATE TABLE ntfy_assinaturas (
    usuario_id      UUID PRIMARY KEY REFERENCES usuarios(id) ON DELETE CASCADE,
    topico          VARCHAR(64) NOT NULL UNIQUE,
    ntfy_usuario    VARCHAR(64) NOT NULL UNIQUE,
    token_expira_em TIMESTAMPTZ,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- IOT: gateways, sensores e alertas (D45)
-- ----------------------------------------------------------------------------
CREATE TABLE iot_gateways (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    galpao_id         UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    nome              VARCHAR(100) NOT NULL,
    api_key_prefixo   VARCHAR(16) NOT NULL,
    api_key_hash      VARCHAR(64) NOT NULL UNIQUE,
    mqtt_usuario      VARCHAR(64) UNIQUE,
    ativo             BOOLEAN NOT NULL DEFAULT true,
    ultimo_contato_em TIMESTAMPTZ,
    criado_por        UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (galpao_id, nome)
);
CREATE TRIGGER tr_iot_gateways_updated_at BEFORE UPDATE ON iot_gateways
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TABLE iot_sensores (
    id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    galpao_id            UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    gateway_id           UUID REFERENCES iot_gateways(id) ON DELETE SET NULL,
    tipo                 VARCHAR(30) NOT NULL
        CHECK (tipo IN ('temperatura','umidade','nh3','co2','peso','agua','racao','luminosidade')),
    intervalo_esperado_s INTEGER NOT NULL DEFAULT 300 CHECK (intervalo_esperado_s > 0),
    ultima_leitura_em    TIMESTAMPTZ,
    ultimo_valor         NUMERIC(12,3),
    bateria_pct          SMALLINT CHECK (bateria_pct BETWEEN 0 AND 100),
    status               VARCHAR(12) NOT NULL DEFAULT 'desconhecido'
        CHECK (status IN ('online', 'offline', 'desconhecido')),
    created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (galpao_id, tipo)
);
CREATE TRIGGER tr_iot_sensores_updated_at BEFORE UPDATE ON iot_sensores
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TABLE iot_alertas (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    galpao_id       UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    sensor_tipo     VARCHAR(30) NOT NULL,
    regra           VARCHAR(20) NOT NULL CHECK (regra IN ('alto', 'baixo', 'offline')),
    valor           NUMERIC(12,3),
    limite          NUMERIC(12,3),
    mensagem        TEXT NOT NULL,
    aberto_em       TIMESTAMPTZ NOT NULL DEFAULT now(),
    ultimo_aviso_em TIMESTAMPTZ,
    fechado_em      TIMESTAMPTZ
);
CREATE UNIQUE INDEX ux_iot_alerta_aberto ON iot_alertas (galpao_id, sensor_tipo, regra)
    WHERE fechado_em IS NULL;
CREATE INDEX idx_iot_alertas_galpao ON iot_alertas (galpao_id, aberto_em DESC);

-- ----------------------------------------------------------------------------
-- IOT: leituras brutas particionadas por mes (D45: 180 dias, sem TimescaleDB)
-- A chave primaria (galpao, tipo, instante) descarta duplicatas do QoS 1.
-- ----------------------------------------------------------------------------
DROP TABLE iot_readings;
CREATE TABLE iot_readings (
    id          UUID NOT NULL DEFAULT gen_random_uuid(),
    galpao_id   UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    sensor_tipo VARCHAR(30) NOT NULL
        CHECK (sensor_tipo IN ('temperatura','umidade','nh3','co2','peso','agua','racao','luminosidade')),
    valor       NUMERIC(12,3) NOT NULL,
    unidade     VARCHAR(10) NOT NULL,
    timestamp   TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (galpao_id, sensor_tipo, timestamp)
) PARTITION BY RANGE (timestamp);
CREATE TABLE iot_readings_default PARTITION OF iot_readings DEFAULT;

-- Cria as particoes mensais de [mes atual - 1, mes atual + meses_a_frente].
-- Chamada pela migration e diariamente pelo scheduler.
CREATE OR REPLACE FUNCTION iot_garantir_particoes(meses_a_frente INTEGER)
RETURNS void AS $$
DECLARE
    inicio DATE;
    nome   TEXT;
BEGIN
    FOR i IN -1..meses_a_frente LOOP
        inicio := (date_trunc('month', now() AT TIME ZONE 'UTC') + make_interval(months => i))::date;
        nome := 'iot_readings_' || to_char(inicio, 'YYYYMM');
        IF to_regclass(nome) IS NULL THEN
            EXECUTE format(
                'CREATE TABLE %I PARTITION OF iot_readings FOR VALUES FROM (%L) TO (%L)',
                nome, inicio::text || ' 00:00:00+00',
                (inicio + interval '1 month')::date::text || ' 00:00:00+00');
        END IF;
    END LOOP;
END;
$$ LANGUAGE plpgsql;

SELECT iot_garantir_particoes(2);

-- Agregados horarios permanentes (sobrevivem ao expurgo das leituras brutas).
CREATE TABLE iot_agregados_hora (
    galpao_id   UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    sensor_tipo VARCHAR(30) NOT NULL,
    hora        TIMESTAMPTZ NOT NULL,
    media       NUMERIC(12,3) NOT NULL,
    minimo      NUMERIC(12,3) NOT NULL,
    maximo      NUMERIC(12,3) NOT NULL,
    contagem    INTEGER NOT NULL,
    PRIMARY KEY (galpao_id, sensor_tipo, hora)
);

-- ----------------------------------------------------------------------------
-- CLIMA: alertas gerados pelo scheduler (um por granja, tipo e dia)
-- ----------------------------------------------------------------------------
CREATE TABLE clima_alertas (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    granja_id     UUID NOT NULL REFERENCES granjas(id) ON DELETE CASCADE,
    tipo          VARCHAR(30) NOT NULL,
    data          DATE NOT NULL,
    severidade    VARCHAR(10) NOT NULL CHECK (severidade IN ('media', 'alta')),
    mensagem      TEXT NOT NULL,
    valor         NUMERIC(8,2),
    limite        NUMERIC(8,2),
    notificado_em TIMESTAMPTZ,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (granja_id, tipo, data)
);

-- Historico de previsao por granja: quando foi atualizado pelo scheduler.
ALTER TABLE previsoes_tempo ADD COLUMN atualizado_em TIMESTAMPTZ NOT NULL DEFAULT now();
