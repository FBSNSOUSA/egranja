# Resumo da conversa: refatoração eGranja → Granjex

Registro do trabalho feito com o Claude Code na branch `refactor/egranja-v2` (até 2027-01-02). Detalhes técnicos estão em `RELATORIO_FINAL.md`, as decisões em `DECISOES.md` e as contas de teste em `CREDENCIAIS_TESTE.md`.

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

## Continuação (2026-12-29 a 2027-01-02)

### Produção na nuvem (Oracle Cloud, Always Free)
- VM `granjex` em São Paulo (sa-saopaulo-1): VM.Standard.A1.Flex, **1 OCPU / 6 GB** (ARM), Ubuntu 24.04, disco 100 GB, IP **137.131.173.138**, acesso `ssh -i ~/.ssh/id_ed25519_egranja_vps ubuntu@137.131.173.138`. Conta OCI `fbdsneto` (Pay As You Go; só recursos grátis). CLI da OCI via Docker (`~/.oci/oci.sh`, config em `~/.oci/`, fora do repositório).
- DNS no Registro.br (modo avançado): registros A de `granjex.com.br`, `www`, `app`, `midia`, `push` → 137.131.173.138. HTTPS automático (Caddy).
- Deploy: `SERVIDOR=ubuntu@137.131.173.138 sh scripts/servidor/deploy.sh` (envia o HEAD commitado + `~/.granjex/producao.env`; migrations rodam sozinhas; recria site/caddy/mosquitto). Backup diário 03:30 no servidor (14 dias); backup manual: `sudo /opt/granjex/bin/backup.sh`. `APP_ENV=staging` (cobrança de teste).
- Admin da plataforma: `fbds.neto@gmail.com`. **SMTP não configurado** (convites saem como link para WhatsApp). IA: provedor Google Gemini (chave no banco).
- Última versão publicada: `7e316a1` (31/12). Commits posteriores ainda **não** estão no servidor.

### Fichas da integradora (fotos de 30/12, Seara/JBS) — Ondas A a C2 (D102–D139)
Alojamento com origens/recebimento/GTA de entrada; mortalidade nos 4 tipos da ficha e grade semanal; ração com NF, movimentos e balanço; pesagem programada; água/hidrômetro, cloro+pH, medicamentos, produtos químicos, aba Ambiente; visita técnica (19 itens), orientações, fechamento/ciências; **PDF "Ficha do lote" (4 páginas)** com identidade Granjex (D140) em todos os PDFs; completude da ficha e alerta; foto de anotação com novos tipos. Revisão visual por prints em `docs/refatoracao/telas-granjex/fichas/`.

### Dados reais carregados em produção (31/12)
- Cooperativa **JBS** (gestor: técnico Gustavo). Técnico **Gustavo Borges Batista** — login `gustavo@jbs.com.br` (senha provisória passada ao usuário; trocar no 1º acesso).
- Cooperada **Maria de Lourdes do Nascimento Sousa** — login `fazendasaofrancisco.jacui@gmail.com`, convite (link) para ela criar a senha, válido até 14/01/2027.
- Granja Sítio Bicudos (Jacuí/MG), Aviário 1, **lote 2609** (alojamento 10/12/2026; chegada 11/12 02:30): 5 origens (18.640), recebimento, 14 vacinas, e-GTA PR 167292 AF, mortalidade semanas 1–3, 3 pesagens, 3 visitas + 7 orientações. Script: scratchpad `carga-sitio-bicudos.mjs` (não versionado).
- A conferir: mortalidade natural da semana 1 (lido 271, papel diz 239); uniformidade/aspecto "RG6" ficaram em branco.

