# Diagnóstico — Arquitetura, Backend Go e PostgreSQL (eGranja)

Personas: **2. Arquiteto de Software**, **5. Engenheiro Backend Go Sênior**, **9. DBA PostgreSQL**
Fase: 1 (diagnóstico, somente leitura). Análise **estática**: Go não está instalado e o Docker não estava rodando, então nada foi compilado nem executado. Toda afirmação traz `arquivo:linha` ou um comando reproduzível.
Regra adicional do usuário (recebida durante a análise): **toda dependência nova deve ser open source ou auto-hospedável**, com uma exceção: provedores de IA podem ser pagos desde que passem pelo **Registro de Provedores de IA** configurável (ADR-011). A seção 4 trata disso.

---

## 0. Inventário rápido (medido)

| Item | Valor | Como medir |
|---|---|---|
| Backend Go | 129 arquivos .go, 11 `_test.go` com 96 `func Test` | `grep -c '^func Test'` por arquivo |
| Flutter `lib/` | 214 arquivos, ~41,8 mil linhas (sem `.g.dart`/`.freezed.dart`) | `find … | wc -l` |
| RN `mobile/src` | 63 arquivos, ~24,3 mil linhas | idem |
| Web `web/src` | 25 arquivos, ~3,1 mil linhas | idem |
| Migrations | 001_initial (491 linhas), 002_seed, 003_granja_colaboradores | `backend/migrations/` |
| AutoMigrate | **não é usado** (nenhuma ocorrência). As migrations SQL mandam, mas são aplicadas à mão | `grep -rn AutoMigrate backend` → vazio |
| Transações GORM | **1** em todo o backend (`repository/pesagem_repository.go:27`) | `grep -rn "Transaction(\|Begin()"` |
| `context.Context` nos repositories | **0** ocorrências | `grep -rn "context.Context\|WithContext" internal/repository` |
| Binário versionado | `backend/server`, 60.161.523 bytes, **ELF Linux**, entrou no commit `1337619` (o último), já está em `origin/main`. O `.gitignore` não cobre `backend/server` | `git ls-files backend/server`; `git log -- backend/server`; `od -c` → `177 E L F` |

**go.mod × imports:** todo import de terceiros (`gin`, `gorm`, `postgres`, `jwt/v5`, `gorilla/websocket`, `paho.mqtt`, `robfig/cron/v3`, `zap`, `validator/v10`, `universal-translator`, `uuid`, `godotenv`, `x/crypto`, `x/time`, `firebase/v4`, `google.golang.org/api`, `google.golang.org/genai`, `testify`) aparece no `require` de `backend/go.mod`. Nenhum import aponta para um pacote interno inexistente. Divergências:
- O README fala em `generative-ai-go`, mas o código usa `google.golang.org/genai v1.49.0` (`go.mod:19`, `service/ia_service.go`).
- `go.mod:3` exige `go 1.24.0`, o CI usa `GO_VERSION: "1.22"` (`.github/workflows/ci.yml:10`) e o README diz "Go 1.22+".
- O build não pôde ser verificado (Go ausente).

---

## 1. Arquitetura atual

### 1.1 Diagrama atual (como o código está hoje)

```mermaid
flowchart LR
  subgraph Clientes
    FL[Flutter app<br/>mobile + web<br/>Drift / Riverpod]
    RN[React Native / Expo<br/>WatermelonDB<br/>OBSOLETO? ainda no CI]
    WEB[Dashboard React 19<br/>Vite / React Query]
  end

  subgraph Backend["backend (1 processo Go, estado em memória)"]
    MW[Gin: Recovery, requestLogger*, CORS,<br/>RateLimiter em memória, JWT]
    H[~30 handlers<br/>regra de negócio + autorização<br/>+ acesso direto a repos]
    S[services parciais<br/>indicadores, alertas, relatório,<br/>IA, clima, blockchain, MQTT]
    R[repositories GORM concretos<br/>sem context, sem interface]
    HUB[WebSocket Hub<br/>map em memória]
    SCH[cron scheduler<br/>3 tarefas STUB]
    MQ[cliente MQTT<br/>insert síncrono por leitura]
    SYNC[/sync STUB/]
    UP[/upload STUB<br/>descarta o arquivo/]
  end

  PG[(PostgreSQL 15<br/>migrations manuais)]
  MOS[(Mosquitto<br/>anônimo em dev)]
  MINIO[(MinIO<br/>NÃO usado pelo backend)]
  GEM[[Gemini API]]
  FCM[[Firebase FCM<br/>inicializado e não usado]]
  OM[[Open-Meteo]]
  WA[[WhatsApp<br/>NÃO integrado: só grava histórico]]

  FL -- REST /api/v1 + WS --> MW
  RN -- REST --> MW
  WEB -- REST --> MW
  MW --> H
  H --> S
  H --> R
  S --> R
  H --> HUB
  H --> SYNC
  H --> UP
  R --> PG
  MQ --> R
  MOS --> MQ
  S --> GEM
  S --> OM
  S -.-> FCM
  H -.-> WA
```

\* o `requestLogger` grava a query string, inclusive o `?token=` do WebSocket (GO-012).

### 1.2 Papel de cada cliente (diagnóstico)

| Cliente | Situação | Evidência | Recomendação |
|---|---|---|---|
| `flutter_app/` | Cliente principal. Commit `22f55d0` "migra app mobile React Native para Flutter completo" (+50 mil linhas). Roda em mobile e web | `git log`; `flutter_app/lib/core/sync/sync_service.dart` | **Manter como único app de campo** (mobile + PWA/web do produtor e do técnico) |
| `mobile/` (RN) | Substituído pelo Flutter, mas ainda roda no CI (`ci.yml:88,115`), e o Flutter **não** roda | `.github/workflows/ci.yml` | **Aposentar**: congelar, mover para uma tag/branch `legacy-rn` e tirar do CI. Decisão do usuário |
| `web/` (React) | 25 arquivos com o subconjunto de leitura (dashboard, lotes, IoT, clima, produtores, relatórios). A especificação 4.17 o define como painel de **administradores e integradoras**, e a 9.6 põe ali as páginas da Integradora | `especificacao:483-498`, `:1896-1932` | **Manter, com papel restrito**: back-office/consolidado (técnico, admin, futura Integradora). Não duplicar telas operacionais do Flutter web. Decisão do usuário |

### 1.3 Camadas no backend: o que existe de fato

- **Handlers falam direto com repositories** na maioria dos módulos (pesagem, mortalidade, ração, água, checklist, mensagens, financeiro, sanidade, colaboradores, granjas, galpões). Só nove services existem, e vários são helpers de cálculo. Exemplo: `cmd/server/main.go:105-136` injeta repos nos handlers.
- **Regra de negócio dentro de handler:** finalização de lote (`handler/lote_handler.go:240-296`), resumo financeiro com cálculo de margem (`handler/financeiro_handler.go:285-336`), montagem do GTA (`handler/sanidade_handler.go:586-620`), cálculo de aves vivas/último peso por lote (`handler/lote_handler.go:358-393`).
- **Autorização duplicada em pelo menos 6 lugares, com regras diferentes:** `handler/pesagem_handler.go:244` (`getLoteAutenticadoHelper`, usado por 45 rotas), `handler/lote_handler.go:300`, `handler/ia_handler.go:250`, `handler/blockchain_handler.go:210`, `handler/ws_handler.go:119-134`, `handler/alerta_handler.go:75`, `handler/sanidade_handler.go:58`, `handler/clima_handler.go:131`, `handler/iot_handler.go:227`.
- **Services recebendo `*gorm.DB` ou acessando o DB por fora:** `service/ia_service.go:119` (parâmetro `db *gorm.DB`, que nem é usado), `service/relatorio_service.go:286` via `LoteRepository.DB()` (`repository/lote_repository.go:26`), `handler/sync_handler.go:15`.
- **Sem interfaces:** todo construtor recebe `*repository.XRepository` concreto, o que impede teste unitário com mock. Por isso os testes existentes reimplementam a lógica (GO-018).

### 1.4 O backend absorve o módulo Integradora (seção 9) sem reescrita?

**Parcialmente. Não sem refatorar antes a autorização.**

O que já ajuda (conforme `especificacao:1599-1609`): prefixo `/api/v1`, `tecnico_produtores`, `granjas` independentes, claim `tipo` no JWT, tabelas financeiras.

