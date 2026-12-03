#!/bin/sh
# Roda o Go 1.24 dentro de um container (para maquinas sem Go instalado).
# Uso:   sh scripts/go.sh <diretorio-do-modulo> <args do go>
# Ex.:   sh scripts/go.sh backend test ./...
# Var:   GO_NETWORK=<rede-docker>  -> conecta o container a uma rede (ex.: para testes com Postgres)
#        GO_ENV="-e K=V -e K2=V2"  -> variaveis extras para o container
set -e
dir=$(cd "$1" && (pwd -W 2>/dev/null || pwd)); shift
net=""; [ -n "$GO_NETWORK" ] && net="--network $GO_NETWORK"
MSYS_NO_PATHCONV=1 docker run --rm $net $GO_ENV -v "$dir":/src -w /src \
  -v egranja-gomod:/go/pkg/mod -v egranja-gocache:/root/.cache/go-build \
  golang:1.24-alpine sh -c 'apk add --no-cache git gcc musl-dev >/dev/null 2>&1; go "$@"' go "$@"
