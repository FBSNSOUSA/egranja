# eGranja — Subir o ambiente de desenvolvimento

> **Rascunho do P1-C.** O P4 finaliza este documento depois da validação de ponta a ponta.
> Os itens marcados com **(P1-A)** dependem da entrega do pacote de backend
> (migrations no formato golang-migrate, `cmd/seed`, `/health` e `/ready`).

Este guia parte de um **clone limpo**, no Windows ou no Linux. Tudo roda em Docker:
não é preciso instalar Go, Postgres, MinIO nem Node.

## 1. Pré-requisitos

| Ferramenta | Windows | Linux |
|---|---|---|
| Git | Git for Windows (inclui o **Git Bash**) | pacote `git` |
| Docker | Docker Desktop 4.x (WSL 2), **aberto** | Docker Engine 24+ com o plugin `docker compose` v2 |
| `make` (opcional) | `winget install ezwinports.make` ou `choco install make` | pacote `make` |
| Flutter 3.38.5 (opcional) | só para rodar o app fora do Docker (mobile, `flutter run`) | idem |

Sem `make`, todo alvo tem equivalente direto: `sh scripts/dev.sh <alvo>`.
No Windows, rode os comandos no **Git Bash** (não no PowerShell/cmd).

Recursos: reserve ~6 GB de RAM para o Docker e ~10 GB de disco no primeiro build.

## 2. Primeira subida

```bash
git clone <url-do-repositorio> egranja
cd egranja
cp .env.example .env          # valores de DESENVOLVIMENTO; troque as senhas se quiser
make up                       # ou: sh scripts/dev.sh up
make seed-dev                 # contas e dados de teste (P1-A)
```

O `make up` faz o build e espera todos os healthchecks ficarem verdes (`docker compose up --wait`).
O **primeiro** build demora: o MinIO é compilado do código-fonte oficial (~6 min) e o
Flutter web é compilado em release (~5–10 min). Os builds seguintes usam cache.

Ordem de subida (garantida pelo compose):

```
postgres ──► migrate (golang-migrate: backend/migrations) ──┐
minio ─────► minio-setup (bucket + usuário da aplicação) ────┤
mosquitto (senha + ACL gerados na subida) ───────────────────┼──► backend (/ready) ──► flutter-web (nginx)
ntfy ──────► ntfy-setup (usuário publicador) ────────────────┘
mailpit (SMTP de teste: todo e-mail do backend fica preso nele)
```

## 3. Endereços e portas

Todas as portas são publicadas **só em `127.0.0.1`** (variável `BIND_ADDR`). A faixa foi
escolhida para não colidir com instalações comuns (5432, 8080, 9000, 1883, 3000…).
Todas são configuráveis no `.env`.

| Serviço | URL / porta no host | Variável | Na rede do compose |
|---|---|---|---|
| **App (Flutter web)** | http://localhost:18000 | `WEB_PORT` | `flutter-web:18000` |
| API (backend) | http://localhost:18080 — `/health`, `/ready`, `/api/v1` | `BACKEND_PORT` | `backend:8080` |
| PostgreSQL 16 | `localhost:15432` (db/usuário/senha do `.env`) | `POSTGRES_PORT` | `postgres:5432` |
| MinIO API (S3) | http://localhost:19000 | `MINIO_API_PORT` | `minio:9000` |
| MinIO console | http://localhost:19001 (login `MINIO_ROOT_*`) | `MINIO_CONSOLE_PORT` | `minio:9001` |
| Mosquitto (MQTT) | `localhost:11883` (usuário e senha obrigatórios) | `MQTT_PORT` | `mosquitto:1883` |
| ntfy (push) | http://localhost:18090 | `NTFY_PORT` | `ntfy:80` |
| **Mailpit** (e-mails de dev) | http://127.0.0.1:18025 — caixa de entrada web | `MAILPIT_UI_PORT` | SMTP em `mailpit:1025` |
| Ollama (perfil `ia-local`) | http://localhost:11435 | `OLLAMA_PORT` | `ollama:11434` |
| Open-Meteo (perfil `clima-local`) | http://localhost:18085 | `OPEN_METEO_PORT` | `open-meteo:8080` |
| inference (perfil `inference`, P3-B) | http://localhost:18086 | `INFERENCE_PORT` | `inference:8000` |

O app web fala com a API pelo **mesmo endereço** (`/api` e `/ws` passam pelo nginx), então não há CORS no navegador.