O que impede:
1. **Não existe uma camada central de autorização ou escopo.** A visibilidade hierárquica (integradora → núcleo → supervisor → técnico → produtor) exigiria mexer nos 45 call sites de `getLoteAutenticadoHelper` e nos outros 8 helpers. Hoje as regras já divergem entre si (GO-003, GO-004).
2. **Repositórios filtram por `usuario_id` direto** (`repository/lote_repository.go:70,109,140,154`). Não há um "escopo de dados" injetável (lista de produtores visíveis).
3. **`usuarios.tipo` tem um CHECK fixo** (`migrations/001_initial.sql:21-22`) e o middleware compara strings (`middleware/auth.go:128`). A especificação já prevê um ALTER, o que é aceitável.
4. **Estado em memória** (hub WS, rate limiter) e scheduler stub. Broadcast e programação de abates (9.4) precisam de jobs reais e de fan-out entre instâncias.
5. **Remuneração em `float64`** (DB-006). Um motor de fórmulas de pagamento (9.4) exige `numeric`/decimal de ponta a ponta.

Conclusão: com a refatoração da Onda 3 (ADR-002 Policy/Scope + ADR-003 services com interfaces), a Integradora vira **um módulo aditivo** (`internal/integradora/...`, rotas `/api/v1/integradora`, tabelas novas e FK opcional `granjas.integradora_id`), sem reescrita. Sem essa refatoração, entra como mais uma camada de `if tipo == ...` espalhada pelos handlers.

---

## 2. Arquitetura alvo

### 2.1 Diagrama alvo (com a regra OSS/auto-hospedável)

```mermaid
flowchart LR
  subgraph Clientes
    FL[Flutter mobile + web<br/>produtor / técnico<br/>flutter_map + OSM]
    WEB[React back-office<br/>técnico / admin / futura Integradora]
  end

  subgraph API["backend Go (stateless, N instâncias)"]
    direction TB
    MW2[middleware: JWT access-only, CORS restrito,<br/>trusted proxies, request-id, logs sem segredos]
    POL[Policy/Scope<br/>quem vê o quê:<br/>owner, colaborador, técnico vinculado,<br/>futuro: núcleo/integradora]
    HD[handlers finos<br/>bind + validate + map DTO]
    SV[services de domínio<br/>Lote, Registro diário, Finalizar,<br/>Sync, Financeiro, Sanidade, Alertas]
    PORTS[[interfaces/ports<br/>Repo*, LLM, Push, Storage,<br/>Weather, Messaging]]
    RP[repositories GORM<br/>WithContext + Tx unit-of-work]
    HDD[handlers finos]
  end

  subgraph Workers["worker (mesmo binário, outro comando)"]
    JOB[jobs: alertas, clima, IA proativa,<br/>retenção IoT, envio de mensagens<br/>fila em Postgres: River/pgqueue]
    ING[ingestão MQTT<br/>shared subscription + batch insert]
  end

  PG[(PostgreSQL 15+<br/>golang-migrate/goose<br/>iot_readings particionada)]
  MOS[(Mosquitto<br/>auth + ACL por galpão)]
  OBJ[(Object storage S3-compatível OSS<br/>MinIO AGPL ou Garage/SeaweedFS)]
  subgraph AIREG["internal/ai — Registro de Provedores de IA (ADR-011)"]
    direction TB
    ROUTER[Router por capacidade<br/>texto · visão · áudio · embeddings<br/>ordem + fallback + circuit breaker<br/>escopo global / granja / cliente]
    TPL[templates de prompt versionados<br/>minimização de dados]
    ADP[[adaptadores: OpenAI-compatível<br/>OpenAI, Azure, Groq, OpenRouter, DeepSeek,<br/>Ollama, vLLM, LM Studio · Anthropic · Gemini]]
    AIT[(ai_providers · ai_provider_routes<br/>ai_usage_log · ai_config_audit<br/>chaves cifradas)]
  end
  LLM[[Provedores de IA<br/>pagos ou auto-hospedados]]
  PUSH[[Push OSS<br/>ntfy / UnifiedPush<br/>APNs só se houver iOS]]
  OMS[[Open-Meteo<br/>auto-hospedável]]
  MSG[[Mensageria: e-mail SMTP OSS<br/>WhatsApp Cloud API opcional<br/>atrás de adapter]]
  PGL[(LISTEN/NOTIFY ou Redis OSS<br/>fan-out do WebSocket)]

  FL --> MW2
  WEB --> MW2
  MW2 --> HD --> POL --> SV --> PORTS
  PORTS --> RP --> PG
  PORTS --> ROUTER
  ROUTER --> TPL
  ROUTER --> ADP --> LLM
  ROUTER --> AIT
  AIT -.-> PG
  PORTS --> PUSH
  PORTS --> OBJ
  PORTS --> OMS
  PORTS --> MSG
  SV <--> PGL
  MOS --> ING --> PG
  JOB --> PORTS
```

Princípios: (1) handler só traduz HTTP; (2) toda leitura e escrita passa por `Policy.Can(user, action, resource)` e `Scope.LotesVisiveis(user)`; (3) operações compostas em `service` dentro de uma transação; (4) integrações externas atrás de interfaces, com timeout e circuit breaker, implementação OSS por padrão; (5) processo API sem estado, com jobs em um worker separado; (6) schema versionado por ferramenta de migração.

### 2.2 ADRs propostos (curtos)

| ADR | Decisão | Motivo | Alternativas descartadas |
|---|---|---|---|
| **ADR-001** Clientes | Flutter é o único app de campo (mobile + web). `mobile/` (RN) é aposentado. `web/` React fica como back-office/consolidado, sem telas operacionais duplicadas | Três apps hoje para um time pequeno; o Flutter já cobre o RN (commit `22f55d0`); a especificação 4.17/9.6 reserva o web para admin e Integradora | Manter os três (custo triplo); fundir o web no Flutter web (perde o React já pronto para o back-office). **Depende do usuário** |
| **ADR-002** Autorização central | Pacote `internal/authz` com `Policy` e `Scope` (owner / colaborador editor-visualizador / técnico vinculado; extensível para núcleo e integradora). Middleware de rota carrega o recurso e checa a ação. Repositórios de recurso-filho sempre filtram por `lote_id` | Fecha BOLA (GO-002/003/004) e prepara a Integradora (seção 9) | Continuar com helpers por handler |
| **ADR-003** Camadas e DI | handler → service → repository, com **interfaces definidas no consumidor** (service). `cmd/server` vira um composition root dividido em `wire.go`/`routes.go`. Regra de negócio sai dos handlers | Testabilidade, transações em operações compostas | DI por framework (wire/fx) é opcional; DI manual basta |
| **ADR-004** Migrations | Adotar **golang-migrate** (MIT) ou **goose** (MIT), com tabela de versão, migrações `NNNN_*.up/down.sql` e execução no startup (flag) ou em job de deploy. Separar seed de dev (`seeds/dev/`) de migração. **Nunca editar 001–003**: criar 004+ | Hoje é manual e não idempotente (DB-002), com seed de credenciais em migração (DB-003) | AutoMigrate do GORM (não versiona, não faz down, esconde divergências) |
| **ADR-005** Sync offline | Contrato único `/sync` push+pull: operações com `client_op_id` (UUIDv7 gerado no cliente) idempotente via UNIQUE; pull por `updated_at > cursor` com `deleted_at` (tombstones); relógio do servidor; transação por operação | O endpoint atual é stub e o contrato diverge do Flutter (ARQ-001) | Replay de REST individual (duplica em retry) |
| **ADR-006** IoT em Postgres | `iot_readings` particionada por mês (RANGE em `ts`), PK `(galpao_id, sensor_tipo, ts)`, BRIN em `ts`, retenção de 90 dias brutos + rollup horário + tabela `iot_latest` (upsert). Ingestão em batch no worker, com shared subscription MQTT | Crescimento linear sem retenção (DB-008); duplicação ao escalar instâncias (ARQ-006) | TimescaleDB: o core é Apache-2.0, mas compressão e retenção automática estão sob a Timescale License (TSL, não OSI). Só usar se aceitarem a TSL; senão, particionamento nativo + pg_partman (PostgreSQL License) |
| **ADR-007** Tempo real escalável | Hub WS com fan-out via **Postgres LISTEN/NOTIFY** (sem dependência nova) ou Redis OSS (BSD até 7.2; Valkey, BSD, a partir daí). Remover `CheckOrigin: true` | Hoje o estado fica em memória e a API só roda em uma instância | Sticky sessions (frágil) |
| **ADR-008** Integrações OSS por padrão | Toda integração **não-IA** atrás de uma interface (`Push`, `Storage`, `Weather`, `Messaging`), com a implementação OSS/auto-hospedada como padrão. Provedores proprietários só como adapter opcional, desligado por config. **IA é a exceção, regida pelo ADR-011** | Regra do usuário; testabilidade; custo e LGPD | Acoplar ao SDK do fornecedor (como hoje, em `notificacao_service.go`) |
| **ADR-009** Dinheiro e tempo | Dinheiro em `numeric(14,2)` no DB e `shopspring/decimal` (MIT) ou centavos `int64` em Go; datas e horas em `timestamptz` (UTC no servidor), `date` para dias de manejo, com fuso da granja explícito | DB-006, DB-007, GO-019 | float64; `timestamp` sem fuso |
| **ADR-010** Jobs | Fila e jobs em Postgres com **River** (MPL-2.0) ou tabela + `SKIP LOCKED`, em um worker separado (`cmd/worker`) | Scheduler atual é stub (ARQ-008); envio de push e mensagens precisa de retry e idempotência | Cron em memória dentro da API |
| **ADR-011** Registro de Provedores de IA | Pacote de domínio `internal/ai` com: (a) interface `Provider` por capacidade (`Chat`, `Vision`, `Transcribe`, `Embed`) e `TestConnection`; (b) adaptadores `openai_compat` (OpenAI, Azure OpenAI, Groq, OpenRouter, DeepSeek, Ollama, vLLM, LM Studio), `anthropic` e `gemini`, implementados com `net/http` (sem SDK obrigatório); (c) `Router` que resolve a lista ordenada de provedores da capacidade no escopo mais específico (granja > cliente > global) e faz fallback em timeout, 5xx, 429, cota ou custo estourado, com circuit breaker por provedor (`sony/gobreaker`, MIT); (d) templates de prompt versionados (`internal/ai/prompts/*.tmpl`, com `version`) e um montador de contexto mínimo; (e) persistência: `ai_providers` (nome, adaptador, base_url, modelo, `api_key_enc` cifrada com AES-GCM e chave mestra fora do banco, `api_key_last4`, capacidades `text[]`, timeout_ms, max_tokens, limite de custo mensal, `externo bool` para aviso LGPD, ativo), `ai_provider_routes` (capacidade, escopo_tipo, escopo_id, ordem, provider_id), `ai_usage_log` (provider, modelo, capacidade, latência, tokens in/out, custo estimado, sucesso, `fallback_de`, request_id; particionada por mês), `ai_config_audit` (quem, quando, diff sem segredos); (f) API `/api/v1/admin/ai/*` só para administrador, e a chave nunca é devolvida depois de salva. Substitui `service/ia_service.go` e a tabela `ia_interacoes` vira histórico de conversa, desacoplado do provedor | Atualização do usuário: provedores pagos permitidos desde que passem pelo registro; elimina o acoplamento ao Gemini (`ia_service.go:38-70`, modelo default em `config.go:90` e `001_initial.sql:422`); fallback e custo observáveis; o escopo por granja/cliente prepara a Integradora sem implementá-la | Gemini fixo (hoje); só LLM auto-hospedado (substituído por esta decisão: Ollama/vLLM continuam como provedores cadastráveis via `openai_compat`); gateways de terceiros como LiteLLM (MIT, Python) num serviço separado: viável, mas acrescenta mais um runtime, e o registro precisa estar no domínio para escopo por granja e auditoria |

