-- ============================================================================
-- Granjex - 001000: contas, tecnico com cooperados, organizacoes e cobranca
-- ============================================================================
-- D80..D99 (docs/refatoracao/DECISOES.md):
--   * cadastro publico de produtor ou tecnico com aceite registrado (LGPD)
--   * tecnico cria cooperados (produtor convidado + granja + galpoes) e os
--     convida; ao aceitar, o produtor vira dono ativo e o tecnico mantem
--     acesso de gestao revogavel
--   * organizacoes (integradora, cooperativa, consultoria) com membros
--   * planos por faixa de galpoes, assinaturas, patrocinio, faturas e eventos
--     de gateway idempotentes
-- Dinheiro em centavos (inteiro): sem arredondamento de ponto flutuante.

-- ---------------------------------------------------------------------------
-- Usuarios: situacao (convidado ainda nao tem senha propria), documento
-- fiscal (CPF/CNPJ, so digitos) e quem criou a conta.
-- ---------------------------------------------------------------------------
ALTER TABLE usuarios ADD COLUMN situacao VARCHAR(12) NOT NULL DEFAULT 'ativo'
    CHECK (situacao IN ('ativo', 'convidado'));
ALTER TABLE usuarios ADD COLUMN cpf_cnpj VARCHAR(14)
    CHECK (cpf_cnpj IS NULL OR cpf_cnpj ~ '^[0-9]{11}([0-9]{3})?$');
ALTER TABLE usuarios ADD COLUMN criado_por UUID REFERENCES usuarios(id) ON DELETE SET NULL;

-- ---------------------------------------------------------------------------
-- Vinculo tecnico-produtor: nivel de acesso e origem do vinculo.
--   leitura  le e conversa (comportamento anterior)
--   gestao   tambem registra e altera dados da granja (cooperado)
-- ---------------------------------------------------------------------------
ALTER TABLE tecnico_produtores ADD COLUMN acesso VARCHAR(10) NOT NULL DEFAULT 'leitura'
    CHECK (acesso IN ('leitura', 'gestao'));
ALTER TABLE tecnico_produtores ADD COLUMN origem VARCHAR(12) NOT NULL DEFAULT 'admin'
    CHECK (origem IN ('admin', 'cooperado', 'organizacao'));

