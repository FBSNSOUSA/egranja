# Resumo da conversa: refatoração eGranja → Granjex

Registro do trabalho feito com o Claude Code na branch `refactor/egranja-v2` (até 2026-12-14). Detalhes técnicos estão em `RELATORIO_FINAL.md`, as decisões em `DECISOES.md` e as contas de teste em `CREDENCIAIS_TESTE.md`.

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

## Continuação (2026-12-08 a 2026-12-14)

### Entregue
- **Largura no computador:** formulários e configurações numa coluna centralizada (720 px), listas em 960 px; início, detalhe do lote e mapas usam a tela toda (`AppShell.larguraMaxima`).
- **Seta de voltar** nas telas internas, inclusive quando abertas direto por link ou após recarregar (`AppShell.rotaPai`).
- **Simulador:** conta detalhada (ração + outros custos + custos já lançados no lote) e aviso do que falta (preço da ração, valor da remuneração).
- **Fatura:** faixa "Ambiente de teste" enquanto a cobrança não for real (`GatewayDeTeste`).
- **Alertas de clima em pt-BR:** vírgula decimal, data DD/MM e acentos (clima e mapa).
- **Foto de anotação (D101):** no lote, Ações rápidas → Foto de anotação. A IA (visão) lê ficha manuscrita de pesagem, mortalidade ou nota de ração, mostra os valores ao lado da foto para conferir e só salva depois da confirmação. A foto vai sem EXIF/GPS e fica como comprovante do lote e da data. Pede os consentimentos `audio_imagem` e `ia_externa` (428 `CONSENTIMENTO_NECESSARIO`).
- **Pesagem "Por lote" como padrão**, com **tara** (caixa ou gaiola) e **aves por pesagem** guardadas no aparelho: valem para as próximas pesagens de qualquer lote até o produtor trocar. O peso enviado é o da balança menos a tara.

### Estado
- Flutter: **828 testes passando**, `flutter analyze` limpo; `go vet` ok.
- E2E: 164/171 na rodada completa; ao repetir as falhas, 24/26. As 2 restantes eram alertas de clima antigos gravados antes da correção, apagados no reset. A rodada completa não foi refeita porque a máquina ficou sem memória (o sistema encerrou os comandos).
- Tudo enviado para `origin/refactor/egranja-v2`. Ambientes desligados ao final.

### Observações
- O Granjex **não tem relação técnica com a vivver**: não usar SMTP, infra ou contas dela. O SMTP de produção ainda será definido.
- `CONFIRM=1 sh scripts/dev.sh reset` deixa só o postgres de pé: rode o `compose up -d --wait` de novo antes do `seed-dev`/`ia-gemini-primeiro`.

### Pendências novas
- Testar a foto de anotação com uma ficha manuscrita real no Gemini.
- Rodar o E2E `15-foto-anotacao.spec.ts` e a rodada completa com o banco zerado, com memória livre.
- Foto de anotação: ligar a foto a cada registro (hoje fica no lote e data) e não perdê-la ao salvar sem internet.
- A tara e as aves por pesagem ficam por aparelho; a foto de anotação não desconta tara.
- `TestSyncRecebimentoRacaoPorNomeDoTipo` falha entre 00:00 e 03:00 UTC (fuso).
- Chave do sandbox do Asaas no `.env` e escolha do provedor de SMTP de produção.
