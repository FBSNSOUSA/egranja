DROP TABLE IF EXISTS ia_campo_alertas;
DROP TABLE IF EXISTS ia_campo_rotulos;
DROP TABLE IF EXISTS ia_campo_resultados;
DROP TABLE IF EXISTS ia_campo_jobs;
DROP TABLE IF EXISTS ia_campo_capturas;
ALTER TABLE usuarios DROP COLUMN IF EXISTS registro_profissional;
ALTER TABLE usuarios DROP COLUMN IF EXISTS habilitacao;
DROP TABLE IF EXISTS ia_campo_config;
