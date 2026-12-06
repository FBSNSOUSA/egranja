# Prompt de execução — Refatoração e novos recursos do eGranja v2

> Este prompt orienta a execução. A avaliação está em `prompts/avaliacao-refatoracao.md`, o diagnóstico em `docs/refatoracao/diagnostico/` e as decisões em `docs/refatoracao/DECISOES.md`.
> O Tech Lead divide o trabalho em **pacotes**. Cada pacote é executado por um agente numa worktree isolada e depois integrado na branch `refactor/egranja-v2`.

## 1. Regras para todo agente executor

1. **Leia antes de codar:** este arquivo, `docs/refatoracao/DECISOES.md` e, dos relatórios em `docs/refatoracao/diagnostico/`, as seções dos IDs do seu pacote. As decisões D01…D63 são lei. Se precisar desviar de uma, registre o motivo na seção "Desvios" do seu relatório.
2. **Escopo:** só os arquivos e diretórios que o seu pacote possui (seção 4). Se precisar de uma mudança mínima fora do seu escopo, como registrar uma rota no `main.go` ou uma entrada no router do Flutter, faça a menor alteração possível e cite-a no relatório. Não reformate arquivos que não são seus.
3. **Comportamento:** corrija os achados do pacote e implemente o que o pacote pede. Quem refatora preserva o comportamento correto. Quem corrige prova a correção com um teste.
4. **Testes obrigatórios:**
   - Backend: testes de unidade dos services e regras, que chamam o código de produção e **nunca** reimplementam a fórmula no teste.
   - Backend: testes de integração com Postgres real nas partes de banco (repository, transações, sync, authz).
   - Flutter: unit e widget tests do que for alterado.
   - Antes do commit final, todos os testes do projeto tocado devem passar: `sh scripts/go.sh backend test ./...` e/ou `cd flutter_app && flutter test`.
5. **Ferramentas desta máquina (Windows):**
   - Go **não** está instalado. Use `sh scripts/go.sh <dir> <args>`, que roda o Go 1.24 em Docker. Exemplos: `sh scripts/go.sh backend build ./...`, `sh scripts/go.sh backend test ./...`.
   - Postgres para testes de integração: suba um container seu, com nome e porta exclusivos do pacote (tabela da seção 3), numa rede Docker própria. Exemplo:
     `docker network create egr-<pac> ; docker run -d --name pg-<pac> --network egr-<pac> -e POSTGRES_PASSWORD=test -e POSTGRES_DB=egranja_test postgres:16-alpine`
     Depois: `GO_NETWORK=egr-<pac> GO_ENV="-e TEST_DATABASE_URL=postgres://postgres:test@pg-<pac>:5432/egranja_test?sslmode=disable" sh scripts/go.sh backend test ./...`
     **Remova o container e a rede no fim.** Testes que exigem banco devem se pular (`t.Skip`) quando `TEST_DATABASE_URL` não estiver definido.
   - Flutter 3.38.5 / Dart 3.10.4 estão instalados. Pacotes novos precisam ser compatíveis com essa versão.
   - Python e pip podem ser usados dentro de containers Docker (`python:3.12-slim`).
   - Não instale nada no sistema operacional.
6. **Migrations:** golang-migrate, com arquivos `backend/migrations/NNNNNN_descricao.up.sql` e `.down.sql`. Use **somente** a faixa de numeração do seu pacote (seção 3). Nunca edite uma migration de outra faixa.
7. **Open source:** toda dependência nova deve ser OSS com licença compatível com SaaS comercial. Prefira MIT, Apache, BSD e ISC. Registre no relatório o nome, a versão e a licença de cada dependência adicionada. A exceção são os provedores de IA, conforme D40.
8. **Commits:** pequenos, em Conventional Commits, em português, com os IDs dos achados (`fix(authz): valida dono da pesagem [SEC-009]`). Todo commit termina com:
   `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`
   Sem push. Sem `--no-verify`. Não altere a configuração do git.
9. **Segredos:** nada de segredo real em código ou commit. Valores de desenvolvimento ficam em `.env.example`, marcados como tais.
10. **Relatório final do agente:** devolva no máximo 60 linhas com a branch e o último commit, os achados fechados (IDs), o que foi implementado, os testes (quantos e se passam), as migrations criadas, as rotas e telas novas, as dependências com licença, os desvios das decisões e as pendências.

