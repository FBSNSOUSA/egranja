# Relatório final da refatoração eGranja v2

Branch de origem: `refactor/egranja-v2` (base `2fe4b00`, com as Fases 1, 2 e 3 integradas). Linha de base "antes": commit `1337619` (v1, 2026-03-23). Este relatório descreve o estado do código e do git; os testes de uso humano (E2E) e o ambiente do zero são validados em paralelo pelo agente de QA, e seus resultados não estão aqui.

## 1. Achados dos diagnósticos

Fonte: os nove relatórios em `docs/refatoracao/diagnostico/`. Metodologia:

1. Extraíram-se os IDs de cada relatório (`SEC-009`, `GO-007` etc.) e cruzaram-se com os IDs citados entre colchetes nas mensagens dos 155 commits entre `1337619` e a base. Um ID citado em commit conta como **fechado**; os hashes entre parênteses são os dois primeiros commits que o citam.
2. Os IDs sem commit foram triados contra o código atual (leitura de arquivos e grep) em **fechado sem ID no commit**, **aberto**, **aceito** (decisão em `DECISOES.md`), **superado** (o alvo deixou de existir, como `mobile/` e `web/` pela D01) e **não verificado** (sem prova em até três buscas; tratar como aberto).
3. As propostas `ADR-001` a `ADR-010` do relatório de arquitetura e os tokens `US-03`, `GOES-16` e `GOES-19` não são achados e foram excluídos da contagem. As propostas de ADR viraram `docs/adr/0001` a `0014`.

Limite do método: citar um ID no commit indica que o commit tratou dele, não que a correção cobre todo o texto do achado. A triagem de itens "fechados sem ID" cita a evidência que foi encontrada.

### Resumo

| Relatorio | Achados | Fechados | Abertos | Aceitos | Superados | Nao verificados |
|---|---|---|---|---|---|---|
| Arquitetura, backend e banco | 48 | 36 | 6 | 0 | 0 | 6 |
| Dominio e requisitos | 51 | 36 | 12 | 2 | 1 | 0 |
| Flutter, sync e UX | 36 | 31 | 4 | 0 | 1 | 0 |
| IA de campo | 20 | 19 | 1 | 0 | 0 | 0 |
| Integracoes, WhatsApp e IoT | 54 | 49 | 2 | 3 | 0 | 0 |
| Mapa e tempo | 13 | 9 | 2 | 1 | 0 | 1 |
| Seguranca e LGPD | 39 | 35 | 1 | 0 | 0 | 3 |
| Web, QA e DevOps | 45 | 26 | 5 | 0 | 14 | 0 |
| **Total** | **306** | **241** | **33** | **6** | **16** | **10** |

### Benchmark Avetech (lacunas L e I)

O relatório `benchmark-avetech.md` usa IDs próprios (L1 a L12 e I1 a I8), citados nos commits do P3-D.

| Item | Situação | Commits |
|---|---|---|
| L1 caixa geral | fechado | feat(caixa) |
| L2 simulador | fechado | feat(operacional): cloro, higienização, pragas e simulador |
| L3 tarefas e linha do tempo | fechado | feat(tarefas), feat(authz): papel operador |
| L4 pragas | fechado | feat(operacional) |
| L5 água: cloro e higienização | fechado | feat(operacional) |
| L6 NF-e | fechado | feat(nfe) |
| L7 modo terminal | fechado | feat(terminal) |
| L12 auditoria sanitária em PDF | fechado | feat(operacional): PDF de auditoria |
| I1 ciclo do galpão e vazio sanitário | fechado | feat(operacional): ciclo do galpão |
| I2 romaneio | fechado | feat(romaneio), feat(fechamento) |
| I3 registro por voz | fechado | feat(voz) |
| L8 pagamento de funcionários, L9 recibos e impressão térmica, L10 plano comercial e Pix, L11 WhatsApp bidirecional com IA | aberto (fora do escopo do P3-D) | |
| I4 energia e combustível, I5 manutenção de equipamentos, I6 estoque de insumos, I7 perfis de dispositivos, I8 benchmark entre produtores | aberto (ideias de roadmap) | |

