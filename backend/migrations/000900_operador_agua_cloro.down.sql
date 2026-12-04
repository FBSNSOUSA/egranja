DROP TABLE IF EXISTS higienizacoes_caixa;
DROP TABLE IF EXISTS medicoes_cloro;
ALTER TABLE granjas
    DROP CONSTRAINT IF EXISTS ck_granjas_cloro_faixa,
    DROP COLUMN IF EXISTS cloro_min_ppm,
    DROP COLUMN IF EXISTS cloro_max_ppm,
    DROP COLUMN IF EXISTS higienizacao_intervalo_dias;
DELETE FROM granja_colaboradores WHERE permissao = 'operador';
ALTER TABLE granja_colaboradores DROP CONSTRAINT IF EXISTS granja_colaboradores_permissao_check;
ALTER TABLE granja_colaboradores ADD CONSTRAINT granja_colaboradores_permissao_check
    CHECK (permissao IN ('editor', 'visualizador'));