---

## 3. Achados

Formato da tabela do prompt. Esforço: P (≤1 dia), M (2–5 dias), G (>1 semana). Achados que tocam AppSec ou Sync estão marcados **[↔SEC]** ou **[↔SYNC]** para deduplicar na consolidação.

### 3.1 Arquitetura (ARQ)

| ID | Persona | Severidade | Local | Evidência | Impacto | Correção proposta | Esforço |
|---|---|---|---|---|---|---|---|
| ARQ-001 [↔SYNC] | Arquiteto | **Crítica** | `backend/internal/handler/sync_handler.go:75-95`; `flutter_app/lib/core/sync/sync_service.dart:123-145` | O handler só faz log e devolve `status: "success"` para toda operação ("Por simplicidade, registramos que a operacao foi recebida", linhas 82-84). O contrato também diverge: o backend espera `{"operacoes":[{tipo,acao,lote_id,dados,timestamp,client_id}]}`, o Flutter envia `{"operations":[{id,method,url,data,created_at}]}` e lê `results/synced/failed/operationId/success`, campos que o backend não devolve | Qualquer cliente que siga o contrato do backend **perde os dados** com a confirmação de sucesso. O Flutter recebe 400 (`binding:"required,min=1"` em `operacoes`) e cai no replay individual (`sync_service.dart:180+`), sem chave de idempotência. Um timeout após o commit gera registro duplicado | Implementar o ADR-005: `SyncService` com transação por operação, `client_op_id` UNIQUE, roteamento para os services de domínio e resposta por operação. Alinhar um contrato único (OpenAPI) com o Flutter | G |
| ARQ-002 | Arquiteto | Alta | `handler/pesagem_handler.go:244-276` e mais 8 helpers (seção 1.3) | Nove implementações de "o usuário pode acessar este lote/galpão/granja", com regras diferentes (ver GO-003/GO-004) | Brechas e bloqueios indevidos; cada nova rota copia um helper; inviabiliza a Integradora sem reescrita | ADR-002: `internal/authz` (Policy + Scope) aplicado por middleware de rota; testes de tabela por papel × rota | M |
| ARQ-003 | Arquiteto | Média | `cmd/server/main.go:103-136`; `handler/lote_handler.go:240-296`, `handler/financeiro_handler.go:285-336`, `handler/sanidade_handler.go:586-620` | Handlers recebem repos concretos e concentram regra de negócio; o service existe só para alguns módulos | Regra duplicada entre handlers (aves vivas está em `lote_handler.go:378`, `financeiro_handler.go:309`, `sanidade_handler.go:599`, `tecnico_handler.go:91`); impossível testar sem banco | ADR-003: extrair `LoteService.Finalizar`, `FinanceiroService.Resumo`, `SanidadeService.GTA`, `LoteQueryService` (projeção com aves vivas/último peso) | G |
| ARQ-004 | Arquiteto | Média | todos os construtores em `internal/handler/*.go` e `internal/service/*.go` | Nenhuma interface de repository ou integração; o `NotificacaoService` (`service/notificacao_service.go:17-20`) é a única interface | Testes não conseguem isolar a lógica (ver GO-018); trocar fornecedor (regra OSS) exige editar services | Interfaces no consumidor; adapters para Gemini/LLM, push, storage e clima | M |
| ARQ-005 | Arquiteto | Média | `.github/workflows/ci.yml:88,115` (RN no CI); ausência de job Flutter; `mobile/`, `web/` | Três clientes; o CI testa o RN (obsoleto) e não testa o Flutter (principal) | Esforço gasto no cliente errado; regressões do Flutter sem rede de proteção | ADR-001; CI com `flutter analyze/test`; arquivar o RN | P |
| ARQ-006 | Arquiteto | Média | `internal/websocket/hub.go:15-36`; `middleware/rate_limit.go:19-24`; `service/mqtt_service.go:56,88-89` | Hub e rate limiter guardam estado em memória. O cliente MQTT usa um ClientID único por processo e uma assinatura normal QoS 1 em `egranja/+/+/sensors` | Com 2+ instâncias: chat não chega a quem está em outra instância, o rate limit se multiplica e **cada instância grava a mesma leitura IoT** (duplicação) | ADR-007 (LISTEN/NOTIFY); `$share/egranja/...` (MQTT 5 / Mosquitto ≥2) ou ingestão só no worker; rate limit no proxy ou em Postgres/Redis | M |
| ARQ-007 | Arquiteto | Média | `migrations/001_initial.sql:21-22`; `repository/lote_repository.go:70,109,140,154`; `middleware/auth.go:21-25` | Sem escopo de dados injetável; filtros por `usuario_id` direto no repository; claims sem organização | O módulo Integradora (seção 9) exigiria tocar dezenas de arquivos | ADR-002 com `Scope` (lista de produtores visíveis) passado ao repository; reservar o claim `org_id` opcional | M |
| ARQ-008 | Arquiteto | Alta | `service/scheduler_service.go:79-123`; `cmd/server/main.go:85-86`; `service/mqtt_service.go:163-172` | As 3 tarefas do cron são stubs ("A implementacao real buscaria…"). O `notificacaoService` é criado e descartado (`_ = notificacaoService`). Alertas IoT só vão para o log. Alertas zootécnicos só são calculados quando alguém abre a tela (`service/alerta_service.go:112-153`) | Requisito de alertas automáticos e push (espec. 4.10) **não funciona**; clima e IA proativa não rodam | ADR-010: worker com jobs reais (alertas por lote ativo, clima por granja, retenção IoT), persistência de alertas (tabela `alertas` com estado), envio por adapter de push OSS | G |
| ARQ-009 | Arquiteto | Alta | `service/upload_service.go:80-118`; `handler/whatsapp_handler.go:177-200` | O upload devolve `/media/fotos/<uuid>` mas descarta o arquivo (`io.Copy(io.Discard, file)`), e o MinIO do compose nunca é usado. O "enviar WhatsApp" grava `Status: "enviado"` sem enviar nada | Fotos e áudios do chat e da mortalidade **se perdem** com URL quebrada; o usuário acredita que o relatório foi enviado | Implementar o adapter de storage S3-compatível (OSS, ADR-008) com URL pré-assinada; WhatsApp como adapter opcional com status real (`pendente/enviado/falha`) e fila | M |
| ARQ-010 | Arquiteto | Baixa | `README.md:44,98,199,210` | README cita `generative-ai-go`, "Go 1.22+" e "96 testes". O código usa `google.golang.org/genai`, `go 1.24.0`, e os 96 testes são em grande parte tautológicos (GO-018) | Documentação induz a erro | Atualizar na Onda 5 | P |

