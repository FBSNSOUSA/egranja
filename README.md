# eGranja

Plataforma de gestão de granjas avícolas de frango de corte. Conecta **produtores**, **técnicos** e **operadores de galpão** em torno do lote: registro diário (pesagem, mortalidade, ração, água, ambiência, checklist), indicadores zootécnicos, alertas, sanidade, financeiro, chat, clima, IoT e IA de apoio.

A versão 2.0 é uma refatoração completa da v1. O resumo está em [`CHANGELOG.md`](CHANGELOG.md), o diagnóstico e o balanço em [`docs/refatoracao/RELATORIO_FINAL.md`](docs/refatoracao/RELATORIO_FINAL.md) e as decisões em [`docs/adr/`](docs/adr/) e [`docs/refatoracao/DECISOES.md`](docs/refatoracao/DECISOES.md).

## Principais recursos

- **Registro diário** com pesagem ave a ave ou em grupo (em gramas), mortalidade e eliminação com causas padronizadas, ração, água, ambiência e checklist de manejo.
- **Indicadores** (CA, IEP, GPD, viabilidade, uniformidade e CV) calculados na data da última pesagem, com curva de referência Cobb 500 e Ross 308 e projeção de peso. Fechamento transacional do lote com romaneios.
- **Offline-first**: o app grava no aparelho (Drift) e sincroniza por fila idempotente (`/sync/push` e `/sync/pull`).
- **Sanidade**: vacinas, medicamentos com carência, visitantes (documento mascarado), GTA, biosseguridade, cloro e higienização da água, pragas, ciclo e vazio sanitário.
- **Operacional**: tarefas, caixa, importação de NF-e, simulador, auditoria sanitária em PDF, registro por voz com confirmação.
- **Terminal de galpão** (tablet com PIN do operador, teclado grande e registro offline).
- **Mapa de tempo**: nuvens (NASA GIBS), chuva, temperatura, umidade e vento, com alerta de aproximação.
- **IA**: assistente via Registro de Provedores (Gemini, Anthropic, compatíveis com OpenAI, Ollama local) e **IA de campo** (cama, peso por câmera e som), marcada como Beta.
- **Notificações**: central in-app, WebSocket e push por ntfy (auto-hospedado).
- **WhatsApp**: deep link `wa.me` por padrão; Cloud API oficial opcional e desligada por padrão.
- **IoT**: gateways com API key, sensores, alertas e agregados horários.
- **LGPD**: aviso versionado, consentimentos, exportação e exclusão de conta, retenção configurável.
- **Trilha de auditoria** com hash encadeado (SHA-256) para eventos do lote.

## Arquitetura

```mermaid
flowchart LR
  subgraph Cliente
    F[Flutter: Android, iOS e Web<br/>Drift + fila de sync]
  end
  F -- REST /api/v1 + WebSocket --> B[Backend Go<br/>Gin, GORM, authz central]
  B --> PG[(PostgreSQL 16)]
  B -- S3 pré-assinado --> S3[(MinIO / S3)]
  B -- MQTT --> MQ[Mosquitto]
  GW[Gateway IoT] -- POST /iot/:galpao/dados --> B
  GW -. MQTT .-> MQ
  B -- push --> NT[ntfy]
  B -- e-mail --> ML[SMTP / Mailpit]
  B -- adaptadores --> IA[Provedores de IA<br/>Gemini, Anthropic, OpenAI-compat, Ollama]
  B -- HTTP --> INF[inference: FastAPI + ONNX<br/>IA de campo]
  B -- HTTP --> OM[Open-Meteo, NASA GIBS, OSM]
  B -. opcional .-> WA[WhatsApp Cloud API]
```

O Flutter é o **único cliente** (mobile e web, incluindo as telas de administração). Toda rota com recurso filho passa pelo pacote `internal/authz`, que valida a cadeia filho, lote, galpão, granja e dono, técnico vinculado ou colaborador. O backend roda com uma réplica (D46).

## Stack

| Camada | Tecnologia |
|---|---|
| Backend | Go 1.24, Gin, GORM, golang-jwt, gorilla/websocket, paho.mqtt, golang-migrate |
| Banco | PostgreSQL 16 (UUID, particionamento nativo das leituras IoT) |
| Cliente | Flutter 3.38 (Dart SDK ^3.10), Riverpod, Drift, flutter_map |
| Storage | S3 genérico; MinIO no desenvolvimento |
| Mensageria | Mosquitto (MQTT), ntfy (push), Mailpit (e-mail em dev) |
| IA de campo | Python, FastAPI, ONNX Runtime, OpenCV, librosa |
| IA de texto | Registro de provedores (`internal/ai`) |
| Infra | Docker Compose, Makefile, GitHub Actions |

