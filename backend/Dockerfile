# =============================================================
# Granjex Backend - build multi-stage  [OPS-008]
# - binario estatico, sem simbolos de debug (-s -w) e sem caminhos locais (-trimpath)
# - multi-arquitetura via TARGETOS/TARGETARCH (amd64 e arm64)
# - runtime alpine suportado, usuario nao root, sem curl
# - inclui cmd/seed quando existir (so roda com APP_ENV=development, D14)
# =============================================================

ARG GO_IMAGE=golang:1.24-alpine
ARG RUNTIME_IMAGE=alpine:3.22

# ---- Stage 1: build ----
FROM --platform=$BUILDPLATFORM ${GO_IMAGE} AS builder
ARG TARGETOS=linux
ARG TARGETARCH=amd64
ARG VERSION=dev

WORKDIR /src

# cache de dependencias
COPY go.mod go.sum ./
RUN --mount=type=cache,target=/go/pkg/mod go mod download

COPY . .
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    set -eu; \
    export CGO_ENABLED=0 GOOS="$TARGETOS" GOARCH="$TARGETARCH"; \
    LDFLAGS="-s -w -X main.version=${VERSION}"; \
    mkdir -p /out; \
    go build -trimpath -ldflags="$LDFLAGS" -o /out/egranja ./cmd/server; \
    for cmd in seed migrate criar-admin; do \
      if [ -d "./cmd/$cmd" ]; then \
        go build -trimpath -ldflags="$LDFLAGS" -o "/out/egranja-$cmd" "./cmd/$cmd"; \
      fi; \
    done

# ---- Stage 2: runtime ----
FROM ${RUNTIME_IMAGE}

RUN apk add --no-cache ca-certificates tzdata \
 && addgroup -S -g 10001 egranja \
 && adduser -S -D -H -u 10001 -G egranja egranja

ENV TZ=America/Sao_Paulo

WORKDIR /app
COPY --from=builder /out/ /app/
COPY --from=builder /src/migrations /app/migrations

USER 10001:10001
EXPOSE 8080

# wget do busybox (sem curl na imagem). /ready = banco + versao do schema (P1-A).
HEALTHCHECK --interval=15s --timeout=5s --start-period=15s --retries=3 \
    CMD wget -q --tries=1 -O /dev/null http://127.0.0.1:8080/ready || exit 1

ENTRYPOINT ["/app/egranja"]
