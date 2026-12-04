-- ============================================================================
-- eGranja - 000502 (P2-E): lista unica de causas de mortalidade (D25, DOM-006)
-- O codigo e o texto gravado em mortalidades.causa. Os 8 primeiros mantem o
-- valor ja usado pelo backend; os demais vem do formulario do Flutter.
-- categoria 'eliminacao' (refugo/descarte) entra na mortalidade total e na
-- viabilidade, mas e registrada separadamente (D25).
-- ============================================================================
CREATE TABLE causas_mortalidade (
    codigo    VARCHAR(50) PRIMARY KEY,
    nome      VARCHAR(100) NOT NULL,
    categoria VARCHAR(20) NOT NULL CHECK (categoria IN ('mortalidade', 'eliminacao')),
    ordem     INTEGER NOT NULL,
    ativo     BOOLEAN NOT NULL DEFAULT true
);

INSERT INTO causas_mortalidade (codigo, nome, categoria, ordem) VALUES
    ('Indefinida',            'Indefinida',            'mortalidade', 10),
    ('Ascite',                'Ascite',                'mortalidade', 20),
    ('Morte Subita',          'Morte súbita',          'mortalidade', 30),
    ('Problemas Locomotores', 'Problemas locomotores', 'mortalidade', 40),
    ('Onfalite',              'Onfalite',              'mortalidade', 50),
    ('Infecciosa',            'Infecciosa',            'mortalidade', 60),
    ('Natural',               'Natural',               'mortalidade', 70),
    ('Desidratacao',          'Desidratação',          'mortalidade', 80),
    ('Esmagamento',           'Esmagamento',           'mortalidade', 90),
    ('Outra',                 'Outra',                 'mortalidade', 100),
    ('Refugo',                'Refugo',                'eliminacao',  110),
    ('Descarte',              'Descarte',              'eliminacao',  120);

-- Troca o CHECK fixo pela FK para a lista unica.
ALTER TABLE mortalidades DROP CONSTRAINT IF EXISTS mortalidades_causa_check;
ALTER TABLE mortalidades
    ADD CONSTRAINT fk_mortalidades_causa FOREIGN KEY (causa)
    REFERENCES causas_mortalidade (codigo) ON UPDATE CASCADE ON DELETE RESTRICT;