## 2. Convenções técnicas comuns

- **Erros da API:** sempre `{"error": {"code": "SNAKE_CASE", "message": "texto pt-BR", "details": {...}}}`, com o status HTTP correto. O pacote P1-A cria o helper e os demais o usam.
- **Paginação:** parâmetros `?page=&page_size=` e resposta `{"data": [...], "meta": {"page", "page_size", "total"}}`.
- **IDs:** UUID em todas as tabelas. Em registros criados offline, o cliente gera o UUID v4.
- **Unidades:** pesos em **gramas** (inteiro) na API e no banco, dinheiro em `numeric(14,2)` e datas em UTC no banco, convertidas pelo fuso da granja (D27) na apresentação.
- **Autorização:** sempre por `internal/authz` (criado pelo P1-A). Handlers nunca checam posse por conta própria.
- **Configuração:** `internal/config`, com toda variável nova documentada em `backend/.env.example`.
- **Flutter:** Riverpod com `autoDispose` por padrão, strings em pt-BR, números com `NumberFormat` pt_BR, entrada decimal aceitando vírgula pelo helper comum (criado pelo P1-B) e `Semantics`/`Key` nos campos e botões principais (necessário aos testes E2E).

## 3. Faixas de migration e portas

| Pacote | Migrations | Postgres de teste (nome) |
|---|---|---|
| P1-A Plataforma e segurança backend | 000001–000099 | pg-p1a |
| P2-A Domínio zootécnico | 000100–000199 | pg-p2a |
| P2-B Sync offline-first | 000200–000299 | pg-p2b |
| P2-C Integrações (storage, notificações, WS, IoT, scheduler) | 000300–000399 | pg-p2c |
| P2-D IA Registry + WhatsApp Cloud API | 000400–000499 | pg-p2d |
| P2-E LGPD + trilha de auditoria + requisitos de sanidade | 000500–000599 | pg-p2e |
| P3-A Mapa de tempo | 000600–000699 | pg-p3a |
| P3-B IA de campo | 000700–000799 | pg-p3b |
| P3-C Requisitos pendentes e UX | 000800–000899 | pg-p3c |
| P3-D Lacunas do benchmark | 000900–000999 | pg-p3d |
| Contas, técnico com cooperados e cobrança | 001000–001099 | pg-cc |

## 4. Pacotes

### Fase 1 — Fundação (em paralelo)

**P1-A — Plataforma e segurança do backend.** Possui `backend/**`, exceto os arquivos de domínio do P2-A.
- Adotar o golang-migrate: converter `001_initial.sql` em `000001_initial.up/down.sql`, corrigir as divergências entre modelo e banco (DB-001 e demais DB-xxx sem dono em outro pacote) em migrations 0000xx, e criar o comando `cmd/migrate` ou um alvo no Makefile. O seed sai das migrations e vira `cmd/seed` (só roda com `APP_ENV=development`), com as contas de teste listadas em `docs/refatoracao/CREDENCIAIS_TESTE.md`: admin, 2 produtores, 1 técnico vinculado, 1 colaborador visualizador, e dados de exemplo realistas (2 granjas, galpões com GPS, 1 lote ativo com 20+ dias de registros, pesagens ave a ave, ração, água, mortalidade e um lote finalizado).
- `internal/authz` (D11), aplicado em **todas** as rotas, com testes de integração BOLA cobrindo cada grupo de rotas (produtor A × recursos do produtor B, técnico não vinculado, visualizador escrevendo). Fecha GO-001…004, SEC-001, SEC-002, SEC-009, SEC-010, WA-002 e ARQ-002.
- Papel `admin`, cadastro público só de produtor, CRUD de técnicos pelo admin e vínculo com produtor (D10).
- JWT (D12), segredos obrigatórios (D13), rate limit (D15), CVE do golang-jwt (atualizar), CORS por configuração, helper de erro padrão, logs estruturados (slog) sem token nem dados pessoais (IOT-003), graceful shutdown e `/health` + `/ready` (este checa o banco e a versão do schema).
- Transformar os testes falsos (QA-001, QA-002) em testes reais, ou removê-los com justificativa.

