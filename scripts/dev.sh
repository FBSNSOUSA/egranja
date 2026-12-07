#!/bin/sh
# =============================================================
# Granjex - comandos do ambiente de desenvolvimento
# Funciona em Linux, macOS e Windows (Git Bash), so com Docker.
# O Makefile da raiz apenas chama este script; sem `make`, use direto:
#   sh scripts/dev.sh up            sobe tudo (PROFILES="ia-local clima-local" opcional)
#   sh scripts/dev.sh infra         sobe so a infraestrutura (postgres, minio, mosquitto, ntfy)
#   sh scripts/dev.sh down          derruba (mantem os volumes)
#   sh scripts/dev.sh reset         derruba e APAGA os volumes (pede CONFIRM=1)
#   sh scripts/dev.sh logs [svc]    acompanha os logs
#   sh scripts/dev.sh ps            estado e healthchecks
#   sh scripts/dev.sh migrate       aplica as migrations (golang-migrate)
#   sh scripts/dev.sh seed-dev      cria contas e dados de teste (so APP_ENV=development)
#   sh scripts/dev.sh test          testes Go (com Postgres descartavel) e Flutter
#   sh scripts/dev.sh e2e           build web com E2E=true e roda a suite Playwright (e2e/)
#   sh scripts/dev.sh config        valida o compose
#   sh scripts/dev.sh ollama-pull   baixa um modelo no Ollama (MODEL=llama3.2:3b)
#   sh scripts/dev.sh ia-gemini-primeiro  Gemini 1o na ordem de IA (depois do seed e da E2E)
# =============================================================
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
# caminho no formato do Docker Desktop quando estamos no Git Bash
ROOT_DOCKER=$(pwd -W 2>/dev/null || pwd)
export MSYS_NO_PATHCONV=1

ENV_FILE="${ENV_FILE:-.env}"
COMPOSE_FILE="docker/docker-compose.yml"
MIGRATE_IMAGE="migrate/migrate:v4.19.1"
POSTGRES_IMAGE="postgres:16-alpine"
FLUTTER_IMAGE="ghcr.io/cirruslabs/flutter:3.38.5"
PLAYWRIGHT_IMAGE="${PLAYWRIGHT_IMAGE:-mcr.microsoft.com/playwright:v1.49.1-noble}"

die() { echo "erro: $*" >&2; exit 1; }
info() { echo ">> $*"; }

need_env() {
  [ -f "$ENV_FILE" ] || die "arquivo $ENV_FILE nao encontrado. Rode: cp .env.example .env"
}

# le uma variavel do .env sem executar o arquivo
env_get() {
  v=$(grep -E "^$1=" "$ENV_FILE" 2>/dev/null | tail -n 1 | cut -d= -f2- | tr -d '\r')
  [ -n "$v" ] && echo "$v" || echo "${2:-}"
}

compose() {
  # shellcheck disable=SC2046  # divisao intencional das flags de perfil
  docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" $(profile_flags) "$@"
}

profile_flags() {
  for p in ${PROFILES:-}; do printf -- '--profile %s ' "$p"; done
}

cmd_up() {
  need_env
  info "subindo o ambiente (pode demorar no primeiro build: MinIO e Flutter web sao compilados)"
  compose up -d --build --wait "$@"
  compose ps
  web=$(env_get WEB_PORT 18000); api=$(env_get BACKEND_PORT 18080)
  echo ""
  echo "  App (Flutter web): http://localhost:$web"
  echo "  API:               http://localhost:$api   (/health, /ready)"
  echo "  MinIO console:     http://localhost:$(env_get MINIO_CONSOLE_PORT 19001)"
  echo "  ntfy:              http://localhost:$(env_get NTFY_PORT 18090)"
}

cmd_infra() {
  need_env
  compose up -d --build --wait postgres minio minio-setup mosquitto ntfy ntfy-setup
  compose ps
}

