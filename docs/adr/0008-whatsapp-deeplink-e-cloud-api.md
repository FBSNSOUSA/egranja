# ADR-0008: WhatsApp: deep link por padrão, Cloud API opcional

- **Status:** aceita
- **Data:** 2026-12-03
- **Origem:** D43; WA-001 a WA-011

## Contexto

Enviar relatórios por WhatsApp é um hábito do produtor, mas a API oficial exige uma conta WABA, templates aprovados e tem custo.

## Decisão

O **deep link `wa.me`** continua como padrão, sem custo nem risco. O adaptador da **Cloud API oficial** foi implementado (outbox, templates, webhook com assinatura HMAC e idempotência, opt-in dos destinatários, convite), mas fica **desligado** até alguém configurar a WABA; sem configuração, o envio responde `WHATSAPP_CLOUD_DESABILITADO` em vez de fingir sucesso. O envio exige consentimento específico e respeita o opt-out.

## Consequências

- Funciona hoje sem custo.
- A Cloud API só foi testada com doubles; precisa de homologação na WABA real quando habilitada.
- A WhatsApp Cloud API é a exceção à regra de código aberto (D04).