## Como subir

O passo a passo completo, do zero, no Windows e no Linux, está em [`SUBIR_AMBIENTE.md`](SUBIR_AMBIENTE.md). Contas de teste: [`docs/refatoracao/CREDENCIAIS_TESTE.md`](docs/refatoracao/CREDENCIAIS_TESTE.md). Resumo:

```sh
cp .env.example .env     # preencha os segredos (o compose não tem valores padrão)
make up                  # build e subida com healthchecks
make seed-dev            # contas e dados de teste (só APP_ENV=development)
```

### Perfis do compose

O compose fica em `docker/docker-compose.yml`. Sempre sobem: `postgres`, `migrate`, `minio` (+ `minio-setup`), `mosquitto`, `ntfy` (+ `ntfy-setup`), `mailpit`, `backend` e `flutter-web`. Perfis opcionais:

| Perfil | Serviços | Para quê |
|---|---|---|
| `ia-local` | `ollama` | Provedor de IA local (`make ollama-pull MODEL=...`) |
| `clima-local` | `open-meteo`, `open-meteo-sync` | Clima auto-hospedado (usa muito disco) |
| `inference` | `inference` | IA de campo (cama, peso, som) |

Exemplo: `make up PROFILES=ia-local`. Todas as portas escutam só em `127.0.0.1`.

## Estrutura de pastas

```
backend/            API Go
  cmd/              server e seed
  internal/         server (rotas), handler, service, repository, model, dto,
                    authz, auth, ai, whatsapp, notificacao, mapa, iacampo,
                    operacional, sanidade, privacidade, consentimento, trilha, ...
  migrations/       SQL versionado (golang-migrate)
flutter_app/        cliente único (lib/core + lib/features/*)
inference/          microsserviço de IA de campo (FastAPI + ONNX)
docker/             compose, MinIO, Mosquitto, ntfy
scripts/            dev.sh (alvos do Makefile) e go.sh (Go via Docker)
docs/
  api/openapi.yaml  contrato da API (OpenAPI 3.1)
  adr/              decisões de arquitetura
  sync.md           protocolo do sync offline-first
  notificacoes.md   central de notificações
  especificacao-v2-delta.md  mudanças em relação à especificação original
  refatoracao/      decisões, diagnósticos e relatório final
especificacao       especificação original (v4.0)
prompts/            prompts de execução da refatoração
```

## Testes

```sh
make test                      # Go (Postgres descartável) e Flutter, em containers
sh scripts/go.sh test ./...    # Go via Docker, sem Go instalado
cd flutter_app && flutter test # Flutter
cd inference && pytest         # IA de campo (requirements-dev.txt)
```

Os testes Go de integração usam PostgreSQL real. O CI (`.github/workflows`) roda Go 1.24, Flutter 3.38.5 e a construção das imagens.

## API

Contrato em [`docs/api/openapi.yaml`](docs/api/openapi.yaml). Sucesso: `{"success": true, "data": ..., "meta": {...}}`. Erro: `{"error": {"code", "message", "details"}}`. Paginação com `page` e `page_size` (máximo 100).

## Licenças

O repositório ainda não tem arquivo `LICENSE`; a escolha da licença do código é pendente. O projeto usa só componentes de código aberto, com as exceções registradas na decisão D04 (provedores de IA pagos opcionais, WhatsApp Cloud API opcional e APNs futura).

| Componente | Licença |
|---|---|
| Flutter, flutter_map | BSD-3-Clause |
| Gin, GORM, golang-migrate, Drift, FastAPI, ONNX Runtime, Mailpit, Ollama, Silero VAD | MIT |
| OpenCV, ntfy (Apache-2.0 e GPL-2.0, dupla) | Apache-2.0 |
| PostgreSQL | PostgreSQL License |
| Mosquitto | EPL-2.0 / EDL-1.0 |
| MinIO e Open-Meteo (serviços, usados sem modificação) | AGPL-3.0 |

Dados externos: OpenStreetMap (ODbL), NASA GIBS (dados abertos) e Open-Meteo (CC BY 4.0). As licenças dos modelos da IA de campo estão em [`inference/MODELS.md`](inference/MODELS.md). Confira a licença de cada dependência no `go.mod` e no `pubspec.lock` antes de redistribuir.
