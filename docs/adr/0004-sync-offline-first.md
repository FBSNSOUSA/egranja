# ADR-0004: Sync offline-first com fila idempotente

- **Status:** aceita
- **Data:** 2026-12-03
- **Origem:** D30, D31, D32; SYNC-001 a SYNC-007, ARQ-001

## Contexto

O campo tem internet ruim. A v1 gravava no servidor primeiro, usava ids do servidor e não tinha idempotência, então um lote criado offline não recebia registros.

## Decisão

As telas leem e gravam sempre no aparelho (Drift): uma transação grava o registro e a operação na fila (`sync_outbox`). O **id é um UUID v4 do cliente**, válido no servidor. Cada operação tem `op_id` (PK em `sync_ops`, idempotente). `updated_at` é do servidor, por trigger. A exclusão vira tombstone (`deleted_at`). O push aceita até 200 operações; o pull é por delta com cursor. Registros diários são eventos independentes: dois aparelhos no mesmo dia **somam**; a edição do mesmo registro segue "último a escrever vence" pelo relógio do servidor, com log de conflito. No logout com pendências o app tenta enviar antes e só descarta com confirmação. O protocolo está em `docs/sync.md`.

## Consequências

- O contrato do `/sync` pôde quebrar (sem app em campo, D70).
- Entidade nova só entra no sync seguindo o passo a passo de `docs/sync.md`.
- Edições concorrentes do mesmo registro podem perder a escrita mais antiga, mas o conflito fica registrado.
