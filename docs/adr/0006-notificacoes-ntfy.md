# ADR-0006: Notificações: central in-app e push por ntfy

- **Status:** aceita
- **Data:** 2026-12-03
- **Origem:** D42; INT-002, REQ-002

## Contexto

A v1 dependia do Firebase Cloud Messaging, que não é código aberto e exige conta de terceiro.

## Decisão

Todo aviso passa por um único serviço (`internal/notificacao`): grava na **central in-app** (sempre), envia pelo WebSocket `/ws/usuario` e, conforme as preferências do usuário, faz push por **ntfy** (auto-hospedado) e e-mail por SMTP. O FCM foi removido. A APNs (iOS) fica documentada como evolução. Detalhes em `docs/notificacoes.md`.

## Consequências

- Push no Android e na web sem serviço proprietário.
- iOS não recebe push em segundo plano até a APNs ser implementada.
- O resultado de cada canal fica gravado (`push_status`, `email_status`).
