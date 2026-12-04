# ADR-0007: Storage de mídia por interface S3

- **Status:** aceita
- **Data:** 2026-12-03
- **Origem:** D41; INT-001, IA-001, SEC-016

## Contexto

O upload da v1 devolvia uma URL e descartava o arquivo; o MinIO não era usado de verdade.

## Decisão

O backend usa uma **interface S3 genérica**. No desenvolvimento roda o MinIO (versão fixada, compilada da tag oficial); a troca por SeaweedFS ou Garage fica documentada. O upload grava de verdade (direto por `POST /upload` ou por URL pré-assinada em `/midias/presign` e `/confirmar`) e a leitura é por URL pré-assinada, com autorização por lote ou granja. O tipo do arquivo é verificado pelo conteúdo.

## Consequências

- Mídia do chat, fotos e áudios têm dono e autorização.
- O MinIO é AGPL; usá-lo sem modificação como serviço é o cenário previsto.
- A retenção é aplicada por jobs (ADR-0012).