### Detalhe por relatório

### Arquitetura, backend e banco (`diag-arquitetura-backend-db.md`)

**Fechados com commit** (36): GO-012 (904a76d); GO-018 (5586016); GO-003 (0274a63); GO-004 (0274a63); GO-002 (0274a63); DB-002 (9cfb827); DB-003 (49eaf39, 9cfb827); ARQ-001 (eae5437); DB-007 (9cfb827); ARQ-008 (d9fa651); ARQ-002 (0274a63); GO-001 (0274a63); GO-005 (cdc0308, 4767dda); GO-006 (84d2054); GO-010 (0274a63, 904a76d); GO-011 (0274a63); GO-014 (0c9a49f); GO-016 (904a76d); GO-021 (0c9a49f); GO-022 (b2f0b31); GO-023 (904a76d); DB-001 (9cfb827); DB-004 (9cfb827); DB-005 (9cfb827); DB-010 (a4dc408); DB-011 (84d2054, 9cfb827); DB-012 (9cfb827); DB-013 (9cfb827).

| ID | Situacao | Evidencia |
|---|---|---|
| DB-006 | aberto | float64 em custo_lote e remuneracao sobre numeric(12,2) |
| DB-008 | fechado sem ID no commit | iot_readings particionada (migration 000300); retencao de 180 dias via job |
| ARQ-006 | aberto | hub e rate limiter em memoria (D46: 1 replica) |
| GO-019 | fechado sem ID no commit | DiasDeVida civil no fuso da granja (D27) |
| ARQ-003 | nao verificado | regra nos handlers nao reauditada |
| ARQ-004 | nao verificado | interfaces de repository nao reauditadas |
| ARQ-005 | fechado sem ID no commit | job flutter no ci.yml; mobile/ e web/ removidos |
| ARQ-007 | nao verificado | existe internal/authz; escopo injetavel nao reauditado |
| ARQ-009 | fechado sem ID no commit | upload grava de verdade no S3; sem io.Discard |
| ARQ-010 | fechado sem ID no commit | README reescrito neste pacote (Go 1.24, Flutter) |
| GO-007 | fechado sem ID no commit | WithContext nos repositorios (cobertura total nao medida) |
| GO-008 | nao verificado | N+1 nao inspecionado |
| GO-009 | fechado sem ID no commit | errors.Is no middleware de auth; os "_ :=" em handlers nao foram varridos |
| GO-013 | nao verificado | fila assincrona no MQTT; validacao por faixa existe em iot_regras.go |
| GO-015 | aberto | 18 validator.New() e DataHora como string |
| GO-017 | aberto | DB() publico em repositorios |
| GO-020 | fechado sem ID no commit | CI com go-version-file e go.mod em 1.24 |
| GO-024 | aberto | WriteTimeout global de 60 s, sem timeout por rota |
| DB-009 | nao verificado | retencao do chat nao confirmada (D63 define 5 anos para midia) |
| DB-014 | aberto | sem UUIDv7; ids v4 |

### Dominio e requisitos (`diag-dominio-requisitos.md`)

**Fechados com commit** (36): DOM-016 (aedfb57, 06b3de4); DOM-005 (4767dda); DOM-001 (37eef66); DOM-002 (37eef66); DOM-008 (240e571); DOM-007 (240e571); DOM-004 (37eef66); DOM-003 (37eef66); DOM-020 (beaace7); DOM-012 (37eef66); DOM-009 (37eef66); DOM-010 (37eef66); DOM-021 (37eef66); REQ-003 (beaace7, 37eef66); DOM-018 (beaace7, 88ba730); DOM-013 (cdc0308, 4767dda); DOM-014 (41c485b, fe1eedb); DOM-022 (fe1eedb); DOM-015 (fe1eedb, 4767dda); DOM-011 (fe1eedb); REQ-002 (0fd9c54, d6736f0); DOM-017 (beaace7); DOM-025 (beaace7, 0b3cd70); DOM-006 (cdc0308, beaace7); REQ-004 (49d9b82, 53aacee); REQ-005 (52c91b0, 4a3bae2); REQ-006 (0a55733, c34570b); REQ-007 (52c91b0, 4a3bae2); REQ-008 (8da6b61, 46e0b09); REQ-009 (d9fa651); REQ-001 (4f40cc8); DOM-023 (c5ef04a, 37eef66); DOM-024 (813c6a4); DOM-026 (88ba730).