**P1-B — Fundação do Flutter.** Possui `flutter_app/lib/core/**` (exceto `core/sync` e `core/database`, que são do P2-B), `flutter_app/android`, `flutter_app/ios`, `flutter_app/web`, `pubspec.yaml` e os formulários das features (só a parte de parsing e validação de números).
- FLT-002, FLT-003 e FLT-007 (permissões INTERNET, RECORD_AUDIO e CAMERA; textos de uso no Info.plist; URL da API por `--dart-define=API_BASE_URL`, com padrão por plataforma).
- Guard de rota com `checkAuth` no reload e no deep link da web.
- Helper de entrada decimal pt-BR aplicado a todos os formulários (UX-001).
- `autoDispose` nos providers, com o polling parando ao sair da tela.
- Corrigir os 6 testes que falham e os testes que validam comportamento errado.
- Remover dependências mortas: `google_maps_flutter` (o mapa volta com `flutter_map` no P3-A), freezed, riverpod_generator e json_serializable, se não forem usados.
- Contraste do banner offline (≥ 4,5:1).
- Flag `--dart-define=E2E=true` que liga `SemanticsBinding.instance.ensureSemantics()` e desativa animações, para os testes de uso humano via Playwright.
- Cliente de API alinhado ao novo formato de erro (seção 2).

**P1-C — Infraestrutura e DevOps.** Possui `docker/**`, `.github/**`, `Makefile` da raiz, `.env.example` da raiz, `backend/Dockerfile`, `flutter_app/Dockerfile` e `flutter_app/nginx.conf`.
- Compose de desenvolvimento completo:
  - Postgres 16, MinIO (versão fixada) com criação do bucket e ntfy (OSS);
  - Mosquitto com autenticação e ACL (D16), com o arquivo de senha gerado na subida;
  - serviço `migrate` (imagem migrate/migrate) que aplica `backend/migrations` antes do backend;
  - backend com healthcheck no `/ready` e `flutter-web` (build do Flutter web servido por nginx, com a API proxied em `/api`);
  - portas só em `127.0.0.1`, segredos do `.env` e perfis opcionais `ia-local` (Ollama), `clima-local` (Open-Meteo auto-hospedado) e `inference` (o microserviço Python, que nasce no P3-B; deixe só o serviço previsto e comentado).
- `backend/Dockerfile` multi-stage, usuário não root e binário sem símbolos de debug.
- CI (`.github/workflows/ci.yml`): Go 1.24 (vet, test com o service postgres, govulncheck), Flutter 3.38.5 (analyze, test, build web) e build das imagens. Remover os jobs do RN e do React.
- `Makefile` da raiz: `make up`, `make down`, `make logs`, `make seed-dev`, `make test`, `make e2e`, que funcionem no Windows com Git Bash.
- Rascunho do novo `SUBIR_AMBIENTE.md`, do zero no Windows e no Linux. O P4 finaliza.

### Fase 2 — Correções estruturais e de domínio (em paralelo, depois da Fase 1)

**P2-A — Domínio zootécnico.** Possui `backend/internal/service/indicadores*`, `backend/internal/benchmark/**`, `alerta_service*`, `relatorio_service*`, a finalização do lote (`lote_handler` finalizar e o service correspondente) e as telas do Flutter de indicadores, gráficos, resumo e relatórios.
- Fecha DOM-001…026 conforme D20–D28: GPD, desvio, CA, IEP, fechamento, curvas, interpolação, estoque, uniformidade e CV (D24), mortalidade acumulada, carência (D26), as 10 regras de alerta com limiares da especificação e alertas gravados.
- Testes com os casos A–H do relatório de domínio, com valores calculados à mão.
- REQ-003 (projeção de peso no Flutter) e REQ-004 (PDF real com uma biblioteca Go OSS, mais compartilhar o PDF no app com `share_plus`).

