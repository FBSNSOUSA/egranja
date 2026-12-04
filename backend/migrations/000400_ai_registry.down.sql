DELETE FROM ia_interacoes WHERE tipo IN ('analise', 'transcricao');
ALTER TABLE ia_interacoes DROP CONSTRAINT IF EXISTS ia_interacoes_tipo_check;
ALTER TABLE ia_interacoes ADD CONSTRAINT ia_interacoes_tipo_check
    CHECK (tipo IN ('predicao_peso', 'anomalia', 'recomendacao', 'analise_foto', 'chat_assistente'));
UPDATE ia_interacoes SET modelo = left(modelo, 50);
ALTER TABLE ia_interacoes ALTER COLUMN modelo TYPE VARCHAR(50);
ALTER TABLE ia_interacoes ALTER COLUMN modelo SET DEFAULT 'gemini-2.0-flash';
ALTER TABLE ia_interacoes DROP COLUMN IF EXISTS provider_id;

DROP TABLE IF EXISTS ai_uso_diario;
DROP TABLE IF EXISTS ai_config;
DROP TABLE IF EXISTS ai_config_audit;
DROP TABLE IF EXISTS ai_call_log;
DROP TABLE IF EXISTS ai_provider_ordem;
DROP TABLE IF EXISTS ai_providers;
