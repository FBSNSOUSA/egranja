# ADR-0001: Flutter como cliente único

- **Status:** aceita
- **Data:** 2026-12-03
- **Origem:** D01, D03, D33; RN-001, WEB-001 a WEB-004, ARQ-005

## Contexto

A v1 tinha três clientes: app React Native, dashboard React e um app Flutter paralelo. O CI testava o RN, que estava obsoleto, e não o Flutter. Cada regra de negócio e cada tela existia em mais de um lugar.

## Decisão

O **Flutter é o único cliente**, para Android, iOS e Web, e inclui as telas de administração (técnicos, provedores de IA). `mobile/` e `web/` foram removidos da branch; o código ficou preservado na tag local `legacy/react-native-web`. O SDK ficou em `^3.10.0` (Flutter 3.38 estável). O Flutter web atende produtor e técnico; o offline na web é de melhor esforço e o upload usa bytes.

## Consequências

- Uma só base de código e um só conjunto de testes de interface.
- Dependências novas precisam ser compatíveis com o SDK fixado (ex.: `flutter_map` 8.3.x).
- Telas pesadas de gestão no web ficam limitadas ao que o Flutter web entrega; não há dashboard em React.
