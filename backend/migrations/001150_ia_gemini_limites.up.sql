-- D141: limites dos provedores Gemini adequados ao uso real.
-- O cadastro nascia com max_tokens = 1024 e timeout de 20 s. A leitura da
-- foto de anotacao pede 6000 tokens de saida (o JSON da folha inteira) e o
-- roteador corta o pedido no teto do provedor: a resposta chegava truncada.
-- Embeddings nao existem nos modelos de chat (gemini-3-*): aponta o modelo de
-- embeddings quando o cadastro nao definiu um.
UPDATE ai_providers
   SET max_tokens = GREATEST(max_tokens, 8192),
       timeout_ms = GREATEST(timeout_ms, 45000),
       updated_at = NOW()
 WHERE tipo_adaptador = 'gemini';

UPDATE ai_providers
   SET opcoes = opcoes || '{"embeddings_modelo": "gemini-embedding-001"}'::jsonb
 WHERE tipo_adaptador = 'gemini'
   AND NOT (opcoes ? 'embeddings_modelo');