### 3.2 Backend Go (GO)

| ID | Persona | Severidade | Local | Evidência | Impacto | Correção proposta | Esforço |
|---|---|---|---|---|---|---|---|
| GO-001 [↔SEC] | Backend Go | **Crítica** | `handler/financeiro_handler.go:181`; `handler/pesagem_handler.go:204`; `handler/mensagem_handler.go:170-183`; `handler/whatsapp_handler.go:141` | A rota checa acesso ao **lote do path**, mas depois opera no filho só pelo ID: `custoRepo.Delete(cid)` (`repository/custo_repository.go:41-42`, `WHERE id = ?`), `pesagemRepo.FindByID(pid)`, `mensagemRepo.MarcarLida(mid)` (nem checa o lote), `DeleteRecipient(rid)` | Um produtor apaga custos e destinatários de WhatsApp de **outro produtor**, lê pesagens alheias e marca mensagens alheias como lidas (BOLA) | Repositórios de filho com `WHERE id = ? AND lote_id = ?`; `MarcarLida` carrega a mensagem e checa o lote via Policy (ADR-002); testes de autorização por rota | P |
| GO-002 [↔SEC] | Backend Go | **Crítica** | `handler/ws_handler.go:119-134`; `handler/alerta_handler.go:73-85` | `if claims.Tipo == "tecnico" { acessoOk = true }`: qualquer técnico entra no chat WebSocket de **qualquer** lote. Em `alerta_handler.go:75`, `userTipo != "tecnico"` libera os alertas de qualquer lote para qualquer técnico. Nenhum dos dois consulta `tecnico_produtores` | Vazamento de conversas, fotos e indicadores entre produtores e técnicos sem vínculo | Policy: técnico só acessa se existir `tecnico_produtores(tecnico_id, produtor_id=lote.usuario_id)` | P |
| GO-003 | Backend Go | Alta | `handler/pesagem_handler.go:244-276` + 45 chamadas (todas sem o argumento variádico `colaboradorRepo`) | `getLoteAutenticadoHelper(c, h.loteRepo, userID, h.logger)` nunca recebe o `colaboradorRepo`, então só o dono passa. Mas `GET /lotes` (`lote_handler.go:75-77`) lista os lotes de colaboradores | Técnicos vinculados e colaboradores veem o lote na lista e recebem **403** em pesagens, mortalidade, ração, indicadores, chat REST e relatórios: a persona técnico fica inutilizável via REST (só o WS funciona, ver GO-002) | Policy única (ADR-002) com leitura para colaborador e técnico vinculado e escrita só para dono/editor | M |
| GO-004 [↔SEC] | Backend Go | Alta | `handler/lote_handler.go:247,300-333` | `Finalizar` usa `getLoteAutenticado`, que aceita **qualquer** permissão de colaborador (`UsuarioTemAcesso` sem checar `editor`) | Um colaborador "visualizador" finaliza o lote (irreversível) | Exigir `editor` ou dono para ações de escrita | P |
| GO-005 | Backend Go | Alta | `handler/lote_handler.go:240-296`; `dto/lote.go:89-92` | Finalizar é um `Save` simples; `SobraRacaoKg` é validado e **ignorado** (nenhuma referência fora do DTO); não valida `aves_entregues ≤ aves vivas` nem `data_finalizacao ≥ data_alojamento`; o evento de blockchain é gravado fora de transação com o erro descartado (`_ = h.blockchain.RegistrarEvento`, linha 287); `Save(lote)` com `Galpao` pré-carregado também faz upsert da associação | Fechamento inconsistente (sobra de ração perdida, o que afeta a CA final); lote finalizado sem o elo de rastreabilidade | `LoteService.Finalizar(ctx, …)` em `db.Transaction`: update com `Select` de colunas, `feed_receipt` origem `sobra_final`, evento de cadeia na mesma Tx, validações de domínio | M |
| GO-006 [↔SEC] | Backend Go | Alta | `service/blockchain_service.go:38-72,79-105`; `repository/rastreabilidade_repository.go:33-45` | `RegistrarEvento` faz read-then-insert do último hash sem lock nem UNIQUE: duas gravações concorrentes geram um fork. `VerificarCadeia` só compara `hash_anterior` com o `hash_atual` anterior e **não recalcula o hash**, então alterar `dados` passa como íntegro. O hash também é calculado em dois lugares (`service` e `model/rastreabilidade_chain.go:43-56`). O hash usa RFC3339Nano, mas a coluna `TIMESTAMP` guarda microssegundos, e um recálculo futuro diverge | A "cadeia" não garante integridade; o certificado de rastreabilidade é enganoso | Recalcular o hash na verificação (truncar o tempo em µs antes de hashear); `pg_advisory_xact_lock(hashtext(lote_id))` + `seq` por lote com UNIQUE(lote_id, seq); um único `CalculaHash` | M |
| GO-007 | Backend Go | Média | `internal/repository/*.go` (0 usos de `context`); `handler/*` passam só IDs | Nenhuma query usa `WithContext(ctx)` | Cliente cancela ou dá timeout e a query segue; sem timeout de DB por request; sem tracing | Assinar repos como `Method(ctx context.Context, …)` e usar `r.db.WithContext(ctx)`; `c.Request.Context()` nos handlers | M |
| GO-008 | Backend Go | Média | `handler/lote_handler.go:85-87` + `:378,387`; `repository/granja_repository.go:99-101`; `handler/granja_handler.go:82,258`; `handler/tecnico_handler.go:90-92,160-161`; `service/alerta_service.go:147-150` | N+1: listar 20 lotes custa 1+1+40 queries; `FindAcessiveis` de granjas faz 1 query de galpões por granja (com erro ignorado); alertas fazem ~10 queries por lote ativo; o técnico com 30 produtores dispara centenas de queries por tela | Latência alta nas telas Home, técnico e alertas; carga no Postgres | Projeção agregada: `LEFT JOIN LATERAL` ou CTE com `SUM(mortalidades)` e última pesagem por `lote_id IN (...)`; `Preload("Galpaos")` em lote; view/materialização de indicadores por lote | M |
| GO-009 | Backend Go | Média | `middleware/auth.go:73`; `handler/ws_handler.go:109`; `repository/rastreabilidade_repository.go:39`; ~30 ocorrências de `, _ :=` em handlers (`financeiro_handler.go` 7, `sanidade_handler.go` 7, `granja_handler.go` 3, `lote_handler.go` 3…) | `err == jwt.ErrTokenExpired`: no jwt/v5 o erro vem embrulhado, então `TOKEN_EXPIRED` **nunca** é emitido. Comparações `==` em vez de `errors.Is`. Erros de repo descartados (ex.: `custosPorCategoria, _ :=` em `financeiro_handler.go:299`, `vacinacoes, _ :=` em `sanidade_handler.go:597`) | Cliente não distingue token expirado de inválido; respostas parciais silenciosas (financeiro/GTA com dados faltando, sem erro) | `errors.Is` em todo lugar; propagar erros; erros de domínio tipados (`ErrNotFound`, `ErrForbidden`, `ErrConflict`) mapeados para HTTP num ponto só | P |
| GO-010 | Backend Go | Média | `cmd/server/main.go:98-99,334-359`; `internal/websocket/hub.go:65-139`; `middleware/rate_limit.go:36,58-70`; `service/mqtt_service.go:73-78` | Graceful shutdown incompleto: o hub não tem `Stop`/ctx e as conexões WS sequestradas (hijacked) não são fechadas por `srv.Shutdown`; scheduler, MQTT e IA param **antes** do dreno HTTP (requests em curso usam o IA já fechado); `logger.Fatal` dentro da goroutine (linha 337) pula a limpeza; a goroutine de limpeza do rate limiter é eterna; se o `Connect` MQTT falhar com `ConnectRetry(true)`, o cliente continua tentando sem referência (`svc.client` não atribuído) e `Close()` não o encerra | Encerramento abrupto do chat, goroutines órfãs, mensagens MQTT perdidas no deploy | `ctx` raiz com `signal.NotifyContext`; ordem: parar de aceitar, `srv.Shutdown`, `hub.Close()` (fecha os sends), workers, MQTT, DB; `errgroup`; atribuir o cliente MQTT sempre e desconectar no Close | M |
| GO-011 | Backend Go | Média | `internal/websocket/client.go:142-147`; `handler/ws_handler.go:20-27` | O `WritePump` concatena várias mensagens pendentes com `'\n'` no **mesmo frame**; `CheckOrigin` retorna sempre `true` | Clientes que fazem `jsonDecode(frame)` quebram sob carga (2+ mensagens no buffer); CSWSH (o token vai na query, então o risco é menor, mas existe) | Um frame por mensagem (`WriteMessage` em loop) ou array JSON; `CheckOrigin` com allowlist da config | P |
| GO-012 [↔SEC] | Backend Go | Média | `cmd/server/main.go:441,456-458`; `service/auth_service.go:198-203`; `service/mqtt_service.go:99` | O logger grava a `RawQuery`, que no WS contém `token=<JWT>`; o token de reset de senha é logado em `Info`; o payload MQTT completo vai em `Debug` | Tokens válidos em logs (sessão sequestrável) e reset de senha de qualquer conta por quem lê o log | Redigir parâmetros sensíveis (`token`, `senha`, `refresh_token`); nunca logar o reset token (enviar por SMTP via adapter) | P |
| GO-013 | Backend Go | Média | `service/mqtt_service.go:98-173` | Insert síncrono por sensor dentro do callback paho (bloqueia o roteador de mensagens); sem validação de faixa (valor absurdo vai direto para o banco); sem checar se o galpão existe (FK falha e só gera log) nem de quem é; timestamp do dispositivo aceito sem limite (futuro ou passado) | Backpressure: a perda de mensagens QoS 1 vira atraso; dados lixo nos gráficos e alertas; spoof de galpão alheio (o tópico carrega o UUID) | Canal com buffer + batch `CreateInBatches` no worker; validação por tipo; ACL Mosquitto por dispositivo e galpão; `ts` limitado a ±N min do relógio do servidor | M |
| GO-014 [↔SEC] | Backend Go | Média | `middleware/auth.go:59-66`; `service/auth_service.go:288-305` | Access e refresh têm os mesmos claims e o mesmo segredo; o middleware não confere `Issuer`/`typ`, então o **refresh token (30 dias) funciona como access token**. Não há revogação nem rotação com detecção de reuso | Janela de abuso de 30 dias se o refresh vazar; logout ineficaz | Claim `typ` (`access`/`refresh`) validado; refresh opaco persistido (hash) com rotação e revogação; `jwt.WithIssuer`, `WithValidMethods([]string{"HS256"})` | M |
| GO-015 | Backend Go | Média | `dto/lote.go:12-13,89-92`; `dto/financeiro.go:13,30`; `handler/*` (14× `validator.New()`); `handler/auth_handler.go:306`; `handler/whatsapp_handler.go:177-183`; `handler/sync_handler.go:28-40` | Datas como `string` validadas à mão em cada handler; sem regras cruzadas (abate > alojamento, data não futura); `valor` aceita negativo; um validador por handler (cache de struct duplicado); mistura de `binding:` (Gin) e `validate:`; DTOs definidos dentro de handler | Dados inválidos no banco; mensagens de erro inconsistentes entre rotas (algumas 400 genérico, outras 422 com detalhes, ex.: `lote_handler.go:263-266`) | Um `validator` singleton com tags custom (`date`, `gtefield`); `time.Time` com unmarshal `YYYY-MM-DD`; `gte=0` em valores; DTOs no pacote `dto` | P |
| GO-016 | Backend Go | Baixa | `middleware/auth.go:33-96`; `middleware/rate_limit.go:79-85`; `handler/lote_handler.go:84` | Middlewares montam o erro com `gin.H` à mão em vez de `dto.RespondError`; slices nil viram `"data": null` em vez de `[]` | Contrato de erro e de lista inconsistente para os clientes | Usar `dto.RespondError` em tudo; `make([]T, 0, n)` | P |
| GO-017 | Backend Go | Baixa | `repository/lote_repository.go:26-28`; `service/relatorio_service.go:286`; `service/ia_service.go:119`; `handler/ia_handler.go:163`; `config/config.go:30-34,51-60`; `repository/benchmark_repository.go` (não instanciado em `main.go`); `repository/lote_repository.go:54`, `granja_repository.go` `Delete` (sem rota) | Código morto e vazamentos de camada: `DB()` público, parâmetro `db` não usado, config de Storage/SMTP/Weather que nada lê, `BenchmarkRepository` sem uso, enquanto `internal/benchmark/data.go:14-43` duplica a tabela de `002_seed.sql:39-61` | Duas fontes de verdade das curvas Cobb/Ross (risco de divergência); confusão na manutenção | Remover ou usar; escolher **uma** fonte das curvas (tabela + cache, ou pacote Go) | P |
| GO-018 | Backend Go | Média | `handler/auth_handler_test.go:17-40`; `service/alerta_service_test.go:15-38`; `service/indicadores_test.go:56-70`; `service/blockchain_service_test.go:210-230`; `.github/workflows/ci.yml:41-56` | Os testes **reimplementam** a lógica: o teste de handler define o próprio handler inline; os de alerta e indicadores recalculam a fórmula no próprio teste (o de ICA tem comentário com unidade errada: "4430 / 26742.5 = 0.1657" e só verifica `0 < ica < 3`); os de blockchain usam `verificarCadeiaLocal` do próprio teste. O CI sobe um Postgres que nenhum teste usa | A rede de segurança para refatorar é praticamente nula | Testes de caracterização reais (Onda 1): services com fakes de interface; integração de repos com Postgres (testcontainers-go, MIT, ou o service do CI) aplicando as migrations | G |
| GO-019 | Backend Go | Média | `model/lote.go:62-67`; `Dockerfile` (`ENV TZ=America/Sao_Paulo`) | `DiasDeVida` usa `time.Now()` local menos uma data `DATE` lida como 00:00 UTC e trunca as horas: entre 21h e 24h BRT a idade sai +1 dia, e lotes "de hoje" podem dar −1→0 | Idade do lote, GPD, curva padrão e alertas por idade saem errados no começo da noite | Comparar datas civis no fuso da granja (`civil date` / `time.Date(y,m,d,0,0,0,0,loc)`); testes de borda | P |
| GO-020 | Backend Go | Média | `go.mod:3`; `.github/workflows/ci.yml:10`; `README.md:98` | `go 1.24.0` × CI com Go 1.22 × README 1.22+ | O CI depende de download automático de toolchain (ou falha com `GOTOOLCHAIN=local`); builds não reprodutíveis | Alinhar em 1.24 (`go-version-file: backend/go.mod`) | P |
| GO-021 [↔SEC] | Backend Go | Média | `cmd/server/main.go:139-149` | `router.SetTrustedProxies` nunca é chamado; o Gin confia em `X-Forwarded-For` de qualquer origem; o rate limit é por `c.ClientIP()` | Basta trocar o `X-Forwarded-For` para burlar o rate limit do login (brute force) | `SetTrustedProxies` com a lista do proxy real; rate limit também por login | P |
| GO-022 | Backend Go | Média | `config/config.go:75,113-120` | O `JWT_SECRET` padrão `chave-secreta-desenvolvimento` só gera **warning**; `GIN_MODE` padrão `debug` | Deploy esquecido roda com um segredo conhecido, e qualquer um forja tokens | `Validate` falha (fatal) fora de `APP_ENV=dev` com segredo padrão ou com menos de 32 bytes | P |
| GO-023 | Backend Go | Baixa | `dto/response.go:116-147` | `parseInt` caseiro sem limite: `page` enorme gera overflow ou offset gigante; paginação só por OFFSET (chat e IoT ficam lentos em páginas profundas) | Queries lentas com abuso; paginação inconsistente em chat | `strconv.Atoi` com teto; keyset (`created_at,id`) para chat e IoT | P |
| GO-024 | Backend Go | Baixa | `cmd/server/main.go:325-331` | `WriteTimeout: 30s` global; chamadas Gemini e geração de relatório podem passar disso | Respostas cortadas nas rotas de IA | Timeout por rota (`http.TimeoutHandler`) e `ctx` com deadline na chamada do LLM | P |

