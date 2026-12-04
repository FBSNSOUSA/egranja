ALTER TABLE previsoes_tempo DROP COLUMN IF EXISTS atualizado_em;
DROP TABLE IF EXISTS clima_alertas;
DROP TABLE IF EXISTS iot_agregados_hora;
DROP FUNCTION IF EXISTS iot_garantir_particoes(INTEGER);
DROP TABLE IF EXISTS iot_readings;
CREATE TABLE iot_readings (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    galpao_id   UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    sensor_tipo VARCHAR(30) NOT NULL
        CHECK (sensor_tipo IN ('temperatura','umidade','nh3','co2','peso','agua','racao','luminosidade')),
    valor       NUMERIC(12,3) NOT NULL,
    unidade     VARCHAR(10) NOT NULL,
    timestamp   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_iot_galpao_tipo ON iot_readings (galpao_id, sensor_tipo, timestamp DESC);
DROP TABLE IF EXISTS iot_alertas;
DROP TABLE IF EXISTS iot_sensores;
DROP TABLE IF EXISTS iot_gateways;
DROP TABLE IF EXISTS ntfy_assinaturas;
DROP TABLE IF EXISTS notificacao_preferencias;
DROP TABLE IF EXISTS notificacoes;
ALTER TABLE mensagens DROP COLUMN IF EXISTS midia_id;
DROP TABLE IF EXISTS midias;