| ID | Situacao | Evidencia |
|---|---|---|
| REQ-023 | aberto | IEA existe; faltam grafico de CA semanal, orientacoes IA e predicao no resumo |
| DOM-019 | aceito | D20: IEP da especificacao mantido (EPEF classico nao adotado) |
| REQ-013 | fechado sem ID no commit | LoteResponse com peso padrao, desvio e mortalidade aceitavel |
| REQ-021 | aberto | sem tela Lotes Finalizados |
| REQ-017 | aberto | home do tecnico ainda filtra alerta por mortalidade local |
| REQ-010 | aberto | sem validacao de superlotacao contra a capacidade do galpao |
| REQ-022 | aberto | sem cruzamento vento x orientacao do galpao; sem slider 24 h |
| REQ-012 | aberto | aba de pesagens sem desvio, padrao, idade e CV |
| REQ-011 | aberto | aba de agua sem mL/ave, relacao agua/racao e grafico |
| REQ-015 | aberto | audio do chat sem limite de 120 s; sem PATCH /mensagens/{mid}/responder |
| REQ-014 | aberto | checklist com itens fixos, sem template por fase vindo do backend |
| REQ-016 | fechado sem ID no commit | destinatarios, previa, envios e historico de WhatsApp |
| REQ-019 | aberto | app chama PATCH e DELETE de granja que nao existem no backend |
| REQ-024 | aberto | financeiro usa Quantidade menos mortalidade, nao AvesEntregues |
| REQ-020 | superado | web/ removido (D01) |
| REQ-018 | aberto | eventos de finalizacao e GTA existem; QR no app nao existe |
| REQ-025 | aceito | D29: codigo prevalece sobre a spec 7.3 (ver especificacao-v2-delta.md) |

### Flutter, sync e UX (`diag-flutter-sync-ux.md`)

**Fechados com commit** (31): UX-001 (7a449d2, 1cfb881); SYNC-001 (4f40cc8, 378de3f); SYNC-003 (378de3f, eae5437); SYNC-004 (eae5437); SYNC-006 (626ad50, 378de3f); SYNC-002 (eae5437); SYNC-005 (4f40cc8, eae5437); SYNC-007 (4f40cc8, eae5437); SYNC-008 (378de3f); SYNC-009 (e08984a); SYNC-010 (378de3f); SYNC-011 (626ad50, e08984a); SYNC-013 (e08984a); FLT-001 (4b52c38); FLT-002 (d6574da, 29edd06); FLT-003 (29edd06); FLT-004 (d6574da); FLT-006 (1760f40); FLT-007 (813840b); FLT-009 (71f2405); FLT-010 (29edd06); FLT-011 (30c0523); FLT-012 (71f2405); FLT-013 (13c1394); UX-002 (626ad50, a28c74f); UX-003 (30c0523); UX-004 (58cd1db); UX-005 (3db12ae); UX-006 (a28c74f); UX-010 (58cd1db, 69ec987).

| ID | Situacao | Evidencia |
|---|---|---|
| SYNC-012 | superado | mobile/ removido (D01) |
| FLT-005 | aberto | 30 providers usam apiClientProvider direto |
| FLT-008 | fechado sem ID no commit | upload por bytes (MultipartFile.fromBytes) |
| UX-007 | aberto | sem atalho de consumo e agua na home |
| UX-008 | aberto | pesagem na UI ainda em gramas (API em gramas por D24) |
| UX-009 | aberto | ha strings sem acento e nao ha ARB/intl |

