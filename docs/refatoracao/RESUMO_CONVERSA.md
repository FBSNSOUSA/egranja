# Resumo da conversa: refatoração eGranja → Granjex

Registro do trabalho feito com o Claude Code na branch `refactor/egranja-v2` (até 2026-12-07). Detalhes técnicos estão em `RELATORIO_FINAL.md`, as decisões em `DECISOES.md` e as contas de teste em `CREDENCIAIS_TESTE.md`.

## Objetivo

Refatorar o eGranja e rebatizá-lo como **Granjex**: backend Go, app Flutter (web e Android) e SaaS para granjas de frango de corte, preparado para outras espécies depois. Pedidos do usuário ao longo da conversa:

- implementar tudo, com o ambiente de pé e credenciais de teste;
- testar todas as telas como um humano (Playwright, 3 workers em paralelo);
- revisar o visual pelos prints (celular 390px e desktop), sem se contentar com teste verde;
- preferir software livre; as exceções são os provedores de IA, o gateway Asaas e o WhatsApp Cloud.

## O que foi entregue

### Base da refatoração
- Diagnósticos em `diagnostico/` (306 achados, 241 fechados) e ADRs em `docs/adr/`.
- Fases 1 a 3 integradas: segurança e LGPD, sync offline, IA de campo, integrações (WhatsApp, IoT), mapa e clima, módulos operacionais (caixa, tarefas, cloro, pragas, simulador, NF-e).

### Cobrança, contas e técnico (D80–D89, D97–D100)
- O técnico cria e convida cooperados.
- Três tipos de pagador: o produtor, uma organização patrocinadora ou um técnico patrocinador.
- Planos por faixa de galpões; Asaas como primeiro gateway (ainda não testado no sandbox real).
- Telas de conta e cobrança, inadimplência e convite por link.

### Redesign e marca Granjex (D90–D96)
- Tokens de marca (`GranjexCores`, `GranjexFontes`), fontes Barlow e Inter embutidas, `applicationId` `br.com.granjex.app`.
- Campos numéricos com separador de milhar (D93).
- Varredura dos rótulos "eGranja", e-mail de suporte e termos no domínio granjex.com.br.
- Menu lateral em árvore: grupos sempre recolhidos, "Início" no topo, Mensagens, Configurações, Privacidade e Sair embaixo.
- Prints das telas em `telas-granjex/` e `screenshots/contas-cobranca/`.

### IA
- Registro de provedores com ordem por capacidade (texto, visão, áudio, embeddings).
- O Gemini é o provedor principal (`sh scripts/dev.sh ia-gemini-primeiro`). A chave fica só no `.env`, que não é versionado.
- Nos testes E2E, o `dev.sh e2e` põe o simulador (mock) em primeiro na ordem, para os testes serem determinísticos.

### Clima
- Provedor configurável: `CLIMA_PROVEDOR=fixture|openmeteo`. Os testes e o compose de dev usam `fixture`, porque a cota diária da Open-Meteo pública derrubava os testes. Produção usa `openmeteo` com `OPEN_METEO_API_KEY`.
- Galpão sem coordenadas usa as coordenadas da granja. Sem nenhuma das duas, a API responde 422 `SEM_COORDENADAS` e o app pede o cadastro da localização.

## Problemas encontrados e corrigidos na reta final

| Problema | Causa | Correção |
|---|---|---|
| Testes Go e E2E falhando com 429 | Cota da Open-Meteo pública | Provedor `fixture` |
| Clima não abria | Galpões sem coordenadas | Usa as da granja; 422 claro |
| Sair não voltava ao login; carregamento infinito em /login e /register com sessão aberta | O pull do sync gravava registro por registro numa transação longa no IndexedDB, travando o banco | Página do pull num batch só, `parar()` do sync no logout, timeout de 3 s na fila |
| Seletores E2E quebrados | Textos ganharam acento | Seletores atualizados |
| E2E de IA instável | Gemini em 1º após reset | Mock em 1º durante a suíte |
| Decisões duplicadas | Cobrança e redesign usaram D90–D93 | Cobrança renumerada para D97–D100 |

## Estado final

- E2E completo: **107 passed, 0 failed** (20 capturas puladas de propósito), 3 workers, após reset e seed.
- Flutter: **812 testes passando**, `flutter analyze` limpo.
- Go: 29 pacotes ok (rodar com `-p 1 -timeout 60m` em máquina carregada).

## Como rodar

```sh
COMPOSE_PROFILES=inference sh scripts/dev.sh up   # app :18000, API :18080
CONFIRM=1 sh scripts/dev.sh reset && sh scripts/dev.sh seed-dev
E2E_WORKERS=3 sh scripts/dev.sh e2e
sh scripts/dev.sh ia-gemini-primeiro              # depois do e2e
```

Contas `@granjex.dev`: veja `CREDENCIAIS_TESTE.md` (só para desenvolvimento).

## Pendências

- "Custo por ave" aparece em verde com ícone de bug; a aba Água não tem métricas por ave.
- Curva de crescimento e limites de status precisam de validação de um técnico.
- Asaas no sandbox real; tema escuro desligado; build Android não verificado.
- A lista de organizações do menu só atualiza numa nova sessão.
- Deploy na Hostinger: Caddy com HTTPS, compose e `.env` de produção (`CLIMA_PROVEDOR=openmeteo`), firewall, backups, script de deploy, assinatura do Android. Falta o usuário contratar o VPS e o domínio.
