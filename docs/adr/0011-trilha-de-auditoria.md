# ADR-0011: Trilha de auditoria no lugar de "blockchain"

- **Status:** aceita
- **Data:** 2026-12-03
- **Origem:** D17; SEC-019, GO-006

## Contexto

A v1 chamava de blockchain uma cadeia de hashes interna e sem âncora externa, o que promete mais do que entrega; a inclusão concorrente podia bifurcar a cadeia.

## Decisão

Passa a se chamar **trilha de auditoria** (`internal/trilha`). Cada bloco guarda o SHA-256 encadeado; a verificação recalcula o hash de cada bloco; a inclusão é serializada por advisory lock do Postgres. O certificado diz o que garante: **integridade interna**, não âncora externa. Eventos do lote (como pesagem, mortalidade, sanidade, GTA e o fechamento) são gravados na trilha; o fechamento usa a mesma transação.

## Consequências

- Adulteração direta no banco é detectável, mas quem controla o banco pode reescrever toda a cadeia.
- Uma âncora externa (carimbo de tempo) fica como evolução possível.
