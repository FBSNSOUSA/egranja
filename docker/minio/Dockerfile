# =============================================================
# eGranja - MinIO (servidor + cliente mc) compilado do codigo-fonte oficial
# -------------------------------------------------------------
# Por que compilar: a MinIO Inc. deixou de publicar imagens da edicao
# comunitaria no Docker Hub e no Quay (out/2025). O codigo continua
# AGPLv3 no GitHub; compilamos tags fixas para ter build reprodutivel.
# Troca futura por SeaweedFS ou Garage: ver D41 e SUBIR_AMBIENTE.md.
# =============================================================
ARG GO_IMAGE=golang:1.24-alpine
ARG RUNTIME_IMAGE=alpine:3.22

FROM ${GO_IMAGE} AS build
ARG MINIO_TAG=RELEASE.2025-10-15T17-29-55Z
ARG MC_TAG=RELEASE.2025-08-13T08-35-41Z
RUN apk add --no-cache git
ENV CGO_ENABLED=0 GOFLAGS=-trimpath GOTOOLCHAIN=auto
WORKDIR /src
# gen-ldflags.go (do proprio repositorio) grava versao/commit no binario
RUN --mount=type=cache,target=/go/pkg/mod --mount=type=cache,target=/root/.cache/go-build \
    git clone --depth 1 --branch "${MINIO_TAG}" https://github.com/minio/minio.git minio \
 && cd minio && go build -ldflags "-s -w $(go run buildscripts/gen-ldflags.go)" -o /out/minio .
RUN --mount=type=cache,target=/go/pkg/mod --mount=type=cache,target=/root/.cache/go-build \
    git clone --depth 1 --branch "${MC_TAG}" https://github.com/minio/mc.git mc \
 && cd mc && go build -ldflags "-s -w $(go run buildscripts/gen-ldflags.go)" -o /out/mc .

FROM ${RUNTIME_IMAGE}
ARG MINIO_TAG=RELEASE.2025-10-15T17-29-55Z
LABEL org.opencontainers.image.title="egranja-minio" \
      org.opencontainers.image.version="${MINIO_TAG}" \
      org.opencontainers.image.licenses="AGPL-3.0-or-later"
RUN apk add --no-cache ca-certificates \
 && addgroup -S minio && adduser -S -G minio -h /data minio \
 && mkdir -p /data && chown minio:minio /data
COPY --from=build /out/minio /out/mc /usr/local/bin/
USER minio
ENV MC_CONFIG_DIR=/tmp/.mc
EXPOSE 9000 9001
VOLUME ["/data"]
ENTRYPOINT ["minio"]
CMD ["server", "/data", "--console-address", ":9001"]
