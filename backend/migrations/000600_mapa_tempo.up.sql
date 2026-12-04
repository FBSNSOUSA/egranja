-- P3-A (D50): alertas de aproximacao do mapa de tempo (chuva no raio da
-- granja e calor nas proximas horas). Sem dado pessoal: so granja e clima.
CREATE TABLE clima_alertas_aproximacao (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    granja_id       uuid NOT NULL REFERENCES granjas(id) ON DELETE CASCADE,
    tipo            varchar(20) NOT NULL CHECK (tipo IN ('chuva', 'calor')),
    severidade      varchar(10) NOT NULL CHECK (severidade IN ('media', 'alta')),
    -- granja + tipo + janela: o mesmo evento atualiza a linha e nao repete o push.
    dedup_key       varchar(160) NOT NULL UNIQUE,
    mensagem        text NOT NULL,
    distancia_km    numeric(6,1),
    direcao_graus   integer,
    eta_min         integer,
    intensidade     numeric(6,1),
    inicio_previsto timestamptz,
    expira_em       timestamptz NOT NULL,
    notificado_em   timestamptz,
    detectado_em    timestamptz NOT NULL DEFAULT now(),
    atualizado_em   timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_clima_aprox_granja_expira ON clima_alertas_aproximacao (granja_id, expira_em DESC);
