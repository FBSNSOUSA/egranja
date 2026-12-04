# ADR-0014: Go e ferramentas executados em Docker

- **Status:** aceita
- **Data:** 2026-12-03
- **Origem:** D14, OPS-013; scripts/go.sh, scripts/dev.sh

## Contexto

As máquinas de desenvolvimento (inclusive Windows) não têm Go nem Flutter instalados de forma consistente, e os testes de integração precisam de PostgreSQL real.

## Decisão

Tudo roda em containers: o backend compila em imagem multi-arch, não root e sem curl; `scripts/go.sh` executa o Go 1.24 num container (com cache em volumes); `make test` sobe um Postgres descartável e roda Go e Flutter em containers; `make up` sobe o compose de desenvolvimento com versões fixas e portas em `127.0.0.1`. Segredos vêm do `.env`, sem valores padrão. O seed saiu das migrations e roda só com `APP_ENV=development` (`make seed-dev`).

## Consequências

- Basta Docker para desenvolver e testar.
- O primeiro build é lento (imagens e caches).
- O compose é de desenvolvimento; TLS, backup e produção ficam para um compose próprio.
