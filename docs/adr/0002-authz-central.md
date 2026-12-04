# ADR-0002: Autorização central por cadeia de recursos

- **Status:** aceita
- **Data:** 2026-12-03
- **Origem:** D11, D10; GO-001 a GO-004, SEC-001, SEC-002, SEC-009, SEC-010

## Contexto

Na v1 cada handler decidia sozinho quem podia ver o quê, e várias rotas com `:id` de recurso filho (pesagem, mensagem, vacinação) não checavam o dono. Havia risco de acesso indevido entre produtores (BOLA).

## Decisão

Todo acesso passa por `internal/authz`. Cada rota com `:id` de granja, galpão ou lote usa um middleware com a **ação explícita** (`Read`, `Write`, `Manage`, `Chat`, `Registro`, `ReadGestao`). O middleware valida a cadeia filho, lote, galpão, granja e depois dono, técnico vinculado (`tecnico_produtores`) ou colaborador com a permissão adequada (`editor`, `visualizador`, `operador`). O handler só lê o recurso já autorizado do contexto. Existe o papel `admin` (plataforma); o cadastro público cria apenas `produtor`. As listagens escopam no repositório. No sync, a autorização é por operação.

## Consequências

- Regra única e testável (há testes de BOLA em `server/bola_test.go`).
- Rota nova precisa declarar a ação, o que é um custo deliberado.
- `visualizador` nunca escreve; `operador` só registra (`Registro`) e não lê gestão (`ReadGestao`).