**P2-B — Sync offline-first de ponta a ponta.** Possui o sync do backend (handler, service, repository e migrations da faixa) e `flutter_app/lib/core/sync/**` e `core/database/**`.
- Fecha SYNC-001…007, ARQ-001, REQ-001 e IA-007 conforme D30–D32: protocolo push/pull com `op_id`, UUID do cliente, tombstones e delta, Drift como fonte de leitura offline das telas de registro diário e fila com retry e backoff (sem `failed` eterno).
- Estado de sync real na UI (UX-002), lote criado offline (SYNC-007) e logout com pendências (D32).
- Testes de integração no backend: idempotência, reenvio, conflito, dois aparelhos. No Flutter: testes da fila e do repositório offline.

**P2-C — Integrações de infraestrutura.** Possui `upload_service`, `notificacao_service`, `internal/websocket/**`, `mqtt_service`, `scheduler_service` e `clima_service` (só as correções; o mapa é do P3-A), e as telas Flutter de chat, notificações e IoT.
- INT-001 (storage S3 real com URL pré-assinada; upload por bytes também na web, IA-004).
- D42: central de notificações in-app + push ntfy no backend, e assinatura no app (Android e web) com tela de preferências.
- IOT-004 (frames do WebSocket), IOT-005, IOT-010 / REQ-008 (D45: gateway, API key, status do sensor, WS ao vivo no lugar do polling).
- Scheduler real (ARQ-008, MET-004, REQ-009), com os alertas de clima da especificação.
- MET-001: o app nunca mostra previsão inventada.
- INT-003: limites de uso da IA delegados ao registro do P2-D, que expõe a interface.

**P2-D — Registro de Provedores de IA + WhatsApp Cloud API.** Possui `backend/internal/ai/**`, `ia_service`, `ia_handler`, `whatsapp_*` e as telas Flutter do assistente de IA, da administração de provedores e do WhatsApp.
- D40 completo: adaptadores, roteador por capacidade, fallback, circuit breaker, cifragem, log de uso e custo, auditoria, endpoints de administração, telas no Flutter (cadastro, ordem com arrastar e soltar, testar conexão, painel de uso) e adaptador `mock` em dev. O assistente e o `/ia/analisar` passam a usar o registro, com limite diário por usuário (INT-003) e INT-019 corrigido.
- D43 + WA-001…011: tela do §4.12 (destinatários salvos, prévia, histórico, resumo diário) com deep link, mais o adaptador Cloud API desligado por padrão (outbox, templates pt_BR do relatório, webhook com HMAC e idempotência, tratamento de códigos de erro, opt-in e opt-out), com testes usando um servidor HTTP falso.

**P2-E — LGPD, trilha de auditoria e sanidade.** Possui `sanidade_*`, `blockchain_service` e o handler de rastreabilidade, os endpoints de conta e privacidade e as telas Flutter correspondentes.
- D60–D63 (aviso e consentimentos, exclusão e anonimização, exportação, visitantes mascarados, retenção com job de expurgo), LGPD-001…003 e os médios.
- D17 (trilha de auditoria íntegra, verificação real, certificado honesto).
- REQ-006 (GTA, biosseguridade, alerta de 48 h para visitantes, lembretes de vacina) e a lista única de causas de mortalidade (D25), em conjunto com o endpoint do P2-A: o P2-E cria a tabela e o endpoint, e o P2-A consome.

### Fase 3 — Novos recursos (em paralelo, depois da Fase 2)

**P3-A — Mapa de tempo em tempo real.** Implementação completa de D50 conforme `diag-mapa-tempo.md`: proxy e cache no backend (tiles base, GIBS, manifest de frames, grade U/V e escalares) e tela `flutter_map` com camadas, linha do tempo, partículas de vento, galpões, legenda, modo internet ruim e alertas de aproximação integrados às notificações.

**P3-B — IA de campo.** Implementação de D51 conforme `diag-ia-de-campo.md`, nas fatias F0 a F3:
- serviço `inference/` (FastAPI e ONNX Runtime), com Dockerfile e testes pytest;
- fila de jobs no Postgres e orquestração no backend;
- captura guiada no Flutter, resultados marcados "estimado — Beta", precisão exibida e liga/desliga por granja;
- telas de rotulagem para técnico e veterinário;
- cama (heurística e manual), peso (detecção, marcador ArUco e calibração pelas pesagens) e som (VAD descartando voz, features espectrais, índice e tendência por galpão, integração aos alertas e ao contexto do assistente).