**Cobertura estimada por pacote** (estática: o que os testes de fato exercitam no código de produção; sem `go test` disponível):

| Pacote | Testes | Exercita código real? | Cobertura estimada |
|---|---|---|---|
| `internal/benchmark` | 18 | sim (`GetBenchmarkData`, `GetPesoPadrao`) | ~85% |
| `internal/config` | 5 | sim | ~75% |
| `internal/middleware` | 16 | sim (Auth, RateLimiter) | ~60% |
| `internal/handler` | 12 | health: parcial; auth: **não** (handler inline) | ~2% |
| `internal/service` | 45 | só `roundTo`, `classificarIEP`, `VerificarAlertasClima`, `generate*Token`; o resto recalcula inline | ~8% |
| `internal/model` | 0 (indireto via `CalculaHash`) | parcial | ~5% |
| `internal/repository`, `websocket`, `dto`, `cmd/server` | 0 | não | 0% |
| **Total (ponderado por linhas)** | 96 | | **~6–9%** |

Para confirmar: `cd backend && go test ./... -coverprofile=c.out && go tool cover -func=c.out`.

### 3.3 Banco de dados (DB)

| ID | Persona | Severidade | Local | Evidência | Impacto | Correção proposta | Esforço |
|---|---|---|---|---|---|---|---|
| DB-001 | DBA | **Alta** | `model/usuario.go:17-23` × `migrations/001_initial.sql:16-26`; `service/auth_service.go:130-148` | O model tem `email`, `telefone`, `foto_url`, `reset_token`, `reset_token_exp` (este `timestamptz`); a tabela `usuarios` **não tem essas colunas** e não existe AutoMigrate. `Register` faz `INSERT` com `email`/`telefone`, e `UpdateProfile`/`ForgotPassword` fazem `Save` com todas as colunas | Cadastro, atualização de perfil e "esqueci a senha" falham com `column "email" does not exist` em um banco criado pelas migrations (o login funciona porque é `SELECT *`). Se o banco de dev funciona, alguém alterou o schema à mão (drift) | Migração `004_usuarios_contato.up.sql`: `ALTER TABLE usuarios ADD COLUMN email varchar(200), telefone varchar(20), foto_url varchar(500), reset_token_hash varchar(64), reset_token_exp timestamptz;` + `CREATE UNIQUE INDEX ON usuarios (lower(email)) WHERE email IS NOT NULL;` (guardar o **hash** do reset token). Teste no CI que aplica as migrations e compara com os models (ver DB-002) | P |
| DB-002 | DBA | Alta | `backend/Makefile:52-68`; `Dockerfile` (`COPY migrations`); `SUBIR_AMBIENTE.md` (seção Migrations) | Sem ferramenta nem tabela de versão: `make migrate` roda `psql -f` em todos os arquivos a cada execução, sem `ON_ERROR_STOP`, então 001 aborta e 002 tenta de novo. `make seed` procura um `migrations/seed.sql` que não existe. A imagem copia as migrations mas nada as executa | Drifts como o DB-001 passam despercebidos; deploy não reprodutível; risco de aplicar parcialmente | ADR-004 (golang-migrate/goose); `001-003` viram baseline (`force version 3` em ambientes já existentes); job de CI "migrate up em banco vazio + teste de schema × models" | M |
| DB-003 [↔SEC] | DBA | Alta | `migrations/002_seed.sql:13-24`; `SUBIR_AMBIENTE.md` (tabela de logins) | A migração "obrigatória" cria `tecnico/tecnico123` e `produtor/produtor123` com UUIDs fixos, e o técnico já vem vinculado ao produtor | Qualquer ambiente migrado (inclusive produção) nasce com contas de senha pública | Mover para `seeds/dev/` executado só com `APP_ENV=dev`; em ambientes já migrados, migração `005` que desativa ou remove esses usuários fora de dev (decisão do usuário) | P |
| DB-004 | DBA | Média | `migrations/001_initial.sql:59-78,83-103,181-202,371-380,272-284,31-37,414-426` | Índices ausentes para consultas reais: `galpaos(granja_id)` (subquery em `lote_repository.go:105`, join em `granja_repository.go:117`; o model declara `index`, a migration não); `lotes(galpao_id)` (FK + comparativo em `relatorio_service.go:286`); `feed_consumptions`/`water_consumptions(lote_id, data)` (o `ORDER BY data DESC` em `lote_repository.go:221-224` usa só `lote_id`); `remuneracoes(lote_id)` (soma no resumo); `tecnico_produtores(produtor_id)`; `whatsapp_send_histories(pesagem_id)`, `(mortalidade_id)` (o `ON DELETE SET NULL` varre a tabela); `ia_interacoes(usuario_id, created_at)` (limite diário em `ia_repository.go:50-54`). O `idx_lotes_usuario` é redundante com o prefixo de `idx_lotes_status` | Seq scans que crescem com o volume; deletes lentos | Migração `006_indices.up.sql` com `CREATE INDEX CONCURRENTLY` (fora de transação) para cada um; `DROP INDEX CONCURRENTLY idx_lotes_usuario` | P |
| DB-005 | DBA | Média | `migrations/001_initial.sql:274`, `:165`, `:387`, `:402`, `:416`, `:433`, `:339`, `:62` | `whatsapp_send_histories.whatsapp_recipient_id` sem `ON DELETE` faz o `DELETE` do destinatário falhar (500) depois do primeiro envio (`handler/whatsapp_handler.go:141`). `feed_receipts.lote_id` aceita NULL, mas o model é `uuid.UUID` não nulo. FKs de `iot_readings`, `rastreabilidade_chain`, `ia_interacoes`, `previsoes_tempo`, `visitantes`, `galpaos.granja_id` não definem política | Erros 500 em fluxo normal; política de exclusão indefinida (LGPD exige uma) | Decidir a política por relação (RESTRICT para a cadeia de rastreabilidade, SET NULL para o histórico de WhatsApp, CASCADE para leituras de IoT de um galpão excluído) e aplicar via `ALTER TABLE … DROP CONSTRAINT/ADD CONSTRAINT … NOT VALID` + `VALIDATE`; `feed_receipts.lote_id SET NOT NULL` após verificar nulos | P |
| DB-006 | DBA | Média | `model/custo_lote.go:16`; `model/remuneracao.go:14`; `handler/financeiro_handler.go:301-326`; `repository/custo_repository.go` (`TotalByLote`) | Banco em `numeric(12,2)`, mas Go em `float64`, inclusive nas somas e divisões (custo/ave, margem/kg) | Erros de arredondamento em valores de remuneração (critério "Crítico" quando afetar a remuneração; hoje é exibição) e base inadequada para o motor de fórmulas da Integradora | ADR-009: `shopspring/decimal` (MIT) ou centavos `int64`; `numeric(14,2)`; arredondamento bancário explícito | M |
| DB-007 | DBA | Média | todas as colunas `TIMESTAMP` em `migrations/001_initial.sql` (ex.: `:24-25`, `:249`, `:346-347`, `:392`); `model/usuario.go:23` (`timestamptz`) | `timestamp without time zone` em tudo, gravado com `time.Now()` do processo (TZ do container `America/Sao_Paulo`); um único campo no model usa `timestamptz` | Ambiguidade em horário de verão e no sync (ordenação de eventos entre servidor e dispositivo); somas "por dia" deslocadas em 3h | Migração para `timestamptz` (`ALTER COLUMN … TYPE timestamptz USING col AT TIME ZONE 'America/Sao_Paulo'`), em janela de manutenção; servidor em UTC | M |
| DB-008 | DBA | Média | `migrations/001_initial.sql:385-395`; `repository/iot_repository.go:63-70` | `iot_readings` com PK UUID aleatória + índice composto, sem partição e sem retenção ("considerar particionar", linha 395). `FindLatestByGalpao` faz `DISTINCT ON` sobre todo o histórico do galpão. Estimativa: 5 sensores × 1 leitura/min × 10 galpões ≈ 72 mil linhas/dia ≈ **26 milhões/ano**, com ~2 índices B-tree de UUID inflando | Crescimento linear sem limite; o "latest" fica cada vez mais lento; VACUUM e backup pesados | ADR-006. DDL proposto abaixo (3.4) | G |
| DB-009 | DBA | Baixa | `migrations/001_initial.sql:238-255` | `mensagens` (chat) sem retenção definida; mídia guardada como URL | O volume é baixo (texto), mas há obrigação LGPD de retenção e exclusão | Política de retenção por lote finalizado (ex.: N anos) a definir com o usuário; partição não é necessária agora | P |
| DB-010 [↔SYNC] | DBA | Média | `migrations/001_initial.sql` (`mensagens`, `vacinacoes`, `medicamentos`, `custos_lote`, `remuneracoes`, `visitantes`, `registros_ambientais`, `whatsapp_*`, `pesagem_items` sem `updated_at`); nenhum `deleted_at` em todo o schema (nenhum `gorm.DeletedAt` nos models) | Exclusões são físicas (custos, destinatários, colaboradores) e muitas tabelas não têm `updated_at` | Impossível fazer pull incremental (`updated_at > cursor`) e propagar exclusões para os dispositivos offline: o dado apagado "ressuscita" ou fica órfão no Drift | Migração `007_sync_columns`: `updated_at timestamptz NOT NULL DEFAULT now()` + trigger em todas as tabelas sincronizáveis; `deleted_at timestamptz NULL` (tombstone) + índice parcial `(lote_id, updated_at)`; `client_op_id uuid UNIQUE` nas tabelas de registro diário | M |
| DB-011 | DBA | Média | `repository/clima_repository.go:25-28`; `migrations/001_initial.sql:431-447`, `:83-101`, `:400-409`, `:356-365` | Sem UNIQUE `(granja_id, data)` em `previsoes_tempo`, então o `FirstOrCreate` concorrente duplica. Sem `seq`/UNIQUE na cadeia (ver GO-006). Faltam CHECKs: `data_prevista_abate > data_alojamento`, `aves_entregues <= quantidade`, `peso_total_entregue > 0`, `custos_lote.valor >= 0`, `remuneracoes.valor >= 0` | Duplicatas e dados impossíveis aceitos pelo banco | Migração `008_constraints` (CHECK `NOT VALID` + `VALIDATE`; deduplicar `previsoes_tempo` antes do UNIQUE); trocar o `FirstOrCreate` por `ON CONFLICT (granja_id, data) DO UPDATE` (`clause.OnConflict`) | P |
| DB-012 | DBA | Baixa | `migrations/002_seed.sql:29-33,39-61`; `internal/benchmark/data.go:14-43` | `tipos_racao` sem `ON CONFLICT` (a reexecução falha); curvas Cobb/Ross duplicadas entre a tabela e o código (ver GO-017) | Divergência silenciosa das curvas ao corrigir só uma fonte | `ON CONFLICT DO NOTHING`; uma fonte de verdade | P |
| DB-013 | DBA | Baixa | `cmd/server/main.go:406-410,423-426` | `PrepareStmt: true` + pool de 25: incompatível com PgBouncer em modo transaction (se adotado depois); `DisableForeignKeyConstraintWhenMigrating` sem efeito (não há AutoMigrate) | Erros `prepared statement already exists` atrás de PgBouncer | Documentar; parametrizar o pool por env; remover a flag inócua | P |
| DB-014 | DBA | Baixa | todas as tabelas (`DEFAULT gen_random_uuid()`), `model/*.go` `BeforeCreate` com `uuid.New()` | UUIDv4 aleatório em tabelas grandes (fragmentação de índice); IDs gerados no cliente ainda não são aceitos pela API | Inserção mais lenta em `iot_readings` e `mensagens`; o sync precisa de IDs do cliente | UUIDv7 (`uuid.NewV7()` em `google/uuid` ≥1.6, já no go.mod) para IDs gerados no app e no servidor; `bigint identity` para IoT | P |