### IA de campo (`diag-ia-de-campo.md`)

**Fechados com commit** (19): IA-004 (e624239, c3a1944); IA-001 (d55768a, bf86570); IA-007 (378de3f); IA-005 (813840b); IA-013 (e1af3a2); IA-014 (7320603).

| ID | Situacao | Evidencia |
|---|---|---|
| IA-006 | fechado sem ID no commit | captura de audio sem processamento automatico (WAV) |
| IA-011 | fechado sem ID no commit | CV e uniformidade na pesagem ave a ave (D24) |
| IA-010 | aberto | sem topico MQTT acustico; audio entra por captura HTTP |
| IA-008 | fechado sem ID no commit | tabela ia_campo_alertas com estados e feedback |
| IA-009 | fechado sem ID no commit | alertas da IA de campo notificam pela central |
| IA-017 | fechado sem ID no commit | SDK ^3.10.0 (D03) |
| IA-002 | fechado sem ID no commit | upload autoriza lote ou granja por contexto |
| IA-003 | fechado sem ID no commit | limite e deteccao de tipo do audio pelo conteudo |
| IA-012 | fechado sem ID no commit | check de ia_interacoes inclui analise e transcricao |
| IA-015 | fechado sem ID no commit | placeholders trocados por jobs reais (sem job de indice de risco) |
| IA-016 | fechado sem ID no commit | Drift com schemaVersion 2 e onUpgrade |
| IA-018 | fechado sem ID no commit | consentimento audio_imagem; EXIF removido; voz humana descartada |
| IA-019 | fechado sem ID no commit | credenciais do MinIO obrigatorias no .env |
| IA-020 | fechado sem ID no commit | modelo Gemini configuravel (GEMINI_MODEL); IA Registry |

### Integracoes, WhatsApp e IoT (`diag-integracoes-whatsapp-iot.md`)

**Fechados com commit** (49): WA-001 (62fd997); WA-002 (0274a63); WA-003 (62fd997); WA-004 (49d9b82, 62fd997); WA-005 (0add791); WA-006 (62fd997); WA-007 (0add791); WA-008 (e2d07fa, 62fd997); WA-009 (62fd997); WA-011 (62fd997); INT-001 (0a55733, c34570b); INT-002 (d6736f0, 67e7a19); INT-003 (dad1a7f, 13563a7); INT-004 (13563a7); INT-005 (dad1a7f); INT-006 (dad1a7f); INT-007 (5e13fbd); INT-008 (d9fa651); INT-009 (dad1a7f); INT-010 (dad1a7f); INT-011 (d9fa651); INT-013 (d9fa651); INT-015 (67e7a19); INT-017 (d9fa651); INT-018 (d55768a); INT-019 (dad1a7f, 13563a7); INT-020 (e2d07fa, 0add791); IOT-002 (b58f25a); IOT-003 (e624239, c3a1944); IOT-004 (e624239, c3a1944); IOT-005 (8da6b61, 46e0b09); IOT-006 (46e0b09); IOT-007 (46e0b09, afada5b); IOT-008 (46e0b09); IOT-009 (46e0b09); IOT-010 (8da6b61, 3753e9f); SHA-256 (84d2054, 0c9a49f); IOT-011 (8da6b61, 46e0b09); IOT-014 (e85df46); IOT-015 (e85df46); IOT-016 (e624239, d55768a); IOT-018 (46e0b09, afada5b); IOT-019 (41c485b, 46e0b09); IOT-021 (46e0b09); AES-256 (13563a7).

| ID | Situacao | Evidencia |
|---|---|---|
| WA-010 | aceito | D43: Cloud API desligada por padrao |
| INT-012 | aceito | D44 |
| INT-014 | aberto | ClimaService sem interface nem circuit breaker (IA ja tem) |
| INT-016 | fechado sem ID no commit | sem minioadmin; portas em 127.0.0.1 |
| IOT-001 | fechado sem ID no commit | WebSocket por ticket e authz por lote |
| IOT-012 | aberto | mapeamento de peso, agua e racao do IoT para os registros nao verificado |
| IOT-013 | aceito | D46: 1 replica; broker documentado |
| IOT-017 | fechado sem ID no commit | limites do Mosquitto e log sem payload |
| IOT-020 | fechado sem ID no commit | mobile removido; Flutter usa ticket |