Modelos baixados no build da imagem, com licença registrada. Se um peso pré-treinado aberto não puder ser obtido, implemente o pipeline com heurística e deixe o ponto de troca do modelo pronto e documentado.

**P3-C — Requisitos pendentes e UX.** Os REQ e UX restantes da matriz de rastreabilidade sem dono, entre eles:
- REQ-005 (dashboard e comparativo entre granjas);
- REQ-007 (predição de peso e anomalias via IA Registry);
- o chat em tempo real e o mapa de galpões no `flutter_map`;
- revisão de UX dos fluxos diários (poucos toques, alvos ≥ 48 dp, contraste, pt-BR).

**P3-D — Lacunas do benchmark (Avetech).** Implementa os itens recomendados na seção 7 de `docs/refatoracao/diagnostico/benchmark-avetech.md`:
- L5: cloro e higienização da caixa d'água;
- L4: pragas e roedores;
- L2: simulador de resultado do lote, com motor de fórmula reutilizável;
- L3: tarefas da equipe, papel `operador` e linha do tempo do lote;
- L7: modo terminal para tablet, com PIN e offline;
- L1: caixa geral com rateio por lote;
- L6: importação de NF-e (XML e chave), com parser OSS;
- L12: PDF de auditoria sanitária;
- I1: ciclo do galpão e vazio sanitário;
- I2: romaneio de apanha e entrega, que alimenta o fechamento (D22);
- I3: registro por voz, via IA Registry.

As entidades novas entram no sync conforme o padrão do P2-B. Os limiares (cloro, vazio sanitário, periodicidade de pragas) são marcados como "a validar pelo veterinário".

### Fase 4 — Ambiente, testes de uso humano e documentação

**P4 — Validação final** (Tech Lead + agente de QA):
1. Subir o ambiente do zero com `make up`, rodar `make seed-dev` e verificar todos os serviços saudáveis.
2. Rodar todos os testes: Go (unit e integração), Flutter e pytest.
3. **Testes de uso humano:** suíte Playwright em `e2e/`, sobre o Flutter web com `E2E=true`. Cada **tela, fluxo e ferramenta** é percorrido como um usuário faria, com cada perfil (produtor, técnico, visualizador, admin): login, cadastro, granja, galpão, lote, registro diário completo (pesagem ave a ave, mortalidade, ração, água, ambiência, checklist), indicadores e gráficos, alertas, sanidade, financeiro, chat, notificações, clima e mapa, IoT, IA (com o provedor mock), IA de campo (upload de foto e áudio de exemplo), relatório PDF, WhatsApp (deep link), rastreabilidade, privacidade (exportar e excluir conta), administração de provedores de IA e técnicos, e tentativas de acesso indevido. O offline é simulado no navegador (`context.setOffline(true)`) para validar a fila e o sync. Há screenshots por passo e um relatório HTML.
4. Corrigir o que falhar e repetir até ficar verde.
5. Documentação: `README.md`, `SUBIR_AMBIENTE.md`, OpenAPI versionado (`docs/api/openapi.yaml`), ADRs em `docs/adr/`, `CHANGELOG.md`, especificação atualizada (`docs/especificacao-v2-delta.md`) e `docs/refatoracao/RELATORIO_FINAL.md` (achados fechados, abertos e aceitos, métricas de antes e depois).
6. `docs/refatoracao/CREDENCIAIS_TESTE.md` com URLs e contas.

## 5. Modelo por pacote (decisão do usuário: reduzir custo)

| Modelo | Pacotes |
|---|---|
| **Sonnet** (mecânicos) | P2-E (LGPD, trilha, sanidade), P3-C (requisitos pendentes e UX), P3-D (lacunas do benchmark), P4 (suíte E2E e documentação) |
| **Opus** (risco alto ou complexidade) | P1-A, P1-B, P1-C (já iniciados), P2-A (domínio), P2-B (sync), P2-C (integrações), P2-D (IA Registry + WhatsApp), P3-A (mapa), P3-B (IA de campo) |

A revisão final (Code Reviewer) e a integração das branches ficam com o Tech Lead.