-- ---------------------------------------------------------------------------
-- Aceites de documentos (termo de uso, aviso de privacidade e a declaracao do
-- tecnico de que o produtor autorizou o cadastro). Prova do aceite: versao,
-- data, IP e navegador. Sem apagar: so cai com a conta.
-- ---------------------------------------------------------------------------
CREATE TABLE aceites_termos (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    usuario_id  UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    documento   VARCHAR(30) NOT NULL
        CHECK (documento IN ('termo_uso', 'aviso_privacidade', 'declaracao_autorizacao')),
    versao      VARCHAR(30) NOT NULL,
    referente_a UUID REFERENCES usuarios(id) ON DELETE SET NULL, -- declaracao: o produtor cadastrado
    ip          VARCHAR(45),
    user_agent  VARCHAR(300),
    aceito_em   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_aceites_usuario ON aceites_termos (usuario_id, documento);

-- ---------------------------------------------------------------------------
-- Convites do tecnico ao produtor cooperado. So o hash do token e guardado.
-- ---------------------------------------------------------------------------
CREATE TABLE convites (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    token_hash  CHAR(64) NOT NULL UNIQUE,
    produtor_id UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    tecnico_id  UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    expira_em   TIMESTAMPTZ NOT NULL,
    enviado_em  TIMESTAMPTZ NOT NULL DEFAULT now(),
    aceito_em   TIMESTAMPTZ,
    revogado_em TIMESTAMPTZ,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_convites_produtor ON convites (produtor_id);
-- No maximo um convite em aberto por produtor.
CREATE UNIQUE INDEX uq_convites_aberto ON convites (produtor_id)
    WHERE aceito_em IS NULL AND revogado_em IS NULL;

-- ---------------------------------------------------------------------------
-- Organizacoes (integradora, cooperativa, consultoria) e membros.
-- ---------------------------------------------------------------------------
CREATE TABLE organizacoes (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    nome           VARCHAR(200) NOT NULL,
    tipo           VARCHAR(20) NOT NULL DEFAULT 'cooperativa'
        CHECK (tipo IN ('integradora', 'cooperativa', 'consultoria', 'outra')),
    cpf_cnpj       VARCHAR(14) CHECK (cpf_cnpj IS NULL OR cpf_cnpj ~ '^[0-9]{11}([0-9]{3})?$'),
    email_cobranca VARCHAR(200),
    ativo          BOOLEAN NOT NULL DEFAULT true,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TRIGGER tr_organizacoes_updated_at BEFORE UPDATE ON organizacoes
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

CREATE TABLE organizacao_membros (
    organizacao_id UUID NOT NULL REFERENCES organizacoes(id) ON DELETE CASCADE,
    usuario_id     UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    papel          VARCHAR(10) NOT NULL CHECK (papel IN ('gestor', 'tecnico', 'produtor')),
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (organizacao_id, usuario_id)
);
CREATE INDEX idx_org_membros_usuario ON organizacao_membros (usuario_id);

-- ---------------------------------------------------------------------------
-- Planos por faixa de galpoes (max_galpoes NULL = ilimitado). Precos mensais.
-- ---------------------------------------------------------------------------
CREATE TABLE planos (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    codigo         VARCHAR(40) NOT NULL UNIQUE CHECK (codigo ~ '^[a-z0-9-]+$'),
    nome           VARCHAR(80) NOT NULL,
    descricao      TEXT NOT NULL DEFAULT '',
    max_galpoes    INTEGER CHECK (max_galpoes IS NULL OR max_galpoes > 0),
    preco_centavos INTEGER NOT NULL CHECK (preco_centavos >= 0),
    trial_dias     INTEGER NOT NULL DEFAULT 14 CHECK (trial_dias BETWEEN 0 AND 365),
    ativo          BOOLEAN NOT NULL DEFAULT true,
    ordem          INTEGER NOT NULL DEFAULT 0,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TRIGGER tr_planos_updated_at BEFORE UPDATE ON planos
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- Planos padrao (dados de referencia; o admin ajusta preco, faixa e trial).
INSERT INTO planos (codigo, nome, descricao, max_galpoes, preco_centavos, trial_dias, ordem) VALUES
    ('ate-2', 'Até 2 galpões', 'Para quem está começando ou tem uma granja pequena.', 2, 4990, 14, 10),
    ('ate-5', 'Até 5 galpões', 'Para a granja familiar com vários galpões.', 5, 9990, 14, 20),
    ('ate-15', 'Até 15 galpões', 'Para granjas maiores e núcleos com várias criações.', 15, 19990, 14, 30),
    ('ilimitado', 'Ilimitado', 'Galpões sem limite, para grandes produtores e grupos.', NULL, 34990, 14, 40);

-- ---------------------------------------------------------------------------
-- Parametros de cobranca (linha unica, editavel pelo admin).
-- ---------------------------------------------------------------------------
CREATE TABLE cobranca_parametros (
    id                          SMALLINT PRIMARY KEY DEFAULT 1 CHECK (id = 1),
    carencia_inadimplencia_dias INTEGER NOT NULL DEFAULT 7 CHECK (carencia_inadimplencia_dias BETWEEN 0 AND 90),
    carencia_patrocinio_dias    INTEGER NOT NULL DEFAULT 30 CHECK (carencia_patrocinio_dias BETWEEN 0 AND 180),
    dias_vencimento             INTEGER NOT NULL DEFAULT 3 CHECK (dias_vencimento BETWEEN 0 AND 30),
    trial_plano_id              UUID REFERENCES planos(id) ON DELETE SET NULL,
    updated_at                  TIMESTAMPTZ NOT NULL DEFAULT now()
);
INSERT INTO cobranca_parametros (id, trial_plano_id)
    SELECT 1, id FROM planos WHERE codigo = 'ate-5';

-- ---------------------------------------------------------------------------
-- Assinaturas: uma por pagador (produtor, tecnico ou organizacao).
--   trial       periodo de teste (trial_ate)
--   ativa       recorrente; a inadimplencia e derivada das faturas vencidas
--   patrocinada o produtor esta coberto por um patrocinio (nao gera fatura)
--   carencia    o patrocinio acabou; ate carencia_ate o produtor escreve
--   cancelada   escreve ate o fim do periodo pago
-- ---------------------------------------------------------------------------
CREATE TABLE assinaturas (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    pagador_tipo       VARCHAR(12) NOT NULL CHECK (pagador_tipo IN ('produtor', 'tecnico', 'organizacao')),
    usuario_id         UUID REFERENCES usuarios(id) ON DELETE CASCADE,
    organizacao_id     UUID REFERENCES organizacoes(id) ON DELETE CASCADE,
    plano_id           UUID NOT NULL REFERENCES planos(id) ON DELETE RESTRICT,
    status             VARCHAR(12) NOT NULL DEFAULT 'trial'
        CHECK (status IN ('trial', 'ativa', 'patrocinada', 'carencia', 'cancelada')),
    forma_pagamento    VARCHAR(10) NOT NULL DEFAULT 'indefinida'
        CHECK (forma_pagamento IN ('pix', 'boleto', 'cartao', 'indefinida')),
    trial_ate          DATE,
    periodo_inicio     DATE,
    periodo_fim        DATE,
    carencia_ate       DATE,
    cancelada_em       TIMESTAMPTZ,
    gateway            VARCHAR(20),
    gateway_cliente_id VARCHAR(100),
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    CHECK ((pagador_tipo = 'organizacao') = (organizacao_id IS NOT NULL)),
    CHECK ((pagador_tipo = 'organizacao') = (usuario_id IS NULL))
);
CREATE UNIQUE INDEX uq_assinaturas_usuario ON assinaturas (usuario_id) WHERE usuario_id IS NOT NULL;
CREATE UNIQUE INDEX uq_assinaturas_org ON assinaturas (organizacao_id) WHERE organizacao_id IS NOT NULL;
CREATE TRIGGER tr_assinaturas_updated_at BEFORE UPDATE ON assinaturas
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- ---------------------------------------------------------------------------
-- Patrocinios: a assinatura do patrocinador cobre o produtor.
-- ---------------------------------------------------------------------------
CREATE TABLE patrocinios (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    assinatura_id UUID NOT NULL REFERENCES assinaturas(id) ON DELETE CASCADE,
    produtor_id   UUID NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
    inicio        TIMESTAMPTZ NOT NULL DEFAULT now(),
    fim           TIMESTAMPTZ,
    criado_por    UUID REFERENCES usuarios(id) ON DELETE SET NULL,
    encerrado_por UUID REFERENCES usuarios(id) ON DELETE SET NULL
);
CREATE UNIQUE INDEX uq_patrocinio_ativo ON patrocinios (produtor_id) WHERE fim IS NULL;
CREATE INDEX idx_patrocinios_assinatura ON patrocinios (assinatura_id) WHERE fim IS NULL;

-- ---------------------------------------------------------------------------
-- Faturas (uma por competencia e assinatura) e dados de pagamento do gateway.
-- ---------------------------------------------------------------------------
CREATE TABLE faturas (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    assinatura_id       UUID NOT NULL REFERENCES assinaturas(id) ON DELETE CASCADE,
    competencia         DATE NOT NULL,
    periodo_inicio      DATE NOT NULL,
    periodo_fim         DATE NOT NULL,
    valor_centavos      INTEGER NOT NULL CHECK (valor_centavos >= 0),
    vencimento          DATE NOT NULL,
    status              VARCHAR(10) NOT NULL DEFAULT 'pendente'
        CHECK (status IN ('pendente', 'paga', 'cancelada', 'estornada')),
    forma_pagamento     VARCHAR(10) NOT NULL DEFAULT 'indefinida'
        CHECK (forma_pagamento IN ('pix', 'boleto', 'cartao', 'indefinida')),
    descricao           VARCHAR(300) NOT NULL DEFAULT '',
    itens               JSONB NOT NULL DEFAULT '[]',
    gateway             VARCHAR(20),
    gateway_cobranca_id VARCHAR(100),
    link_pagamento      VARCHAR(500),
    boleto_url          VARCHAR(500),
    linha_digitavel     VARCHAR(120),
    pix_copia_cola      TEXT,
    pix_qrcode_base64   TEXT,
    paga_em             TIMESTAMPTZ,
    nfse_status         VARCHAR(12) NOT NULL DEFAULT 'nao_emitida'
        CHECK (nfse_status IN ('nao_emitida', 'agendada', 'emitida', 'erro')),
    nfse_id             VARCHAR(100),
    nfse_url            VARCHAR(500),
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX uq_faturas_competencia ON faturas (assinatura_id, competencia)
    WHERE status <> 'cancelada';
CREATE UNIQUE INDEX uq_faturas_gateway ON faturas (gateway, gateway_cobranca_id)
    WHERE gateway_cobranca_id IS NOT NULL;
CREATE INDEX idx_faturas_pendentes ON faturas (assinatura_id, vencimento) WHERE status = 'pendente';
CREATE TRIGGER tr_faturas_updated_at BEFORE UPDATE ON faturas
    FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- ---------------------------------------------------------------------------
-- Eventos de webhook do gateway (idempotencia por gateway + evento_id).
-- ---------------------------------------------------------------------------
CREATE TABLE gateway_eventos (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    gateway       VARCHAR(20) NOT NULL,
    evento_id     VARCHAR(120) NOT NULL,
    tipo          VARCHAR(60) NOT NULL,
    payload       JSONB NOT NULL,
    recebido_em   TIMESTAMPTZ NOT NULL DEFAULT now(),
    processado_em TIMESTAMPTZ,
    erro          TEXT,
    UNIQUE (gateway, evento_id)
);