cmd_down() { need_env; compose down --remove-orphans; }

cmd_reset() {
  need_env
  [ "${CONFIRM:-}" = "1" ] || die "isto apaga banco, arquivos e filas. Rode com CONFIRM=1"
  compose down --remove-orphans --volumes
}

cmd_logs() { need_env; compose logs -f --tail=200 "$@"; }
cmd_ps() { need_env; compose ps -a; }
cmd_config() { need_env; compose config --quiet && info "compose valido"; }

cmd_migrate() {
  need_env
  compose up -d --wait postgres
  compose run --rm migrate
}

cmd_seed_dev() {
  need_env
  [ "$(env_get APP_ENV)" = "development" ] || die "seed so roda com APP_ENV=development (D14)"
  compose up -d --wait postgres
  compose run --rm migrate
  compose build backend
  if ! docker run --rm --entrypoint /bin/sh egranja/backend:dev -c 'test -x /app/egranja-seed'; then
    die "o binario cmd/seed ainda nao existe no backend (entregue pelo P1-A)"
  fi
  compose run --rm --no-deps -e APP_ENV=development --entrypoint /app/egranja-seed backend
}

cmd_test() {
  suffix=$$
  net="egranja-test-$suffix"; pg="pg-egranja-test-$suffix"
  cleanup() {
    docker rm -f "$pg" >/dev/null 2>&1 || true
    docker network rm "$net" >/dev/null 2>&1 || true
  }
  trap cleanup EXIT INT TERM

  info "Postgres de teste ($pg na rede $net)"
  docker network create "$net" >/dev/null
  docker run -d --name "$pg" --network "$net" \
    -e POSTGRES_PASSWORD=test -e POSTGRES_DB=egranja_test "$POSTGRES_IMAGE" >/dev/null
  i=0
  until docker exec "$pg" pg_isready -U postgres -d egranja_test >/dev/null 2>&1; do
    i=$((i + 1)); [ $i -le 60 ] || die "Postgres de teste nao ficou pronto"; sleep 1
  done
  db="postgres://postgres:test@$pg:5432/egranja_test?sslmode=disable"

  if ! ls backend/migrations/*.up.sql >/dev/null 2>&1; then
    info "sem migrations no formato golang-migrate (*.up.sql); pulando (P1-A)"
  elif [ "${SKIP_MIGRATE:-}" != "1" ]; then
    info "aplicando migrations no banco de teste"
    docker run --rm --network "$net" -v "$ROOT_DOCKER/backend/migrations:/migrations:ro" \
      "$MIGRATE_IMAGE" -path=/migrations -database "$db" up
  fi

  info "testes Go"
  GO_NETWORK="$net" GO_ENV="-e TEST_DATABASE_URL=$db" sh scripts/go.sh backend test ./...

  info "testes Flutter"
  # Padrao: Flutter em container (no Windows, o Flutter local exige o
  # "Modo de desenvolvedor" para symlinks de plugins). FLUTTER_LOCAL=1 usa o local.
  if [ "${FLUTTER_LOCAL:-}" = "1" ] && command -v flutter >/dev/null 2>&1; then
    (cd flutter_app && flutter test)
  else
    # copia o codigo sem .dart_tool/build do host (caminhos Windows) para o container
    docker run --rm -v "$ROOT_DOCKER/flutter_app:/src:ro" -v egranja-pubcache:/root/.pub-cache \
      "$FLUTTER_IMAGE" sh -c 'mkdir -p /app && tar -C /src --exclude=./.dart_tool --exclude=./build -cf - . | tar -C /app -xf - && cd /app && flutter pub get >/dev/null && flutter test'
  fi
}

cmd_e2e() {
  need_env
  [ -d e2e ] || die "a suite e2e/ ainda nao existe (entregue no P4)"
  info "build do flutter-web com E2E=true e subida do ambiente"
  export WEB_E2E=true
  # A suite usa a previsao simulada (a Open-Meteo publica tem cota por IP).
  export CLIMA_PROVEDOR=fixture
  compose up -d --build --wait
  web=$(env_get WEB_PORT 18000)
  cid=$(compose ps -q flutter-web)
  [ -n "$cid" ] || die "flutter-web nao esta rodando"
  # Os specs de IA esperam as respostas simuladas do mock: ele vai em 1o na
  # ordem global (o reset/seed pode deixar o Gemini do .env em 1o).
  info "mock em 1o na ordem de IA"
  ia_ordem mock
  # O Playwright compartilha a rede do flutter-web: http://localhost:<porta>
  # e contexto seguro (WebCrypto/armazenamento seguro funcionam).
  # O Mailpit e visto pelo nome do servico (mailpit:8025); node_modules fica
  # num volume. Filtro opcional: E2E_ARGS="tests/01-auth.spec.ts -g login".
  # Capturas para revisão (specs 13/14): TELAS_DIR=/telas/<pasta> grava em
  # docs/refatoracao/telas-granjex/<pasta>.
  # shellcheck disable=SC2086  # E2E_ARGS e dividido de proposito
  docker run --rm --ipc=host --network "container:$cid" \
    -v "$ROOT_DOCKER/e2e:/e2e" -v egranja-e2e-node-modules:/e2e/node_modules -w /e2e \
    -e BASE_URL="http://localhost:$web" -e MAILPIT_URL="http://mailpit:8025" -e CI="${CI:-}" \
    -e E2E_WORKERS="${E2E_WORKERS:-2}" \
    -v "$ROOT_DOCKER/docs/refatoracao/telas-granjex:/telas" -e TELAS_DIR="${TELAS_DIR:-}" \
    "$PLAYWRIGHT_IMAGE" sh -c "npm ci --silent && npx playwright test ${E2E_ARGS:-}"
  info "relatorio HTML: e2e/playwright-report/index.html"
  info "o flutter-web ficou com E2E=true (so liga a semantica e desliga animacoes)"
}

# Ordem global de IA: ia_ordem gemini|mock (o outro provedor vai em seguida).
ia_ordem() {
  bcid=$(compose ps -q backend)
  [ -n "$bcid" ] || die "backend nao esta rodando"
  docker run --rm --network "container:$bcid" -v "$ROOT_DOCKER/scripts:/s:ro" \
    -e API="http://localhost:8080" -e PRIMEIRO="$1" "$PLAYWRIGHT_IMAGE" node /s/ia-gemini-primeiro.mjs
}

cmd_ia_gemini_primeiro() {
  need_env
  # Gemini 1o (mock em seguida) na ordem global de IA. A suite E2E espera o
  # mock em 1o (respostas simuladas) e o coloca la antes de rodar: rode isto
  # depois dela, para uso manual.
  ia_ordem gemini
}

cmd_ollama_pull() {
  need_env
  PROFILES="${PROFILES:-} ia-local"
  compose up -d --wait ollama
  compose exec ollama ollama pull "${MODEL:-llama3.2:3b}"
}

usage() { sed -n '3,18p' "$0" | sed 's/^# \{0,1\}//'; }

c="${1:-help}"; [ $# -gt 0 ] && shift
case "$c" in
  up) cmd_up "$@" ;;
  infra) cmd_infra ;;
  down) cmd_down ;;
  reset) cmd_reset ;;
  logs) cmd_logs "$@" ;;
  ps) cmd_ps ;;
  config) cmd_config ;;
  migrate) cmd_migrate ;;
  seed-dev) cmd_seed_dev ;;
  test) cmd_test ;;
  e2e) cmd_e2e ;;
  ollama-pull) cmd_ollama_pull ;;
  ia-gemini-primeiro) cmd_ia_gemini_primeiro ;;
  help|-h|--help) usage ;;
  *) usage; die "comando desconhecido: $c" ;;
esac