### 3.4 DDL proposto (migrations novas, nunca editar 001–003)

```sql
-- 004_usuarios_contato.up.sql  (DB-001)
ALTER TABLE usuarios
  ADD COLUMN email            varchar(200),
  ADD COLUMN telefone         varchar(20),
  ADD COLUMN foto_url         varchar(500),
  ADD COLUMN reset_token_hash varchar(64),
  ADD COLUMN reset_token_exp  timestamptz;
CREATE UNIQUE INDEX uq_usuarios_email ON usuarios (lower(email)) WHERE email IS NOT NULL;
-- (model: renomear ResetToken -> ResetTokenHash e gravar sha256 do token)

-- 006_indices.up.sql  (DB-004)  -- sem BEGIN/COMMIT: CONCURRENTLY
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_galpaos_granja         ON galpaos(granja_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_lotes_galpao           ON lotes(galpao_id, data_alojamento DESC);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_feed_cons_lote_data    ON feed_consumptions(lote_id, data DESC);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_water_cons_lote_data   ON water_consumptions(lote_id, data DESC);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_remuneracoes_lote      ON remuneracoes(lote_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_tec_prod_produtor      ON tecnico_produtores(produtor_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_wsh_pesagem            ON whatsapp_send_histories(pesagem_id) WHERE pesagem_id IS NOT NULL;
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_wsh_mortalidade        ON whatsapp_send_histories(mortalidade_id) WHERE mortalidade_id IS NOT NULL;
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_ia_usuario_dia         ON ia_interacoes(usuario_id, created_at DESC);
DROP INDEX CONCURRENTLY IF EXISTS idx_lotes_usuario;  -- coberto por idx_lotes_status(usuario_id, status)

-- 005_fk_politicas.up.sql  (DB-005)
ALTER TABLE whatsapp_send_histories DROP CONSTRAINT whatsapp_send_histories_whatsapp_recipient_id_fkey,
  ADD CONSTRAINT whatsapp_send_histories_whatsapp_recipient_id_fkey
  FOREIGN KEY (whatsapp_recipient_id) REFERENCES whatsapp_recipients(id) ON DELETE CASCADE NOT VALID;
ALTER TABLE whatsapp_send_histories VALIDATE CONSTRAINT whatsapp_send_histories_whatsapp_recipient_id_fkey;
-- (cascade ou soft delete do destinatário: decisão de produto; histórico pode ser exigido)

-- 008_constraints.up.sql  (DB-011)
DELETE FROM previsoes_tempo a USING previsoes_tempo b
 WHERE a.granja_id = b.granja_id AND a.data = b.data AND a.created_at < b.created_at;
ALTER TABLE previsoes_tempo ADD CONSTRAINT uq_previsao_granja_data UNIQUE (granja_id, data);
ALTER TABLE lotes ADD CONSTRAINT ck_lote_datas CHECK (data_prevista_abate > data_alojamento) NOT VALID;
ALTER TABLE lotes ADD CONSTRAINT ck_lote_entregues CHECK (aves_entregues IS NULL OR aves_entregues <= quantidade) NOT VALID;
ALTER TABLE custos_lote ADD CONSTRAINT ck_custo_valor CHECK (valor >= 0) NOT VALID;
ALTER TABLE remuneracoes ADD CONSTRAINT ck_remun_valor CHECK (valor >= 0) NOT VALID;
ALTER TABLE rastreabilidade_chain ADD COLUMN seq integer;
-- backfill: UPDATE ... SET seq = row_number() OVER (PARTITION BY lote_id ORDER BY created_at)
-- depois: ALTER COLUMN seq SET NOT NULL; ADD CONSTRAINT uq_chain_seq UNIQUE (lote_id, seq);
-- VALIDATE CONSTRAINT ... após corrigir dados que violem

-- 009_iot_particionada.up.sql  (DB-008 / ADR-006)
CREATE TABLE iot_readings_p (
  galpao_id   uuid        NOT NULL REFERENCES galpaos(id) ON DELETE CASCADE,
  sensor_tipo varchar(30) NOT NULL CHECK (sensor_tipo IN ('temperatura','umidade','nh3','co2','peso','agua','racao','luminosidade')),
  ts          timestamptz NOT NULL,
  valor       numeric(12,3) NOT NULL,
  unidade     varchar(10) NOT NULL,
  recebido_em timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (galpao_id, sensor_tipo, ts)
) PARTITION BY RANGE (ts);
CREATE INDEX ON iot_readings_p USING brin (ts);
-- partições mensais criadas por job (ou pg_partman, licença PostgreSQL): iot_readings_p_2026_12 ...
CREATE TABLE iot_latest (
  galpao_id uuid, sensor_tipo varchar(30), ts timestamptz NOT NULL, valor numeric(12,3) NOT NULL,
  PRIMARY KEY (galpao_id, sensor_tipo));
CREATE TABLE iot_hourly (
  galpao_id uuid, sensor_tipo varchar(30), hora timestamptz,
  media numeric(12,3), minimo numeric(12,3), maximo numeric(12,3), n integer,
  PRIMARY KEY (galpao_id, sensor_tipo, hora));
-- migração dos dados: INSERT ... SELECT da tabela antiga; troca de nome em janela; retenção: DROP de partições > 90 dias após rollup.
```

