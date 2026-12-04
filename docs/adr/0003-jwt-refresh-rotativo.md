# ADR-0003: JWT de acesso curto e refresh rotativo

- **Status:** aceita
- **Data:** 2026-12-03
- **Origem:** D12, D13, D15; SEC-003, SEC-004, SEC-006, IOT-003

## Contexto

A v1 usava tokens longos, aceitava o refresh como acesso, aceitava JWT na URL do WebSocket e subia com segredo padrão.

## Decisão

O JWT de acesso vale 30 minutos e tem a claim `typ=access`. O refresh vale 30 dias, é **rotativo**, fica numa tabela com revogação e existe logout no servidor (`POST /auth/logout`, com opção de encerrar todas as sessões). O refresh não serve como acesso, nem no WebSocket, que usa **ticket de uso único** (`POST /ws/ticket`). `JWT_SECRET` e as chaves de cifragem são obrigatórios fora de `APP_ENV=development`. Login, cadastro, refresh e esqueci-a-senha têm limites de taxa próprios; o IP real só vale atrás de `TRUSTED_PROXIES`.

## Consequências

- O cliente precisa renovar o token e tratar a rotação (o Flutter faz isso no cliente de API).
- Roubo de refresh é detectável e revogável.
- O backend não sobe sem segredos configurados em ambientes não dev.