### Mapa e tempo (`diag-mapa-tempo.md`)

**Fechados com commit** (9): MET-001 (82a5688, 8da6b61); MET-004 (31248e1, d9fa651); MET-006 (31248e1); MET-010 (59c17f6, 82a5688); MET-011 (82a5688); MET-013 (11066a5, 86a20c0).

| ID | Situacao | Evidencia |
|---|---|---|
| MET-002 | aceito | D44: Open-Meteo publica so em dev |
| MET-012 | fechado sem ID no commit | D03: flutter_map 8.3.x compativel com o SDK |
| MET-003 | fechado sem ID no commit | ClimaCacheTTL e cache em memoria |
| MET-005 | nao verificado | regras ITU, rajada e idade nao confirmadas |
| MET-007 | fechado sem ID no commit | mapa nativo/web antigos removidos; mapa com flutter_map (P3-A) |
| MET-008 | aberto | galpao_mapa.dart ainda usa latitude double com ?? 0 |
| MET-009 | aberto | sem modelo horario nem tabela de auditoria de clima |

### Seguranca e LGPD (`diag-seguranca-lgpd.md`)

**Fechados com commit** (35): SEC-001 (0274a63, 0c9a49f); SEC-002 (0274a63); SEC-003 (b2f0b31); SEC-004 (4a85096, 22628f4); SEC-010 (0274a63); LGPD-001 (2cf741d, 9d5c4d6); LGPD-002 (91c8cf4, 2cf741d); SEC-027 (0c9a49f); SEC-013 (0274a63); SEC-009 (0274a63); SEC-011 (0274a63); SEC-012 (0274a63); LGPD-003 (5562d09, 7dd3fdf); SEC-025 (0274a63); SEC-022 (0ab4459, eae5437); SEC-016 (c34570b, c3a1944); SEC-024 (0274a63, 904a76d); SEC-005 (49eaf39, 9cfb827); SEC-006 (0c9a49f); SEC-007 (b58f25a); SEC-008 (b2f0b31, 8c1d3be); SEC-014 (0274a63); SEC-015 (0c9a49f); LGPD-004 (904a76d); SEC-017 (904a76d); SEC-019 (5562d09, 84d2054); SHA-256 (84d2054, 0c9a49f); SEC-021 (0c9a49f); SEC-023 (0c9a49f); SEC-028 (0c9a49f); LGPD-005 (96b53af); LGPD-006 (9d5c4d6); LGPD-007 (d59fff9, 626ad50).

| ID | Situacao | Evidencia |
|---|---|---|
| SEC-018 | nao verificado | cota diaria de IA existe; montagem do prompt nao reauditada |
| SEC-020 | aberto | secure_storage_web usa localStorage sem cifra no Flutter web |
| SEC-026 | fechado sem ID no commit | midia por midia_id com URL pre-assinada |
| LGPD-008 | nao verificado | fluxo de convite e aceite do colaborador nao confirmado |
| LGPD-009 | nao verificado | lat/long zeradas so na anonimizacao; precisao nao revista |
| LGPD-010 | fechado sem ID no commit | WhatsApp exige consentimento e respeita opt-out |

### Web, QA e DevOps (`diag-web-qa-devops.md`)

**Fechados com commit** (26): QA-001 (5586016); QA-002 (5586016); WEB-001 (4b52c38); RN-001 (4b52c38); OPS-002 (b83e3dd); QA-004 (0274a63); QA-008 (b83e3dd); OPS-003 (b83e3dd); OPS-001 (4b52c38); OPS-004 (b83e3dd); OPS-005 (bb0b4f3, 8c1d3be); OPS-006 (49eaf39, 9cfb827); OPS-007 (f75a51e); OPS-008 (f51853d); OPS-009 (8c1d3be, bf791f7); OPS-013 (48c785a, 9408be3); DOC-002 (bb0b4f3); DOC-005 (bb0b4f3).

