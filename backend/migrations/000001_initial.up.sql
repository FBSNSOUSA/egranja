-- ============================================================================
-- eGranja - 000001: schema inicial consolidado (PostgreSQL 16)
-- ============================================================================
-- Consolida as antigas 001_initial, 003_granja_colaboradores e as correcoes do
-- diagnostico (D70: nao ha ambiente em uso, entao o schema inicial e reescrito):
--   DB-001  usuarios com email/telefone/foto/reset_token_hash (antes so no model)
--   DB-003  nenhum usuario/credencial em migration (seed vai para cmd/seed)
--   DB-004  indices das consultas reais; remove idx_lotes_usuario redundante
--   DB-005  politica explicita de ON DELETE em todas as FKs
--   DB-006  dinheiro em numeric(14,2)
--   DB-007  timestamptz em todas as colunas de data/hora
--   DB-011  UNIQUE em previsoes_tempo e CHECKs de dominio
--   D10     papel 'admin'
-- golang-migrate executa cada arquivo numa transacao implicita do driver; por
-- isso nao ha BEGIN/COMMIT aqui.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Funcao utilitaria: updated_at automatico
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION update_updated_at_column()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- ----------------------------------------------------------------------------
-- USUARIOS
-- ----------------------------------------------------------------------------
CREATE TABLE usuarios (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    login            VARCHAR(200) NOT NULL,
    password_digest  VARCHAR(255) NOT NULL,
    nome             VARCHAR(200),
    email            VARCHAR(200),
    telefone         VARCHAR(20),
    foto_url         VARCHAR(500),
    tipo             VARCHAR(20) NOT NULL DEFAULT 'produtor'
        CHECK (tipo IN ('admin', 'produtor', 'tecnico')),
    ativo            BOOLEAN NOT NULL DEFAULT true,
    reset_token_hash VARCHAR(64),
    reset_token_exp  TIMESTAMPTZ,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX uq_usuarios_login ON usuarios (lower(login));
CREATE UNIQUE INDEX uq_usuarios_email ON usuarios (lower(email)) WHERE email IS NOT NULL AND email <> '';
CREATE TRIGGER tr_usuarios_updated_at BEFORE UPDATE ON usuarios
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- ----------------------------------------------------------------------------
-- VINCULO TECNICO-PRODUTOR (D10: criado pelo admin)
-- ----------------------------------------------------------------------------
CREATE TABLE tecnico_produtores (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tecnico_id  UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    produtor_id UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (tecnico_id, produtor_id),
    CHECK (tecnico_id <> produtor_id)
);
CREATE INDEX idx_tec_prod_produtor ON tecnico_produtores (produtor_id);

-- ----------------------------------------------------------------------------
-- GRANJAS
-- ----------------------------------------------------------------------------
CREATE TABLE granjas (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    usuario_id UUID NOT NULL REFERENCES usuarios(id) ON DELETE RESTRICT,
    nome       VARCHAR(200) NOT NULL,
    endereco   TEXT,
    cidade     VARCHAR(100),
    estado     VARCHAR(2),
    latitude   NUMERIC(10,7) CHECK (latitude BETWEEN -90 AND 90),
    longitude  NUMERIC(10,7) CHECK (longitude BETWEEN -180 AND 180),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_granjas_usuario ON granjas (usuario_id);
CREATE TRIGGER tr_granjas_updated_at BEFORE UPDATE ON granjas
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- ----------------------------------------------------------------------------
-- COLABORADORES DA GRANJA (editor | visualizador)
-- ----------------------------------------------------------------------------
CREATE TABLE granja_colaboradores (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    granja_id     UUID NOT NULL REFERENCES granjas(id) ON DELETE CASCADE,
    usuario_id    UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    permissao     VARCHAR(20) NOT NULL DEFAULT 'editor'
        CHECK (permissao IN ('editor', 'visualizador')),
    convidado_por UUID NOT NULL REFERENCES usuarios(id) ON DELETE RESTRICT,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (granja_id, usuario_id)
);
CREATE INDEX idx_granja_colab_usuario ON granja_colaboradores (usuario_id);

-- ----------------------------------------------------------------------------
-- GALPOES (toda granja tem dono; todo galpao pertence a uma granja)
-- usuario_id e o dono da granja (desnormalizado para as listagens).
-- ----------------------------------------------------------------------------
CREATE TABLE galpaos (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    usuario_id       UUID NOT NULL REFERENCES usuarios(id) ON DELETE RESTRICT,
    granja_id        UUID NOT NULL REFERENCES granjas(id) ON DELETE RESTRICT,
    nome             VARCHAR(100) NOT NULL,
    capacidade       INTEGER CHECK (capacidade > 0),
    latitude         NUMERIC(10,7) CHECK (latitude BETWEEN -90 AND 90),
    longitude        NUMERIC(10,7) CHECK (longitude BETWEEN -180 AND 180),
    orientacao_graus INTEGER CHECK (orientacao_graus >= 0 AND orientacao_graus < 360),
    comprimento_m    NUMERIC(8,2) CHECK (comprimento_m > 0),
    largura_m        NUMERIC(8,2) CHECK (largura_m > 0),
    tipo_ventilacao  VARCHAR(30)
        CHECK (tipo_ventilacao IN ('convencional','tunel','dark_house','misto')),
    lado_cortinas    VARCHAR(20)
        CHECK (lado_cortinas IN ('ambos','norte','sul','leste','oeste','nenhum')),
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (granja_id, nome)
);
CREATE INDEX idx_galpaos_granja ON galpaos (granja_id);
CREATE INDEX idx_galpaos_usuario ON galpaos (usuario_id);
CREATE TRIGGER tr_galpaos_updated_at BEFORE UPDATE ON galpaos
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- ----------------------------------------------------------------------------
-- LOTES (usuario_id = dono da granja)
-- ----------------------------------------------------------------------------
CREATE TABLE lotes (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    usuario_id          UUID NOT NULL REFERENCES usuarios(id) ON DELETE RESTRICT,
    galpao_id           UUID NOT NULL REFERENCES galpaos(id) ON DELETE RESTRICT,
    data_alojamento     DATE NOT NULL,
    data_prevista_abate DATE NOT NULL,
    quantidade          INTEGER NOT NULL CHECK (quantidade > 0),
    tipo                VARCHAR(10) NOT NULL CHECK (tipo IN ('Femea', 'Macho', 'Misto')),
    linhagem            VARCHAR(50),
    peso_inicial_g      NUMERIC(8,2) NOT NULL DEFAULT 42.0,
    status              VARCHAR(20) NOT NULL DEFAULT 'ativo'
        CHECK (status IN ('ativo', 'finalizado')),
    data_finalizacao    DATE,
    aves_entregues      INTEGER CHECK (aves_entregues >= 0),
    peso_total_entregue NUMERIC(12,3) CHECK (peso_total_entregue > 0),
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_lote_datas CHECK (data_prevista_abate > data_alojamento),
    CONSTRAINT ck_lote_entregues CHECK (aves_entregues IS NULL OR aves_entregues <= quantidade),
    CONSTRAINT ck_lote_finalizacao CHECK (data_finalizacao IS NULL OR data_finalizacao >= data_alojamento)
);
CREATE INDEX idx_lotes_status ON lotes (usuario_id, status);
CREATE INDEX idx_lotes_galpao ON lotes (galpao_id, data_alojamento DESC);
CREATE TRIGGER tr_lotes_updated_at BEFORE UPDATE ON lotes
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- ----------------------------------------------------------------------------
-- PESAGENS e ITENS
-- ----------------------------------------------------------------------------
CREATE TABLE pesagens (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id          UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    data             DATE NOT NULL,
    quantidade_total INTEGER NOT NULL CHECK (quantidade_total > 0),
    peso_total       NUMERIC(12,3) NOT NULL CHECK (peso_total > 0),
    peso_medio       NUMERIC(12,3) NOT NULL CHECK (peso_medio > 0),
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_pesagens_lote_data ON pesagens (lote_id, data DESC);
CREATE TRIGGER tr_pesagens_updated_at BEFORE UPDATE ON pesagens
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TABLE pesagem_items (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    pesagem_id UUID NOT NULL REFERENCES pesagens(id) ON DELETE CASCADE,
    quantidade INTEGER NOT NULL CHECK (quantidade > 0),
    peso       NUMERIC(12,3) NOT NULL CHECK (peso > 0),
    peso_medio NUMERIC(12,3) NOT NULL CHECK (peso_medio > 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_pesagem_items_pesagem ON pesagem_items (pesagem_id);

-- ----------------------------------------------------------------------------
-- MORTALIDADE
-- ----------------------------------------------------------------------------
CREATE TABLE mortalidades (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id    UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    data       DATE NOT NULL,
    quantidade INTEGER NOT NULL CHECK (quantidade > 0),
    causa      VARCHAR(50) DEFAULT 'Indefinida'
        CHECK (causa IN ('Indefinida','Ascite','Morte Subita','Problemas Locomotores','Refugo','Onfalite','Infecciosa','Outra')),
    observacao TEXT,
    foto_url   TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_mortalidades_lote_data ON mortalidades (lote_id, data DESC);
CREATE TRIGGER tr_mortalidades_updated_at BEFORE UPDATE ON mortalidades
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- ----------------------------------------------------------------------------
-- RACAO
-- ----------------------------------------------------------------------------
CREATE TABLE tipos_racao (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    nome       VARCHAR(100) NOT NULL UNIQUE,
    ordem      INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE feed_receipts (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id          UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    tipo_racao_id    UUID REFERENCES tipos_racao(id) ON DELETE SET NULL,
    quantidade_kg    NUMERIC(12,3) NOT NULL CHECK (quantidade_kg > 0),
    data_recebimento DATE NOT NULL,
    fornecedor       VARCHAR(200),
    lote_racao       VARCHAR(100),
    origem           VARCHAR(30) NOT NULL DEFAULT 'compra'
        CHECK (origem IN ('compra', 'remanescente_anterior', 'sobra_final')),
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_feed_receipts_lote ON feed_receipts (lote_id, data_recebimento DESC);
CREATE TRIGGER tr_feed_receipts_updated_at BEFORE UPDATE ON feed_receipts
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TABLE feed_consumptions (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id       UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    data          DATE NOT NULL,
    quantidade_kg NUMERIC(12,3) NOT NULL CHECK (quantidade_kg > 0),
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_feed_cons_lote_data ON feed_consumptions (lote_id, data DESC);
CREATE TRIGGER tr_feed_consumptions_updated_at BEFORE UPDATE ON feed_consumptions
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- ----------------------------------------------------------------------------
-- AGUA
-- ----------------------------------------------------------------------------
CREATE TABLE water_consumptions (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id           UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    data              DATE NOT NULL,
    quantidade_litros NUMERIC(12,3) NOT NULL CHECK (quantidade_litros > 0),
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_water_cons_lote_data ON water_consumptions (lote_id, data DESC);
CREATE TRIGGER tr_water_consumptions_updated_at BEFORE UPDATE ON water_consumptions
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- ----------------------------------------------------------------------------
-- AMBIENCIA (manual e IoT)
-- ----------------------------------------------------------------------------
CREATE TABLE registros_ambientais (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id         UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    data            DATE NOT NULL,
    temperatura_min NUMERIC(5,2),
    temperatura_max NUMERIC(5,2),
    umidade_min     NUMERIC(5,2) CHECK (umidade_min BETWEEN 0 AND 100),
    umidade_max     NUMERIC(5,2) CHECK (umidade_max BETWEEN 0 AND 100),
    origem          VARCHAR(20) NOT NULL DEFAULT 'manual' CHECK (origem IN ('manual', 'iot')),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_reg_amb_lote ON registros_ambientais (lote_id, data DESC);

-- ----------------------------------------------------------------------------
-- CHECKLIST DIARIO
-- ----------------------------------------------------------------------------
CREATE TABLE checklists (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id    UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    data       DATE NOT NULL,
    itens      JSONB NOT NULL DEFAULT '[]',
    completado BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (lote_id, data)
);
CREATE TRIGGER tr_checklists_updated_at BEFORE UPDATE ON checklists
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- ----------------------------------------------------------------------------
-- MENSAGENS (chat produtor-tecnico)
-- ----------------------------------------------------------------------------
CREATE TABLE mensagens (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id             UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    remetente_id        UUID NOT NULL REFERENCES usuarios(id) ON DELETE RESTRICT,
    tipo                VARCHAR(20) NOT NULL
        CHECK (tipo IN ('texto', 'foto', 'audio', 'solicitacao', 'visita')),
    conteudo            TEXT,
    midia_url           TEXT,
    midia_thumbnail_url TEXT,
    solicitacao_status  VARCHAR(20) CHECK (solicitacao_status IN ('pendente', 'respondida', 'expirada')),
    solicitacao_prazo   TIMESTAMPTZ,
    lida                BOOLEAN NOT NULL DEFAULT false,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_mensagens_lote ON mensagens (lote_id, created_at DESC);
CREATE INDEX idx_mensagens_remetente ON mensagens (remetente_id);
CREATE INDEX idx_mensagens_nao_lidas ON mensagens (lote_id, lida) WHERE lida = false;

-- ----------------------------------------------------------------------------
-- WHATSAPP (deep link; historico removido junto com o destinatario)
-- ----------------------------------------------------------------------------
CREATE TABLE whatsapp_recipients (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id    UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    numero     VARCHAR(20) NOT NULL,
    nome       VARCHAR(200),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (lote_id, numero)
);

CREATE TABLE whatsapp_send_histories (
    id                    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    whatsapp_recipient_id UUID NOT NULL REFERENCES whatsapp_recipients(id) ON DELETE CASCADE,
    pesagem_id            UUID REFERENCES pesagens(id) ON DELETE SET NULL,
    mortalidade_id        UUID REFERENCES mortalidades(id) ON DELETE SET NULL,
    mensagem              TEXT NOT NULL,
    status                VARCHAR(20) NOT NULL CHECK (status IN ('enviado', 'falha')),
    tipo_envio            VARCHAR(30) NOT NULL
        CHECK (tipo_envio IN ('pesagem', 'mortalidade', 'resumo_diario', 'fechamento')),
    created_at            TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_wsh_recipient ON whatsapp_send_histories (whatsapp_recipient_id);
CREATE INDEX idx_wsh_pesagem ON whatsapp_send_histories (pesagem_id) WHERE pesagem_id IS NOT NULL;
CREATE INDEX idx_wsh_mortalidade ON whatsapp_send_histories (mortalidade_id) WHERE mortalidade_id IS NOT NULL;

-- ----------------------------------------------------------------------------
-- BENCHMARKS DE LINHAGEM (dados de referencia em 000002)
-- ----------------------------------------------------------------------------
CREATE TABLE benchmarks_linhagem (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    linhagem       VARCHAR(50) NOT NULL,
    dia            INTEGER NOT NULL CHECK (dia >= 0),
    peso_g         NUMERIC(10,2) NOT NULL,
    consumo_acum_g NUMERIC(10,2),
    ca             NUMERIC(6,3),
    gpd_g          NUMERIC(6,2),
    UNIQUE (linhagem, dia)
);

-- ----------------------------------------------------------------------------
-- SANIDADE
-- ----------------------------------------------------------------------------
CREATE TABLE vacinacoes (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id           UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    data              DATE NOT NULL,
    vacina            VARCHAR(200) NOT NULL,
    lote_produto      VARCHAR(100),
    via_administracao VARCHAR(50),
    responsavel       VARCHAR(200),
    observacao        TEXT,
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_vacinacoes_lote ON vacinacoes (lote_id, data DESC);

CREATE TABLE medicamentos (
    id                    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id               UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    data_inicio           DATE NOT NULL,
    data_fim              DATE,
    medicamento           VARCHAR(200) NOT NULL,
    dosagem               VARCHAR(100),
    via                   VARCHAR(50),
    periodo_carencia_dias INTEGER DEFAULT 0 CHECK (periodo_carencia_dias >= 0),
    responsavel           VARCHAR(200),
    observacao            TEXT,
    created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_medicamento_datas CHECK (data_fim IS NULL OR data_fim >= data_inicio)
);
CREATE INDEX idx_medicamentos_lote ON medicamentos (lote_id, data_inicio DESC);

CREATE TABLE visitantes (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    granja_id           UUID NOT NULL REFERENCES granjas(id) ON DELETE CASCADE,
    nome                VARCHAR(200) NOT NULL,
    documento           VARCHAR(50),
    origem              VARCHAR(200),
    motivo              VARCHAR(200),
    ultimo_contato_aves DATE,
    placa_veiculo       VARCHAR(20),
    data_entrada        TIMESTAMPTZ NOT NULL,
    data_saida          TIMESTAMPTZ,
    observacao          TEXT,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_visitante_saida CHECK (data_saida IS NULL OR data_saida >= data_entrada)
);
CREATE INDEX idx_visitantes_granja ON visitantes (granja_id, data_entrada DESC);

-- ----------------------------------------------------------------------------
-- FINANCEIRO
-- ----------------------------------------------------------------------------
CREATE TABLE custos_lote (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id    UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    categoria  VARCHAR(50) NOT NULL
        CHECK (categoria IN ('mao_de_obra','energia','aquecimento','cama','manutencao','depreciacao','agua','outros')),
    descricao  VARCHAR(200),
    valor      NUMERIC(14,2) NOT NULL CHECK (valor >= 0),
    data       DATE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_custos_lote ON custos_lote (lote_id);

CREATE TABLE remuneracoes (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id        UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    valor          NUMERIC(14,2) NOT NULL CHECK (valor >= 0),
    tipo           VARCHAR(30) CHECK (tipo IN ('por_kg', 'por_ave', 'por_iep', 'outro')),
    data_pagamento DATE,
    observacao     TEXT,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_remuneracoes_lote ON remuneracoes (lote_id);

-- ----------------------------------------------------------------------------
-- IOT (particionamento e retencao ficam com o P2-C / D45)
-- ----------------------------------------------------------------------------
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

-- ----------------------------------------------------------------------------
-- TRILHA DE AUDITORIA (D17; correcoes de integridade ficam com o P2-E)
-- ----------------------------------------------------------------------------
CREATE TABLE rastreabilidade_chain (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id       UUID NOT NULL REFERENCES lotes(id) ON DELETE RESTRICT,
    evento        VARCHAR(50) NOT NULL,
    dados         JSONB NOT NULL,
    hash_atual    VARCHAR(64) NOT NULL,
    hash_anterior VARCHAR(64),
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_rastreabilidade_lote ON rastreabilidade_chain (lote_id, created_at);

-- ----------------------------------------------------------------------------
-- INTERACOES COM IA
-- ----------------------------------------------------------------------------
CREATE TABLE ia_interacoes (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id       UUID REFERENCES lotes(id) ON DELETE CASCADE,
    usuario_id    UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    tipo          VARCHAR(30) NOT NULL
        CHECK (tipo IN ('predicao_peso','anomalia','recomendacao','analise_foto','chat_assistente')),
    prompt_resumo TEXT,
    resposta      TEXT NOT NULL,
    modelo        VARCHAR(50) NOT NULL DEFAULT 'gemini-2.0-flash',
    tokens_usados INTEGER,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_ia_lote ON ia_interacoes (lote_id, created_at DESC);
CREATE INDEX idx_ia_usuario_dia ON ia_interacoes (usuario_id, created_at DESC);

-- ----------------------------------------------------------------------------
-- PREVISOES DO TEMPO (cache por granja)
-- ----------------------------------------------------------------------------
CREATE TABLE previsoes_tempo (
    id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    granja_id            UUID NOT NULL REFERENCES granjas(id) ON DELETE CASCADE,
    data                 DATE NOT NULL,
    temperatura_min      NUMERIC(5,2),
    temperatura_max      NUMERIC(5,2),
    umidade_min          NUMERIC(5,2),
    umidade_max          NUMERIC(5,2),
    precipitacao_mm      NUMERIC(8,2),
    probabilidade_chuva  INTEGER,
    vento_velocidade_kmh NUMERIC(6,2),
    vento_direcao        INTEGER,
    indice_uv            NUMERIC(4,1),
    provedor             VARCHAR(30) NOT NULL DEFAULT 'open-meteo',
    created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_previsao_granja_data UNIQUE (granja_id, data)
);

-- ----------------------------------------------------------------------------
-- REFRESH TOKENS (D12: opacos, rotativos, revogaveis, deteccao de reuso)
-- ----------------------------------------------------------------------------
CREATE TABLE refresh_tokens (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    usuario_id  UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    token_hash  VARCHAR(64) NOT NULL UNIQUE,
    familia_id  UUID NOT NULL,
    expires_at  TIMESTAMPTZ NOT NULL,
    revoked_at  TIMESTAMPTZ,
    replaced_by UUID REFERENCES refresh_tokens(id) ON DELETE SET NULL,
    user_agent  VARCHAR(300),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_refresh_tokens_usuario ON refresh_tokens (usuario_id) WHERE revoked_at IS NULL;
CREATE INDEX idx_refresh_tokens_familia ON refresh_tokens (familia_id);
