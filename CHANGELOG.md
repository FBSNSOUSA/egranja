# Changelog

Todas as mudanças relevantes do Granjex ficam neste arquivo. O formato segue o [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/) e o projeto usa [Versionamento Semântico](https://semver.org/lang/pt-BR/).

## [Não lançado]

### Alterado

- O produto passa de **eGranja** para **Granjex**, plataforma de gestão de granjas; o módulo atual, de frango de corte, é o **Granjex Corte**. O nome novo aparece nos e-mails (assunto e remetente), nos PDFs, nas notificações, nos textos de WhatsApp, no aviso de privacidade e na documentação da API.
- As contas de teste do ambiente de desenvolvimento passam de `@egranja.dev` para `@granjex.dev` (veja `docs/refatoracao/CREDENCIAIS_TESTE.md`); o remetente padrão de e-mail do exemplo de configuração passa a ser `nao-responda@granjex.dev`.
- Mensagens de erro da API, e-mails e PDFs ganham a acentuação correta em português (por exemplo, "Linhagem sem curva de referência"). Códigos de erro e nomes de campos JSON não mudam.
- Não mudam: módulo Go, binários, containers, volumes, banco, tópicos e variáveis de ambiente (identificadores internos continuam com o prefixo `egranja`).

## [2.0.0] - 2026-12-04

Refatoração completa da v1 (commit `1337619`). Não há migração de dados nem retrocompatibilidade de API: o eGranja não tinha usuários nem ambiente (D70). Detalhes em `docs/refatoracao/RELATORIO_FINAL.md` e `docs/adr/`.

### Adicionado

**Plataforma e segurança**
- Papel `admin`, autorização central por cadeia de recursos (`internal/authz`) e testes de acesso indevido (BOLA).
- JWT de acesso de 30 minutos, refresh rotativo com revogação, logout no servidor, ticket de uso único para WebSocket e rate limit por rota.
- Golang-migrate com schema consolidado (23 migrations), `cmd/seed` e `make seed-dev` só em desenvolvimento.
- Logs estruturados (slog), formato de erro `{"error":{code,message,details}}`, `/ready` com versão do schema.

**Domínio zootécnico**
- Indicadores calculados na data da última pesagem, com projeção separada.
- Fechamento de lote transacional com romaneios, sobra de ração transferível e bloqueio por carência de medicamento.
- Pesagem ave a ave (CV e uniformidade) ou em grupo, em gramas.
- Lista única de causas de mortalidade e eliminação; fuso por granja; curva de benchmark interpolada.

**Offline-first**
- Drift no app, fila de operações idempotente, tombstones, push e pull por delta (`/sync/push`, `/sync/pull`).

**Integrações**
- Upload real em storage S3 com URL pré-assinada e autorização por lote.
- Central de notificações com WebSocket, push por ntfy e e-mail.
- IoT: gateways com API key, sensores, alertas com histerese, leituras particionadas e agregados horários.
- WhatsApp por deep link e adaptador opcional da Cloud API oficial (desligado por padrão).
- PDF do relatório de fechamento.

**IA**
- Registro de Provedores de IA (compatível com OpenAI, Anthropic e Gemini) com ordem, fallback, circuit breaker, chaves cifradas, uso e auditoria, e telas de administração.
- Registro por voz com confirmação antes de gravar.
- Microsserviço `inference/` de IA de campo (cama, peso por câmera, som), com rotulagem, precisão medida e alertas, marcado Beta.

**Mapa de tempo**
- Mapa com nuvens (NASA GIBS), precipitação, temperatura, umidade e vento, linha do tempo e alerta de aproximação de chuva e calor.

**LGPD**
- Aviso de privacidade versionado, consentimentos específicos, exportação e exclusão de conta, visitantes mascarados e jobs de retenção.

**Operacional**
- Caixa geral, importação de NF-e, simulador de resultado, tarefas da equipe, cloro e higienização da água, controle de pragas, ciclo e vazio sanitário, romaneio, PDF de auditoria sanitária.
- Modo terminal para tablet com PIN do operador e permissão `operador`.
- Dashboard e comparativo entre granjas, predição de peso e anomalias.
- Sanidade: GTA, biosseguridade, vacinas programadas e trilha de auditoria.

**DevOps e documentação**
- Compose de desenvolvimento com versões fixas e portas em `127.0.0.1`, Makefile, `scripts/dev.sh` e `scripts/go.sh`.
- CI com Go 1.24 e Flutter 3.38.5.
- `docs/api/openapi.yaml` (OpenAPI 3.1), 14 ADRs, `docs/sync.md`, `docs/notificacoes.md`, `docs/especificacao-v2-delta.md` e `docs/refatoracao/RELATORIO_FINAL.md`.

### Alterado

- O Flutter passa a ser o único cliente (mobile e web, com administração).
- A "blockchain" passou a se chamar trilha de auditoria; a verificação recalcula os hashes e a inclusão é serializada.
- O envio de push saiu do Firebase Cloud Messaging para o ntfy.
- O assistente de IA deixou de depender só do Gemini e passa pelo registro de provedores.
- A CA usa ração consumida sobre peso vivo total (como na especificação); os endpoints seguem o código quando divergem da especificação (D29).
- O README, o `SUBIR_AMBIENTE.md` e a documentação foram reescritos.

### Removido

- Aplicativo React Native (`mobile/`) e dashboard React (`web/`), preservados na tag local `legacy/react-native-web`.
- Firebase Cloud Messaging.
- Seed dentro das migrations.
- Binário `backend/server` do versionamento (o histórico não foi reescrito).

### Corrigido

- Rotas com recurso filho sem checagem de dono (SEC-002, SEC-009, SEC-010).
- Segredo JWT padrão, tokens longos e JWT na URL do WebSocket (SEC-003, SEC-004, IOT-003).
- Upload que descartava o arquivo (ARQ-009, INT-001).
- Portas e credenciais padrão do Postgres, MinIO e Mosquitto (SEC-007, SEC-008).
- Indicadores calculados com data e consumo inconsistentes (DOM-001 a DOM-003).

### Segurança

- Postgres, MinIO e Mosquitto escutam só em `127.0.0.1`; Mosquitto exige usuário e senha com ACL por gateway.
- Fotos, áudios e imagens exigem consentimento; EXIF é removido pela IA de campo e voz humana é descartada.

### Limitações conhecidas

APNs/iOS, radar de solo e raios, curvas de benchmark por sexo, limiares a validar pelo veterinário, modelos heurísticos da IA de campo, Open-Meteo e OSM públicos só em desenvolvimento, habilitação de veterinário só por SQL e login por PIN do terminal exigindo rede. Lista completa em `docs/refatoracao/RELATORIO_FINAL.md`.

## Anteriores

A v1 (backend Go, app React Native, dashboard React e app Flutter paralelo, conforme a especificação v4.0) não teve changelog.
