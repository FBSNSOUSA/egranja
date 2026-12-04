-- ============================================================================
-- eGranja - 000500 (P2-E): LGPD
--   LGPD-001  exclusao com anonimizacao e exportacao (D61): registro das solicitacoes
--   LGPD-002  aviso de privacidade versionado com aceite (D60) e consentimentos
--   LGPD-003  visitantes: documento guardado mascarado (D62); retencao em job (D63)
-- ============================================================================

ALTER TABLE usuarios
    ADD COLUMN termos_versao      VARCHAR(30),
    ADD COLUMN termos_aceitos_em  TIMESTAMPTZ,
    ADD COLUMN anonimizado_em     TIMESTAMPTZ;

-- Estado atual de cada consentimento especifico (um por usuario e tipo).
CREATE TABLE consentimentos (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    usuario_id     UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    tipo           VARCHAR(30) NOT NULL CHECK (tipo IN ('ia_externa', 'audio_imagem', 'whatsapp')),
    concedido      BOOLEAN NOT NULL,
    texto_versao   VARCHAR(30) NOT NULL,
    atualizado_em  TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (usuario_id, tipo)
);

-- Historico de concessoes e revogacoes (prova do consentimento, art. 8 par. 2).
CREATE TABLE consentimento_eventos (
    id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    usuario_id   UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    tipo         VARCHAR(30) NOT NULL,
    concedido    BOOLEAN NOT NULL,
    texto_versao VARCHAR(30) NOT NULL,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_consent_eventos_usuario ON consentimento_eventos (usuario_id, created_at DESC);

-- Solicitacoes do titular atendidas (art. 18). Nao guarda dado pessoal alem do id
-- do usuario, que passa a apontar para uma conta anonimizada.
CREATE TABLE lgpd_solicitacoes (
    id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    usuario_id UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    tipo       VARCHAR(20) NOT NULL CHECK (tipo IN ('exportacao', 'exclusao')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_lgpd_solicitacoes_usuario ON lgpd_solicitacoes (usuario_id, created_at DESC);

-- Visitantes: o expurgo (retencao de 2 anos) filtra por data_entrada.
CREATE INDEX idx_visitantes_entrada ON visitantes (data_entrada);
-- Mensagens com midia: o expurgo (5 anos) filtra por created_at.
CREATE INDEX idx_mensagens_midia_created ON mensagens (created_at) WHERE midia_url IS NOT NULL;