| ID | Situacao | Evidencia |
|---|---|---|
| WEB-002 | superado | web/ removido (D01) |
| WEB-003 | superado | web/ removido (D01) |
| DOC-003 | aberto | OpenAPI versionado criado neste pacote (docs/api/openapi.yaml); swagger gerado segue ignorado |
| QA-006 | aberto | OpenAPI existe agora, mas ainda nao ha teste de contrato |
| WEB-004 | superado | web/ removido (D01) |
| WEB-005 | superado | web/ removido (D01) |
| WEB-006 | superado | web/ removido (D01) |
| WEB-007 | superado | web/ removido (D01) |
| WEB-008 | superado | web/ removido (D01) |
| WEB-009 | superado | web/ removido (D01) |
| WEB-010 | superado | web/ removido (D01) |
| WEB-011 | superado | web/ removido (D01) |
| RN-002 | superado | mobile/ removido (D01) |
| RN-003 | superado | mobile/ removido (D01); FCM removido (D42) |
| RN-004 | superado | mobile/ removido (D01) |
| QA-003 | fechado sem ID no commit | 10 testes de integracao do sync com Postgres |
| QA-005 | superado | mobile/ e web/ removidos (D01) |
| QA-007 | aberto | widget_test.dart ainda e o teste de exemplo |
| OPS-010 | fechado sem ID no commit | logs slog JSON e request id; sem /metrics |
| OPS-011 | fechado sem ID no commit | /health e /ready com ping do banco e versao do schema |
| OPS-012 | aberto | sem backup agendado nem script |
| OPS-014 | fechado sem ID no commit | JWT_SECRET obrigatorio e valor conhecido rejeitado (D13) |
| OPS-015 | fechado sem ID no commit | binario no .gitignore (historico nao reescrito, D02) |
| DOC-001 | fechado sem ID no commit | README reescrito neste pacote |
| DOC-004 | fechado sem ID no commit | README reescrito neste pacote |
| DOC-006 | aberto | flutter_app/README.md continua o template |
| DOC-007 | fechado sem ID no commit | docs/adr e CHANGELOG.md criados neste pacote |

## 2. Métricas: antes e depois

Medidas sobre o git: "antes" é o commit `1337619` extraído com `git archive`; "depois" é a árvore da branch. Contagem de testes por grep de declarações (`func Test`, `test(` e `testWidgets(`, `def test_`), sem subtestes. Este pacote não executou as suítes: os resultados de execução ficam com o QA.

| Métrica | Antes (v1) | Depois (v2) |
|---|---|---|
| Commits desde a linha de base | 0 | 155 (mais este pacote) |
| Backend Go, código (arquivos / linhas) | 118 / 15.343 | 256 / 43.035 |
| Backend Go, testes (arquivos / linhas) | 11 / 1.809 | 73 / 11.517 |
| Testes Go (`func Test`) | 96 | 368 |
| Flutter, código (arquivos / linhas) | 214 / 52.345 | 301 / 63.980 |
| Flutter, testes (arquivos / linhas) | 38 / 6.285 | 72 / 11.552 |
| Testes Flutter (`test` e `testWidgets`) | 353 | 625 |
| IA de campo, Python (arquivos / linhas) | 0 / 0 | 15 / 1.102 |
| Testes pytest | 0 | 31 |
| React Native (`mobile/`, linhas TS) | 24.315 | removido (tag `legacy/react-native-web`) |
| React (`web/`, linhas TS) | 3.102 | removido |
| Rotas registradas no backend (grep de `.GET(`, `.POST(` etc., sem testes) | 104 | 249 |
| Operações no OpenAPI (`docs/api/openapi.yaml`) | 0 | 237 |
| Telas Flutter (arquivos `*_screen.dart` e `*_page.dart`) | 47 | 82 |
| Migrations | 3 arquivos SQL (`001_initial`, `002_seed`, `003_granja_colaboradores`) | 23 migrations, cada uma com `up` e `down` (golang-migrate) |
| ADRs | 0 | 14 |