### E-mails de desenvolvimento (Mailpit)

O backend envia e-mail (redefinição de senha e as notificações com canal de e-mail) para o
**Mailpit**, um SMTP de teste (MIT) que **não entrega nada para fora**: tudo fica na caixa de
entrada web em **http://127.0.0.1:18025**. Para testar "Esqueci a senha": peça a redefinição
no app, abra o e-mail no Mailpit e clique no link (`/#/redefinir-senha?token=...`), que abre a
tela de nova senha do app. Em produção, aponte `SMTP_*` para um servidor real.

## 4. Contas de teste

Criadas por `make seed-dev` (só com `APP_ENV=development`). A lista oficial fica em
`docs/refatoracao/CREDENCIAIS_TESTE.md` **(P1-A)**: admin, 2 produtores, 1 técnico vinculado e
1 colaborador visualizador.

## 5. Comandos do dia a dia

| Ação | `make` | sem make |
|---|---|---|
| Subir tudo | `make up` | `sh scripts/dev.sh up` |
| Subir só a infraestrutura | `make infra` | `sh scripts/dev.sh infra` |
| Estado / healthchecks | `make ps` | `sh scripts/dev.sh ps` |
| Logs (um serviço) | `make logs SVC=backend` | `sh scripts/dev.sh logs backend` |
| Aplicar migrations | `make migrate` | `sh scripts/dev.sh migrate` |
| Dados de teste | `make seed-dev` | `sh scripts/dev.sh seed-dev` |
| Testes Go + Flutter | `make test` | `sh scripts/dev.sh test` |
| Testes de uso humano (Playwright) | `make e2e` | `sh scripts/dev.sh e2e` |
| Derrubar (mantém dados) | `make down` | `sh scripts/dev.sh down` |
| Apagar tudo (volumes) | `make reset CONFIRM=1` | `CONFIRM=1 sh scripts/dev.sh reset` |
| Validar o compose | `make config` | `sh scripts/dev.sh config` |

`make test` sobe um Postgres descartável numa rede própria, aplica as migrations, roda
`go test ./...` (com `TEST_DATABASE_URL`) via `scripts/go.sh` e depois `flutter test`
em container (`FLUTTER_LOCAL=1` usa o Flutter instalado; no Windows ele exige o
"Modo de desenvolvedor" ligado, por causa dos symlinks de plugins). O Postgres é removido no fim.

`make e2e` recompila o Flutter web com `--dart-define=E2E=true` e roda a suíte `e2e/`
(P4) num container do Playwright que compartilha a rede do `flutter-web`. Depois, rode
`make up` para voltar ao build normal.

## 6. Perfis opcionais

```bash
make up PROFILES=ia-local                    # Ollama (IA local, OSS)
make ollama-pull MODEL=llama3.2:3b           # baixa um modelo
make up PROFILES="ia-local clima-local"      # + Open-Meteo auto-hospedado
```

- **ia-local**: cadastre no app (administração de provedores de IA) um provedor
  compatível-OpenAI com URL `http://ollama:11434/v1`.
- **clima-local**: o `open-meteo-sync` baixa o modelo GFS 0,25° (vários GB) e atualiza a
  cada hora. Aponte o backend para ele com `OPEN_METEO_BASE_URL=http://open-meteo:8080`
  no `.env`. Em dev, a API pública é suficiente (D44).
- **inference**: o serviço de IA de campo nasce no P3-B; o bloco já está previsto
  (comentado) no compose.

## 7. Celular e emulador

- **Emulador Android**: a API está em `http://10.0.2.2:18080/api/v1` (o emulador enxerga
  o `127.0.0.1` do PC como `10.0.2.2`).
  `flutter run --dart-define=API_BASE_URL=http://10.0.2.2:18080/api/v1 --dart-define=WS_URL=ws://10.0.2.2:18080/ws`
- **Celular físico na mesma rede**: troque `BIND_ADDR` no `.env` pelo IP do PC
  (ex.: `192.168.0.10`), rode `make up` e use esse IP no `--dart-define`. **Volte para
  `127.0.0.1` depois**: com outro IP, banco, MinIO e MQTT ficam acessíveis na rede.

## 8. Segurança do ambiente de desenvolvimento

