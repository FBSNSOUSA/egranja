-- P3-B: IA de campo (D51, diag-ia-de-campo F0-F3). Cama -> peso -> som.
-- A midia (foto/audio) vive em midias (contexto ia_campo, P2-C); aqui ficam
-- a captura, a fila de jobs, os resultados estimados, os rotulos do tecnico
-- e veterinario e os alertas acusticos. Estimativas NUNCA gravam em pesagens.

-- Liga/desliga por granja (padrao: tudo desligado; Beta).
CREATE TABLE ia_campo_config (
    granja_id       UUID PRIMARY KEY REFERENCES granjas(id) ON DELETE CASCADE,
    cama_habilitada BOOLEAN NOT NULL DEFAULT false,
    peso_habilitada BOOLEAN NOT NULL DEFAULT false,
    som_habilitada  BOOLEAN NOT NULL DEFAULT false,
    updated_by      UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Habilitacao profissional (IA-014): o veterinario rotula com peso maior.
ALTER TABLE usuarios ADD COLUMN habilitacao VARCHAR(20)
    CHECK (habilitacao IN ('veterinario', 'zootecnista', 'agronomo'));
ALTER TABLE usuarios ADD COLUMN registro_profissional VARCHAR(30);

-- Captura: id gerado no cliente (idempotente).
CREATE TABLE ia_campo_capturas (
    id           UUID PRIMARY KEY,
    lote_id      UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    galpao_id    UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    granja_id    UUID NOT NULL REFERENCES granjas(id) ON DELETE CASCADE,
    usuario_id   UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    midia_id     UUID REFERENCES midias(id) ON DELETE SET NULL,
    tipo         VARCHAR(10) NOT NULL CHECK (tipo IN ('cama', 'peso', 'som')),
    regiao       VARCHAR(30),
    metadados    JSONB NOT NULL DEFAULT '{}',
    status       VARCHAR(12) NOT NULL DEFAULT 'pendente'
        CHECK (status IN ('pendente', 'processando', 'processada', 'rejeitada', 'erro')),
    mensagem     TEXT,
    capturado_em TIMESTAMPTZ NOT NULL,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_ia_capturas_lote ON ia_campo_capturas (lote_id, tipo, capturado_em DESC);
CREATE INDEX idx_ia_capturas_galpao ON ia_campo_capturas (galpao_id, tipo, capturado_em DESC);

-- Fila de jobs no Postgres (SELECT ... FOR UPDATE SKIP LOCKED).
CREATE TABLE ia_campo_jobs (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    captura_id  UUID NOT NULL UNIQUE REFERENCES ia_campo_capturas(id) ON DELETE CASCADE,
    status      VARCHAR(10) NOT NULL DEFAULT 'pendente' CHECK (status IN ('pendente', 'rodando', 'ok', 'erro')),
    tentativas  INTEGER NOT NULL DEFAULT 0,
    proximo_em  TIMESTAMPTZ NOT NULL DEFAULT now(),
    locked_at   TIMESTAMPTZ,
    erro        TEXT,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_ia_jobs_fila ON ia_campo_jobs (proximo_em) WHERE status IN ('pendente', 'rodando');

-- Resultado estimado (um por captura). valor: escore 0-4 (cama), peso medio
-- em gramas ja calibrado (peso) ou indice respiratorio 0-100 (som).
CREATE TABLE ia_campo_resultados (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    captura_id    UUID NOT NULL UNIQUE REFERENCES ia_campo_capturas(id) ON DELETE CASCADE,
    lote_id       UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    galpao_id     UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    tipo          VARCHAR(10) NOT NULL CHECK (tipo IN ('cama', 'peso', 'som')),
    valor         NUMERIC(12,3),
    valor_bruto   NUMERIC(12,3),
    valor_secundario NUMERIC(12,3),
    intervalo_inf NUMERIC(12,3),
    intervalo_sup NUMERIC(12,3),
    confianca     NUMERIC(4,3),
    modelo        VARCHAR(60) NOT NULL,
    detalhes      JSONB NOT NULL DEFAULT '{}',
    medido_em     TIMESTAMPTZ NOT NULL,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_ia_resultados_galpao ON ia_campo_resultados (galpao_id, tipo, medido_em DESC);
CREATE INDEX idx_ia_resultados_lote ON ia_campo_resultados (lote_id, tipo, medido_em DESC);

-- Rotulos (confirmar/corrigir) do produtor, tecnico ou veterinario.
-- valor: escore 0-4 (cama), peso real em gramas (peso), indice 0-100 (som).
CREATE TABLE ia_campo_rotulos (
    id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    captura_id   UUID NOT NULL REFERENCES ia_campo_capturas(id) ON DELETE CASCADE,
    rotulador_id UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    papel        VARCHAR(12) NOT NULL CHECK (papel IN ('produtor', 'tecnico', 'veterinario')),
    confirmado   BOOLEAN NOT NULL,
    valor        NUMERIC(12,3),
    classe       VARCHAR(40),
    observacao   TEXT,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (captura_id, rotulador_id)
);

-- Alertas da IA de campo (Beta: prioridade MEDIA; dedup por janela).
CREATE TABLE ia_campo_alertas (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lote_id     UUID NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    galpao_id   UUID NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
    tipo        VARCHAR(40) NOT NULL,
    prioridade  VARCHAR(10) NOT NULL DEFAULT 'MEDIA' CHECK (prioridade IN ('ALTA', 'MEDIA')),
    mensagem    TEXT NOT NULL,
    valor       NUMERIC(12,3),
    limite      NUMERIC(12,3),
    estado      VARCHAR(15) NOT NULL DEFAULT 'aberto'
        CHECK (estado IN ('aberto', 'reconhecido', 'falso_positivo')),
    feedback_por UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    chave_dedup VARCHAR(160) NOT NULL UNIQUE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_ia_alertas_lote ON ia_campo_alertas (lote_id, created_at DESC);