### APK
`C:\Users\fbdsn\Documents\granjex-apk\granjex-2026-12-31.apk` (aponta para https://app.granjex.com.br; assinado com chave de debug). Gerar de novo: `cd flutter_app && flutter build apk --release --dart-define=API_BASE_URL=https://app.granjex.com.br/api/v1`.

### Primeiro uso real (02/01/2027) — retorno negativo e trabalho em andamento
Produtor achou o app confuso: telas com informação demais; usa no dia a dia só **receber ração, pesagem e mortalidade**; pesagem exige rolar até o peso; **botão + atrás da barra do Android**; **fonte grande do celular embola botões e rótulos**; chat de IA "parece demo".
- **Feito (commit `50ca7f1`, não publicado):** IA/chat corrigido — Gemini 3 cortava as respostas pelo "raciocínio" (agora mínimo; limites 8192 tokens/45 s via migration 001150); assistente com memória e dados dos últimos 7 dias; erros claros; atalho "Assistente de IA" em Mensagens; IA de campo escondida do produtor (D141).
- **Em andamento (ver commit `wip:` mais recente):** simplificação para o produtor — áreas seguras do Android (FAB/Salvar), início com 3 ações grandes, formulários que abrem no campo principal, menos densidade, suporte a fonte grande (textScaler até 2.0) com testes; prints em `docs/refatoracao/telas-granjex/produtor-simples/`.

### Próximos passos
1. Terminar e revisar (prints celular + fonte grande) a simplificação do produtor.
2. Publicar no servidor (deploy) e gerar APK novo; testar com o produtor.
3. Escolher serviço de e-mail (SMTP) e configurar SPF/DKIM.
4. Segurança do servidor: fail2ban, desligar rpcbind, bloquear root por SSH; backups fora do servidor.
5. Chave de assinatura própria do APK (para Play Store).
6. Técnico sem tela para editar e-mail do cooperado e nº do aviário depois do cadastro.
7. Validar com a integradora/veterinário as regras assumidas (D104, D111, D113, D116, faixas de conforto/pH/cloro, limiares do recebimento, alerta de 7 dias).

### Retomada da simplificação do produtor (commit `f6128bb`, wip, D142)
Pronto: áreas seguras (AppShell, `core/widgets/area_segura.dart`), início com 3 ações (`core/widgets/acoes_diarias.dart`), formulários de pesagem/mortalidade/ração abrindo no campo principal com Salvar fixo, detalhe do lote enxuto para produtor no celular (`utils/visao_produtor.dart`), teto de fonte 1,6 (`kEscalaTextoMaxima`). analyze limpo; `test/features/lote_detail` 198/198. Prints por teste de widget em `docs/refatoracao/telas-granjex/produtor-simples/` (pesagem, mortalidade, receber ração, normal e fonte grande).
Falta:
1. `flutter test --no-pub -j 1 test/features/home`; depois `test/core/navigation/router_navigation_test.dart test/core/widgets/lote_card_test.dart` (um por vez).
2. Prints do início, do detalhe do lote e do + aberto (e2e `17-telas-produtor-simples.spec.ts` com `E2E_WORKERS=1`, ou estender `test/screenshots/produtor_simples_screenshots_test.dart`) e revisar com fonte normal e grande.
3. Mortalidade com fonte grande: 4º contador colado no rodapé; explicar "ficha 21 dias" x "20 dias" na pesagem.
4. Fechar o commit wip, publicar (deploy) e gerar APK novo.

## Continuação (2027-01-02, tarde)

- Cabeçalho do lote compacto para o produtor no celular (4c4782e): 3 linhas com fonte grande; Resumo sem o + flutuante, trocado por "Outros registros".
- Push feito, backup banco-20270102-1001, servidor atualizado para 4c4782e (site, app e /health = 200).
- APK atual: `C:\Users\fbdsn\Documents\granjex-apk\granjex-2027-01-02b.apk` (aponta para https://app.granjex.com.br/api/v1). APKs antigos apagados. Ainda não testado em celular real.

### Próximo tema: primeiro uso do produtor novo (onboarding)

Diagnóstico (código atual):
- Não existe tour, tela de boas-vindas nem assistente de primeiros passos.
- Produtor recém-cadastrado cai no início com "Nenhum lote ativo → Novo lote". O assistente de alojamento pede um galpão, mas a lista vem vazia e não há aviso nem atalho para cadastrar granja/galpão (`novo_lote_screen.dart`, dropdown de galpão).
- A lista de granjas tem estado vazio ("Cadastre sua primeira granja"), mas o produtor não é levado até ela.
- Proposta em discussão: assistente "Começar" (granja → galpão → lote, telas curtas) que aparece enquanto faltar algum passo; dicas curtas de 1 vez nas 3 ações do dia; lote de demonstração opcional; ajuda por WhatsApp. Aguardando decisão do usuário.