A contagem de rotas por grep e a do OpenAPI diferem porque o grep conta também grupos e alias registrados em mais de um lugar; o OpenAPI foi montado a partir da leitura das rotas em `backend/internal/server/` e `backend/internal/operacional/`.

Total do diff entre `1337619` e a branch: 852 arquivos, +92.370 e −73.122 linhas.

## 3. Novos recursos

- **Plataforma:** Flutter como único cliente, authz central, papel `admin`, JWT curto com refresh rotativo, rate limit, segredos obrigatórios, migrations versionadas, logs estruturados, `/ready`.
- **Domínio:** indicadores na data da última pesagem, fechamento transacional com romaneios, pesagem ave a ave com CV e uniformidade, causas de mortalidade e eliminação, carência de medicamentos que bloqueia o fechamento, fuso por granja, curva de benchmark interpolada.
- **Sync offline-first:** Drift, fila idempotente, tombstones, pull por delta, resolução de conflito registrada.
- **Integrações:** upload S3 real, central de notificações com WebSocket e push ntfy, IoT com gateways e API key, Mosquitto com ACL, WhatsApp (deep link e Cloud API opcional), PDF de fechamento.
- **IA:** Registro de Provedores de IA, administração no app, registro por voz, microsserviço de IA de campo (cama, peso, som) com rotulagem e precisão medida.
- **Mapa de tempo:** camadas de nuvens, chuva, temperatura, umidade e vento, linha do tempo e alerta de aproximação.
- **LGPD:** aviso versionado, consentimentos, exportação e exclusão de conta, visitantes mascarados, retenção.
- **Operacional (P3-D):** caixa, NF-e, simulador, tarefas, cloro, pragas, ciclo e vazio sanitário, romaneio, auditoria sanitária em PDF, modo terminal com PIN.
- **Painel:** dashboard e comparativo entre granjas, predição de peso e anomalias.
- **DevOps:** compose de desenvolvimento com versões fixas e portas em `127.0.0.1`, `make up`, `make seed-dev`, `make test`, CI com Go 1.24 e Flutter 3.38.5.

## 4. Riscos e pendências conhecidas

### Repositório e processo

- **Binário no histórico do git.** O `backend/server` saiu do versionamento e entrou no `.gitignore` (D02), mas o histórico não foi reescrito, porque isso exigiria force-push. O repositório continua carregando o binário nos commits antigos; reescrever fica como decisão do usuário.
- **Sem arquivo `LICENSE`.** A licença do código ainda não foi escolhida.
- **Backup:** não há backup agendado nem script (OPS-012). O compose é só de desenvolvimento; TLS, backup e produção pedem um compose próprio.

### Plataforma

- **APNs/iOS:** o push só existe para Android e web (ntfy). Notificação em segundo plano no iOS depende de implementar a APNs (D42).
- **Habilitação de veterinário só por SQL ou seed.** Não há tela nem endpoint para habilitar um veterinário.
- **Login por PIN do terminal exige rede.** O registro depois do login funciona offline, o login não.
- **Open-Meteo e OSM públicos só em desenvolvimento.** A produção precisa de instância auto-hospedada do Open-Meteo (perfil `clima-local`) e de servidor de tiles próprio (D44, D50).
- **Backend com uma réplica;** hub de WebSocket e rate limiter em memória (D46, ARQ-006).
- **Flutter web:** o armazenamento seguro do token usa `localStorage` sem cifra (SEC-020); o offline na web é de melhor esforço.
- **WhatsApp Cloud API** desligada por padrão e não homologada contra uma WABA real.

### Mapa de tempo

- **Radar REDEMET e raios** ficaram fora do MVP, por falta de fonte aberta confirmada (D50).

### Domínio