- O compose **não sobe** se faltar um segredo no `.env` (`${VAR:?}`): não há senha padrão escondida.
- O `.env` nunca é versionado. Os valores do `.env.example` são só para desenvolvimento local.
- Mosquitto sem acesso anônimo: o arquivo de senhas e a ACL são gerados na subida a partir
  do `.env` (`docker/mosquitto/entrypoint.sh`). Cada gateway usa como usuário o UUID do
  galpão e só publica em `egranja/<galpao_id>/#`.
- **Mosquitto e o volume do dynamic-security:** usuários, senhas e ACL do broker ficam em
  `/mosquitto/data/dynamic-security.json`, no volume `egranja_mosquitto_data`. O arquivo é
  criado **só na primeira subida** (por isso os gateways cadastrados sobrevivem a reinícios).
  Se você **mudar `MQTT_BACKEND_USER` ou `MQTT_BACKEND_PASSWORD` no `.env`**, o broker continua
  com a senha antiga e o backend não conecta (`not authorized`). Apague o volume e suba de novo:
  `docker compose -f docker/docker-compose.yml stop mosquitto`, `docker compose -f
  docker/docker-compose.yml rm -f mosquitto`, `docker volume rm egranja_mosquitto_data` e
  `sh scripts/dev.sh up`. **Atenção:** os gateways cadastrados perdem a credencial MQTT (o
  backend não guarda a senha deles) e precisam ser cadastrados de novo. Para trocar a senha
  sem apagar nada:
  `mosquitto_ctrl -u <usuario> -P <senha-antiga> dynsec setClientPassword <usuario> <nova>`.
- MinIO: o root (`MINIO_ROOT_*`) é só para o console. O backend usa `STORAGE_ACCESS_KEY`,
  criado pelo `minio-setup` com policy restrita ao bucket.
- ntfy com `deny-all`: só usuários autenticados publicam ou assinam.
- **Este compose não é de produção.** Produção exige: TLS (MQTT 8883, HTTPS), nenhuma porta de
  banco/storage/broker publicada, segredos gerados, backup (pg_dump + espelho do bucket) e
  imagens publicadas num registry próprio. Um `docker-compose.prod.yml` fica para depois.

### MinIO: por que é compilado

A MinIO Inc. deixou de publicar imagens da edição comunitária no Docker Hub e no Quay em 2025.
O `docker/minio/Dockerfile` compila as tags oficiais (servidor
`RELEASE.2025-10-15T17-29-55Z`, cliente `RELEASE.2025-08-13T08-35-41Z`, AGPL-3.0) a partir do
GitHub. Para trocar por outro storage S3 aberto (SeaweedFS — Apache-2.0, ou Garage — AGPL),
basta substituir os serviços `minio`/`minio-setup` mantendo as variáveis `STORAGE_*` (D41).

## 9. Problemas comuns

| Sintoma | Causa / solução |
|---|---|
| `required variable X is missing a value` | Falta a variável no `.env`. Compare com o `.env.example`. |
| `arquivo .env nao encontrado` | `cp .env.example .env` na raiz. |
| `bind: address already in use` / `forbidden by its access permissions` | Porta ocupada ou reservada pelo Windows (Hyper-V). Veja `netsh interface ipv4 show excludedportrange protocol=tcp` e troque a porta no `.env`. |
| `migrate` falha com `no migration found` / `file does not exist` | As migrations ainda não estão no formato `NNNNNN_nome.up.sql` **(P1-A)**. |
| `backend` fica `unhealthy` | O `/ready` ainda não existe **(P1-A)**, ou o schema está desatualizado: `make logs SVC=backend`. |
| Scripts com `\r: command not found` | Fim de linha CRLF. O `.gitattributes` força LF; rode `git add --renormalize .` ou clone de novo. |
| Primeiro `make up` muito lento | Normal: MinIO e Flutter web são compilados. Use `make infra` para subir só a infraestrutura. |
| Backend não conecta no MQTT (`not authorized`) depois de mudar a senha | O dynamic-security guardou a senha antiga no volume `egranja_mosquitto_data`. Veja a seção 8: apague o volume e suba de novo. |
| E-mail de redefinição "não chega" | Em dev ele vai para o Mailpit: http://127.0.0.1:18025. |

## 10. Linux

Os mesmos comandos funcionam. Se o seu usuário não estiver no grupo `docker`, use
`sudo` ou adicione-o (`sudo usermod -aG docker $USER` e faça logout/login).