---

## 4. Dependências proprietárias e alternativa OSS / auto-hospedável (regra do usuário)

### 4.1 Serviços externos proprietários usados ou previstos

| Dependência atual | Onde | Natureza | Alternativa OSS / auto-hospedável | Impacto na arquitetura |
|---|---|---|---|---|
| **Google Gemini API** (`google.golang.org/genai`, SDK Apache-2.0, serviço proprietário) | `service/ia_service.go`; config `GEMINI_*` | SaaS proprietário. **Pela atualização do usuário, provedores de IA pagos são permitidos se passarem pelo Registro de Provedores de IA (ADR-011)** | O Gemini continua possível como **um** provedor cadastrado (adaptador `gemini`), ao lado de OpenAI-compatível (incluindo opções auto-hospedadas: Ollama/llama.cpp, MIT; vLLM, Apache-2.0; modelos open-weights como Qwen2.5, Apache-2.0) e Anthropic. Recomendação: cadastrar ao menos um provedor auto-hospedado no fim da fila de fallback, para resiliência e para não depender de um único fornecedor | Sai o `IAService` acoplado e entra `internal/ai` (Router + adaptadores + 4 tabelas); o SDK `genai` pode ser removido (adaptador via `net/http`); custo e uso passam a ser auditáveis; o campo `externo` alimenta o aviso LGPD. Opção auto-hospedada exige um serviço `llm` no compose (GPU opcional; 7B quantizado em CPU com 8–16 GB RAM) |
| **Firebase Cloud Messaging** (`firebase.google.com/go/v4`, SDK Apache-2.0, serviço proprietário) | `service/notificacao_service.go:36-64` (inicializado, sem uso) | SaaS Google | **ntfy** (Apache-2.0/GPL-2.0, auto-hospedável) + **UnifiedPush** (protocolo aberto; lib Flutter `unifiedpush`, Apache-2.0). Para web: Web Push/VAPID (padrão aberto; lib Go `SherClockHolmes/webpush-go`, MIT) | Novo serviço `ntfy` no compose; adapter `Push`. **Limitação:** iOS só entrega push via APNs (Apple). No Android, sem Google Play Services, o ntfy funciona com um app distribuidor ou conexão própria, com mais consumo de bateria. Se houver iOS, APNs vira exceção inevitável (decisão do usuário) |
| **Google Maps** (`google_maps_flutter` em `flutter_app/pubspec.yaml:42`; `react-native-maps` no RN) | Mapa de galpões | API proprietária com chave e cobrança | **flutter_map** (BSD-3) + tiles **OpenStreetMap** (dados ODbL); para volume, tiles auto-hospedados (**OpenMapTiles**/**tileserver-gl**, BSD/MIT; ou **Protomaps PMTiles**, BSD) | Só no cliente; o backend não muda. Respeitar a política de uso dos tiles públicos do OSM (exige tile server próprio em produção) |
| **WhatsApp Cloud API (Meta)** | Previsto (hoje stub, `handler/whatsapp_handler.go:177-200`) | Proprietário, **sem alternativa OSS equivalente** (soluções não oficiais violam os termos) | Canal padrão OSS: **e-mail via SMTP** (Postfix, ou Mailpit em dev, MIT) e/ou **Matrix** (Synapse, AGPL-3.0) / **ntfy**. WhatsApp fica como adapter **opcional e desligado por padrão** | Interface `Messaging` com múltiplos canais; o WhatsApp é uma exceção explícita a aprovar (é o canal que o produtor usa) |
| **Open-Meteo** | `service/clima_service.go` | Servidor **AGPL-3.0** e dados CC-BY 4.0: já é OSS e auto-hospedável | Manter; em produção, opção de instância própria (`open-meteo` em Docker) | Só configurar a URL base (hoje fixa no service): mover para a config |
| **MinIO** (compose, ainda não usado) | `docker/docker-compose.yml:26,48` (`minio:latest`) | OSS **AGPL-3.0**; usado pela rede sem modificação, sem obrigação de abrir o código do eGranja. Em 2025 a MinIO reduziu recursos da edição comunitária (console) | Manter, ou **Garage** (AGPL-3.0, leve) / **SeaweedFS** (Apache-2.0). Cliente Go: `minio-go` (Apache-2.0) ou `aws-sdk-go-v2` (Apache-2.0), ambos S3 genéricos | Adapter `Storage` S3-compatível; fixar a tag da imagem (não `latest`) |
| Mosquitto, PostgreSQL | compose | OSS (EPL-2.0/EDL-1.0; PostgreSQL License) | Manter | — |

### 4.2 Licenças das dependências Go diretas (`backend/go.mod`)

Conforme as licenças publicadas nos repositórios oficiais. **Validar com `go-licenses report ./...`** (Apache-2.0) quando houver Go instalado.

| Módulo | Licença | Observação |
|---|---|---|
| gin-gonic/gin, gorm.io/gorm, gorm.io/driver/postgres (pgx: MIT), golang-jwt/jwt/v5, go-playground/validator, universal-translator, robfig/cron/v3, go.uber.org/zap, joho/godotenv, stretchr/testify | MIT | ok |
| gorilla/websocket | BSD-2-Clause | ok |
| google/uuid, golang.org/x/crypto, golang.org/x/time, google.golang.org/api | BSD-3-Clause | ok |
| eclipse/paho.mqtt.golang | EPL-2.0 / EDL-1.0 (dual) | Copyleft fraco **no nível do arquivo**: só modificações da própria biblioteca precisam ser publicadas. Compatível com uso como dependência. Usar sob a EDL-1.0 (BSD-like) |
| firebase.google.com/go/v4, google.golang.org/genai | Apache-2.0 | O SDK é OSS, mas **o serviço é proprietário**: sai pela regra (4.1) |

**Nenhuma licença incompatível** foi identificada para distribuir ou operar o eGranja. As restrições vêm dos **serviços** (Gemini, FCM, Maps, WhatsApp), não das bibliotecas. Pontos de atenção: as AGPL-3.0 (MinIO, Garage, Open-Meteo auto-hospedado, Synapse) são aceitáveis enquanto usadas sem modificação como serviços separados; e a TimescaleDB TSL (ADR-006) não é OSI.

---

## 5. Perguntas que só o usuário pode responder

1. **`mobile/` (RN):** aposentar (arquivar e tirar do CI)? **`web/` (React):** manter só como back-office/Integradora ou fundir no Flutter web?
2. **Binário `backend/server`** (60 MB, ELF, já em `origin/main` no último commit): basta removê-lo e ignorá-lo, ou reescrever o histórico (`git filter-repo`) com force-push? Alguém já clonou?
3. O banco de dev/produção atual tem as colunas `email`/`telefone`/`reset_token` em `usuarios` (drift manual)? Existe produção com dados reais? Isso define o baseline do golang-migrate e se as migrations 004+ precisam ser defensivas (`IF NOT EXISTS`).
4. As contas seed `tecnico`/`produtor` existem em algum ambiente não-dev? Podemos desativá-las por migração?
5. **Regra OSS × canais que o produtor usa:** aceitar o **WhatsApp Cloud API** e o **APNs (iOS)** como exceções explícitas, já que não há equivalente aberto? Haverá app iOS?
6. **Registro de IA (ADR-011):** quais provedores cadastrar inicialmente e em que ordem por capacidade? Haverá um provedor auto-hospedado de fallback (e qual hardware: GPU/RAM)? Quem é o "administrador" que gerencia o registro (perfil novo além de produtor/técnico?) e onde fica a chave mestra de cifragem (variável de ambiente, Vault/OpenBao)?
7. **TimescaleDB** (licença TSL, não OSI) é aceitável para IoT, ou só Postgres nativo + pg_partman?
8. **Retenção:** quanto tempo guardar leituras IoT brutas (proposta: 90 dias + agregados horários indefinidos) e o chat/mídia de lotes finalizados (LGPD)?
9. Histórico de envios de WhatsApp: ao excluir um destinatário, apagar o histórico (CASCADE) ou preservar (soft delete)?
10. O contrato de `/sync` pode quebrar (ADR-005 muda o payload)? Há versões do app em campo que precisam ser mantidas?
