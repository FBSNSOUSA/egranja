# =============================================================
# eGranja - Flutter web (build release) servido por nginx  [P1-C]
# -------------------------------------------------------------
# Build args (vem do compose; ver .env.example da raiz):
#   API_BASE_URL  URL da API vista pelo navegador (proxy /api do nginx)
#   WS_URL        URL do WebSocket vista pelo navegador (proxy /ws)
#   E2E           true liga semantica e desliga animacoes (testes Playwright)
# Runtime (env do container):
#   NGINX_PORT        porta em que o nginx escuta (padrao 8080)
#   BACKEND_UPSTREAM  host:porta do backend na rede do compose
# =============================================================
ARG FLUTTER_IMAGE=ghcr.io/cirruslabs/flutter:3.38.5
ARG NGINX_IMAGE=nginxinc/nginx-unprivileged:1.28-alpine

# ---- Stage 1: build ----
FROM ${FLUTTER_IMAGE} AS build
ENV PUB_CACHE=/opt/pub-cache \
    FLUTTER_SUPPRESS_ANALYTICS=true
RUN flutter config --no-analytics >/dev/null && dart --disable-analytics >/dev/null
WORKDIR /app

COPY pubspec.yaml pubspec.lock ./
RUN --mount=type=cache,target=/opt/pub-cache flutter pub get

COPY . .
ARG API_BASE_URL=http://localhost:18000/api/v1
ARG WS_URL=ws://localhost:18000/ws
ARG E2E=false
# --no-web-resources-cdn: CanvasKit servido localmente (internet rural ruim)
RUN --mount=type=cache,target=/opt/pub-cache \
    flutter build web --release --no-web-resources-cdn \
      --dart-define=API_BASE_URL="${API_BASE_URL}" \
      --dart-define=WS_URL="${WS_URL}" \
      --dart-define=E2E="${E2E}"

# ---- Stage 2: nginx nao root ----
FROM ${NGINX_IMAGE}
ENV NGINX_PORT=8080 \
    BACKEND_UPSTREAM=backend:8080 \
    NGINX_ENVSUBST_FILTER="^(NGINX_PORT|BACKEND_UPSTREAM)$"
# o entrypoint do nginx gera /etc/nginx/conf.d/default.conf a partir do template
COPY nginx.conf /etc/nginx/templates/default.conf.template
COPY --from=build /app/build/web /usr/share/nginx/html
EXPOSE 8080
