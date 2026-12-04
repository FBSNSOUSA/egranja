# ADR-0013: Operador de galpão e modo terminal

- **Status:** aceita
- **Data:** 2026-12-03
- **Origem:** P3-D (L3, L7); D11

## Contexto

Quem registra no galpão é muitas vezes um funcionário com um tablet compartilhado, sem e-mail e com luvas, que não deve ver financeiro nem gestão.

## Decisão

Existe a permissão de colaborador **`operador`**, que pode apenas registrar (`Registro`) e não lê dados de gestão (`ReadGestao`). O **terminal** é um dispositivo cadastrado por galpão com chave própria (`X-Terminal-Key`); o operador entra com **PIN** e recebe um token de terminal. Um guard (`TerminalGuard`) restringe o token a uma **whitelist de rotas**, preso ao galpão do dispositivo, e confere se o dispositivo não foi revogado. A interface tem teclado grande e registro offline pela fila de sync.

## Consequências

- O login por PIN **exige rede** (o registro depois dele funciona offline).
- Revogar o dispositivo bloqueia o token no próximo pedido.
- A whitelist precisa ser atualizada quando uma rota de registro nova entra no terminal.
