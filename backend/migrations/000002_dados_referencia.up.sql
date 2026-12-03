-- ============================================================================
-- eGranja - 000002: dados de referencia. Nao ha usuarios nem credenciais aqui:
-- as contas de teste sao criadas por `cmd/seed`, so com APP_ENV=development (D14).
-- Idempotente (DB-012).
-- ============================================================================

INSERT INTO tipos_racao (nome, ordem) VALUES
    ('Pre-Inicial', 1),
    ('Inicial', 2),
    ('Crescimento', 3),
    ('Finalizacao', 4)
ON CONFLICT (nome) DO NOTHING;

-- Cobb 500 (misto). Fonte: Cobb 500 Performance & Nutrition Supplement 2022 (a validar, D23).
INSERT INTO benchmarks_linhagem (linhagem, dia, peso_g, consumo_acum_g, ca, gpd_g) VALUES
    ('Cobb 500',  0,   42,    0, 0,     0),
    ('Cobb 500',  7,  202,  180, 0.891, 22.9),
    ('Cobb 500', 14,  570,  588, 1.029, 37.7),
    ('Cobb 500', 21, 1116, 1320, 1.182, 51.1),
    ('Cobb 500', 28, 1656, 2359, 1.322, 57.6),
    ('Cobb 500', 35, 2348, 3448, 1.469, 65.9),
    ('Cobb 500', 42, 2857, 4430, 1.550, 67.0),
    ('Cobb 500', 49, 3414, 5600, 1.640, 68.8)
ON CONFLICT (linhagem, dia) DO NOTHING;

-- Ross 308 (misto). Fonte: Aviagen Ross 308 Performance Objectives 2022 (a validar, D23).
INSERT INTO benchmarks_linhagem (linhagem, dia, peso_g, consumo_acum_g, ca, gpd_g) VALUES
    ('Ross 308',  0,   42,    0, 0,     0),
    ('Ross 308',  7,  197,  177, 0.900, 22.1),
    ('Ross 308', 14,  545,  568, 1.042, 36.0),
    ('Ross 308', 21, 1070, 1274, 1.191, 48.9),
    ('Ross 308', 28, 1728, 2292, 1.326, 60.2),
    ('Ross 308', 35, 2464, 3592, 1.458, 68.9),
    ('Ross 308', 42, 3203, 5106, 1.594, 75.3),
    ('Ross 308', 49, 3900, 6798, 1.743, 78.7)
ON CONFLICT (linhagem, dia) DO NOTHING;
