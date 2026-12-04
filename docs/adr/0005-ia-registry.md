# ADR-0005: Registro de provedores de IA

- **Status:** aceita
- **Data:** 2026-12-03
- **Origem:** D40, D04; INT-020

## Contexto

A v1 acoplava o assistente à API do Gemini com chave em variável de ambiente. A regra do projeto é preferir código aberto, mas aceitar IA paga por configuração.

## Decisão

`internal/ai` mantém um **registro de provedores** com adaptadores compatível-OpenAI (inclui Ollama local), Anthropic e Gemini. O administrador define a ordem por capacidade (texto, transcrição, visão), há fallback, circuit breaker, chaves cifradas com AES-GCM (chave mestra `AI_MASTER_KEY`), log de uso e custo e trilha de auditoria. Se `GEMINI_API_KEY` existir, um provedor é criado no primeiro boot. Um adaptador `mock` existe só em desenvolvimento, para testes. A administração é feita em `/admin/ia/*`. O envio a provedores externos exige consentimento do usuário (ADR-0012).

## Consequências

- Trocar de provedor é configuração, não código.
- A chave mestra passa a ser um segredo crítico.
- Custos e uso por provedor ficam visíveis ao administrador.