- **Curvas de benchmark por sexo** dependem dos manuais oficiais. A curva "Misto" é usada para todos os sexos, com rótulo "curva mista", e a fonte (Cobb 500 e Ross 308, edição 2022) está marcada "a validar" (D23).
- **DOM-019:** o IEP segue a fórmula da especificação, `(GPD × Viabilidade) / (CA × 10)`, e não o EPEF clássico. Mantida a especificação (D20); a classificação do IEP em faixas também é a da especificação.
- **Requisitos ainda abertos** (REQ-010 a REQ-024, ver a seção 1): validação de superlotação, abas de pesagem e água mais ricas, template de checklist por fase, responder solicitação no chat, tela de Lotes Finalizados, cruzamento vento e orientação do galpão, QR de rastreabilidade, edição e exclusão de granja, uso de `AvesEntregues` no financeiro.

### Limiares "a validar pelo veterinário"

Todos são pontos de partida, configuráveis quando indicado, e o app deixa claro que não faz diagnóstico. Encontrados no código:

| Limiar | Valor | Onde |
|---|---|---|
| Faixa-alvo de cloro | 1,0 a 3,0 ppm; margem amarela de 20% da faixa; versão `2026-12-a-validar-pelo-veterinario` | `backend/internal/operacional/agua.go` |
| Intervalo de higienização da caixa d'água | 90 dias | `agua.go` |
| Vazio sanitário mínimo | 14 dias, configurável por granja (0 a 60 no app) | `operacional/ciclo.go`, migration `000907` |
| Periodicidade de inspeção de pragas | 7 dias | `operacional/pragas.go`, migration `000901` |
| Catálogo de biosseguridade | 12 itens fixos (PNSA/MAPA, IN 56/2007, Portaria SDA 798/2023) | `sanidade/biosseguranca.go` |
| Alerta de temperatura IoT sobre a faixa ideal por idade | +3 °C acima e −4 °C abaixo; teto de 33 °C (35 °C na 1ª semana); limites por idade e histerese | `service/iot_regras.go` |
| Alerta acústico (IA de campo) | z ≥ 2,0 em 2 leituras seguidas; inclinação de 15 pontos/dia em 48 h com último valor 10 pontos acima da base; desvio mínimo 5; mínimo de 4 pontos de linha de base | `iacampo/calculos.go` |
| Alerta de aproximação (também a validar pelo zootecnista) | raio 50 km; chuva moderada 5 mm/h em até 90 min, forte 20 mm/h; calor em 24 h com ITU 78 (crítico 84) | `mapa/aproximacao.go` |
| Escala de escore de cama | 0 a 4 (seca e solta a emplastada), heurística | `inference/app/cama.py` |
| Alometria do peso por câmera | `peso_g = 0,41 · área_cm² ^ 1,5` (valores iniciais) | `inference/MODELS.md` |
| Curvas Cobb 500 e Ross 308 (misto, 2022) | status "a validar" | `backend/internal/benchmark/data.go`, migration `000002` |

### IA de campo

Os modelos de **cama, peso e som são heurísticos** (`heuristica-cama-v1`, `heuristica-peso-v1`, `heuristica-som-v1`) até haver dados rotulados para treinar e validar os ONNX. Tudo aparece como Beta, com a precisão medida pela concordância com os rótulos do técnico. Só o detector de voz (Silero VAD) é um modelo real. A meta de aviso com 48 h de antecedência não é uma promessa: virou uma antecedência medida.

### Dívida técnica conhecida (da triagem)

`float64` para valores monetários (DB-006), UUIDv4 em vez de UUIDv7 (DB-014), 18 instâncias de `validator.New()` (GO-015), `DB()` público em repositórios (GO-017), `WriteTimeout` global de 60 s (GO-024), 30 providers Flutter com `apiClientProvider` direto (FLT-005), `widget_test.dart` ainda é o teste de exemplo (QA-007), `flutter_app/README.md` ainda é o template (DOC-006), strings sem acento e sem ARB/intl (UX-009) e ausência de teste de contrato do OpenAPI (QA-006).
