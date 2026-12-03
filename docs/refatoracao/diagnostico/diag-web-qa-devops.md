# eGranja — Diagnóstico: Frontend React (8), QA (15), DevOps/SRE (16), Technical Writer (18)

Data: 2026-12-03 · Fase 1 (somente leitura) · Commit analisado: `1337619` (main = origin/main)

## 0. Comandos executados e resultados

| Comando | Resultado |
|---|---|
| `cd web && npm ci` | OK, 262 pacotes, ~1 min |
| `cd web && npm run lint` | **FALHA**: 2 erros `react-refresh/only-export-components` em `web/src/components/Badge.tsx:35` e `:52` |
| `cd web && npm run build` (`tsc -b && vite build`) | **OK**; bundle único `index-*.js` de **842 kB** (249 kB gzip), aviso de chunk > 500 kB; CSS 36,8 kB |
| `cd mobile && npm ci` | **FALHA (EUSAGE)**: `package.json` e `package-lock.json` fora de sincronia — faltam `babel-plugin-module-resolver@5.0.3`, `find-babel-config`, `glob@9.3.5` e outros 9 pacotes no lock |
| `cd mobile && npx tsc --noEmit` | Não executável: sem `node_modules`, o `npx` tenta baixar o pacote `tsc@2.0.4` (pacote errado). Typecheck do RN **não verificado** |
| `go test` / `go vet` / `govulncheck` | Não executados: Go não está instalado |
| `docker compose up` | Não executado: Docker não está rodando |
| `du -sh .git` | **27 MB**; `git count-objects -vH` → pack de 26,29 MiB |
| maior blob do histórico | `backend/server`: 60.161.523 bytes (25,6 MB comprimido no pack) = **~97% do .git** |
| `file backend/server` | ELF x86-64, **com debug_info, não stripado**; contém caminhos locais `/home/francisco/egranja/backend/...` |
| `git log -- backend/server` | Entrou só no último commit `1337619`, que **já está no origin/main** |
| `git status --short` (final) | Só `?? prompts/` (pré-existente). `web/node_modules` e `web/dist` são ignorados. Nenhum arquivo versionado mudou |

## 1. Inventário de testes (real × README)

| Projeto | Arquivos | Testes | Observação |
|---|---|---|---|
| backend (Go) | 11 `*_test.go` | **96 funções `Test*`** (+5 `t.Run`) | O número do README bate com a contagem, mas ~26 dos 96 não exercitam código de produção (ver QA-001/QA-002) |
| flutter_app | 38 `*_test.dart` | **353** `test`/`testWidgets` | Inclui `widget_test.dart` placeholder (`1+1==2`). README não menciona Flutter |
| mobile (RN) | 0 | **0** | `jest` em `package.json` sem config nem testes |
| web (React) | 0 | **0** | Não há test runner (sem vitest/jest) |

Detalhe do backend: benchmark/data 18, middleware/auth 11, service/clima 11, service/alerta 10, handler/auth 9, service/indicadores 9, service/auth 8, service/blockchain 7, config 5, middleware/rate_limit 5, handler/health 3.

Sem teste nenhum: `sync_handler.go` (sync offline), `IndicadoresService.Calcular` (`backend/internal/service/indicadores.go:30`), os 8 verificadores do `AlertaService` (`alerta_service.go:155-433`), finalizar lote, autorização por objeto (granja/lote de outro produtor), repositórios (24), `relatorio_service`, `ia_service`, `mqtt_service`, `upload_service`, `notificacao_service`, colaboradores.

## 2. Achados

### 2.1 Frontend React — `web/` (persona 8)

| ID | Sev. | Local | Evidência | Impacto | Correção proposta | Esf. |
|---|---|---|---|---|---|---|
| WEB-001 | **Crítica** | `web/src/pages/Dashboard.tsx:30-60,61-97`; o mesmo padrão em `Granjas.tsx:30`, `GranjaDetalhe.tsx:30,38`, `Lotes.tsx:29`, `LoteDetalhe.tsx:104-127`, `IoTSensores.tsx:31`, `PrevisaoTempo.tsx:24`, `Produtores.tsx` | Todo `queryFn` faz `try { api } catch { return mockX }`. Os mocks são indicadores zootécnicos, alertas e lotes fictícios ("ICA 1.72", "Mortalidade 3.2%", "Temperatura acima de 32°C no Galpão 3"), sem nenhuma marcação visual de demo | Qualquer falha de API, e hoje **todas falham** (WEB-002/003/004), mostra dados inventados como se fossem reais. Técnico ou produtor pode decidir com base em ICA ou alertas falsos | Remover os mocks do código de produção; usar `isError` com estado de erro explícito; se a demo for necessária, deixá-la atrás de `VITE_DEMO=true` com banner | P |
| WEB-002 | Alta | `web/src/hooks/useAuth.ts:28-29` e `web/src/services/api.ts:76` | Login grava `response.token`, mas o backend devolve `access_token` (`backend/internal/dto/auth.go:13`). O refresh lê `data.token`, mas a resposta é `{success, data:{access_token}}` (`dto/response.go:59`) | `localStorage.egranja_token = "undefined"` → toda chamada vai com `Bearer undefined` → 401 → refresh grava `"undefined"` de novo → cai no mock (WEB-001). **O dashboard não funciona com o backend real** | Ler `data.data.access_token` nos dois pontos e tipar a resposta (`ApiResponse<LoginResponse>`) | P |
| WEB-003 | Alta | `web/src/services/api.ts:119-194` vs `backend/cmd/server/main.go:153-321` | Das ~33 rotas chamadas pelo web, só ~8 existem no backend. Inexistentes: `/dashboard/*` (backend usa `/granjas/dashboard`), `PUT/DELETE /granjas/:id`, `/granjas/:id/galpoes` (backend usa `/galpaos`), `PUT /lotes/:id`, `/lotes/:id/mortalidade` (`mortalidades`), `/racao/recebimentos` (`feed_receipts`), `/racao/consumo` (`feed_consumptions`), `/agua` (`water_consumptions`), `/lotes/:id/visitantes` (é por granja), `/lotes/:id/financeiro` (`/financeiro/resumo`), `/usuarios*` (`/auth/profile`), `/iot/*` (`/galpoes/:id/iot/*`), `/relatorios/*` (`/lotes/:id/relatorio/*`) | O cliente foi escrito contra um contrato imaginado: telas inteiras sem dados reais | Gerar o cliente a partir de OpenAPI (DOC-003) ou corrigir rota a rota, com teste de contrato (QA-006) | M |
| WEB-004 | Alta | `web/src/types/index.ts:15,29,36,56…` (todos os `id: number`); `GranjaDetalhe.tsx:29,37`, `LoteDetalhe.tsx:104-127` (`Number(id)`) | O backend usa UUID (`model/*.go`: `ID uuid.UUID`). `Number("a0000000-…")` dá `NaN` → `GET /lotes/NaN` | Nenhuma tela de detalhe funciona; tipagem dá falsa segurança | Trocar para `id: string`; idealmente gerar os tipos do OpenAPI | P |
| WEB-005 | Média | `web/src/services/api.ts:13,61,77`; `useAuth.ts:28-30` | Access e refresh token (720 h, `.env.example:12`) ficam em `localStorage` | Qualquer XSS rouba uma sessão de 30 dias | Refresh em cookie `HttpOnly; Secure; SameSite=Strict` e access token em memória; no mínimo, refresh mais curto e rotação (alinhar com AppSec) | M |
| WEB-006 | Média | `web/src/hooks/useAuth.ts:4-21`; `App.tsx:27,36` | `useAuth` é um hook com `useState` local, instanciado duas vezes (`AppRoutes` e `ProtectedRoute`); o logout do interceptor usa `window.location.href` | Estado de auth divergente entre instâncias; reload completo em todo 401; não há `queryClient.clear()` no logout, então o cache de um usuário pode aparecer para o próximo | Usar `AuthContext` único; no logout, `queryClient.clear()` e `navigate` | P |
| WEB-007 | Média | `web/src/pages/Granjas.tsx:34-36`; `Configuracoes.tsx:31,41` | Mutation sem `onError`; erros com `alert()` ou mensagem genérica; nenhuma tela usa `isError` | Falhas silenciosas para o usuário | Tratamento de erro central (interceptor + toast) e `onError` nas mutations | P |
| WEB-008 | Baixa | Chaves do React Query: `['lote', id]`, `['granja', id]`, `['dashboard','previsao']` vs `['previsao-tempo']` | Chaves espalhadas como literais, sem factory; só 1 `invalidateQueries` (`Granjas.tsx:36`); `staleTime` global de 5 min (`App.tsx:19`) para dados de campo | Dados duplicados em cache e invalidação incompleta quando surgirem mais mutations | Factory `queryKeys` por domínio; `staleTime` por tipo de dado | P |
| WEB-009 | Baixa | `web/src/components/Badge.tsx:35,52` | `npm run lint` falha (2 erros) | O lint não passaria num job de CI | Mover `severidadeVariant` e similares para `badgeUtils.ts` | P |
| WEB-010 | Baixa | build: `dist/assets/index-*.js` 842 kB | Sem code-splitting; Recharts e todas as páginas num chunk só | Carregamento inicial lento em conexão rural | `React.lazy` por rota | P |
| WEB-011 | Baixa | `web/README.md:1` | README padrão do template Vite | Não documenta nada do dashboard | Substituir ou remover | P |

**Duplicação com o Flutter web.** O Flutter (`flutter_app/lib/features/*`) cobre tudo o que o web tenta fazer (granjas, lotes, produtores, IoT, clima, relatórios, configurações) e mais (chat, sanidade, financeiro, IA, notificações, colaboradores), com auth correta (`flutter_app/lib/core/auth/auth_service.dart:187` lê `access_token`, token em `flutter_secure_storage`). O React web tem cerca de 3,1 mil linhas, nenhum fluxo funciona contra o backend real e não há testes.

**Recomendação para `web/`: aposentar.** Usar o Flutter web como dashboard único. Hoje o React web não tem nenhuma funcionalidade que funcione e que o Flutter não tenha. Se o usuário quiser um painel administrativo/gerencial "desktop-first" (perfil Admin, README:231), a alternativa é **fundir**: reaproveitar apenas o layout (Sidebar, DataTable, StatCard) num novo painel gerado a partir do OpenAPI. Mesmo nesse caminho, `services/api.ts` e `types/index.ts` precisam ser reescritos. Manter os dois clientes web dobra o custo de cada mudança de contrato.

### 2.2 React Native — `mobile/` (persona 8, estendida)

| ID | Sev. | Local | Evidência | Impacto | Correção proposta | Esf. |
|---|---|---|---|---|---|---|
| RN-001 | Alta | `mobile/package-lock.json` vs `mobile/package.json:73` | `npm ci` → EUSAGE: lock sem `babel-plugin-module-resolver@5.0.3` e mais 11 pacotes | Build não reprodutível; o job `mobile-lint` do CI falha no passo de instalação (OPS-002) | Decidir o destino do RN. Se ficar, rodar `npm install` uma vez e commitar o lock | P |
| RN-002 | Média | `mobile/` (63 arquivos, ~24 mil linhas) vs `flutter_app/` | Commit `22f55d0 feat(flutter): migra app mobile React Native para Flutter completo`. Todas as 43 telas RN têm equivalente no Flutter (`features/*/presentation/screens`, `lote_detail/.../forms` e `tabs`). O Flutter ainda tem register, forgot-password, CRUD de granja, produtores, notificações, config IoT e 4 relatórios detalhados que o RN não tem | Dois apps móveis e dois bancos offline (WatermelonDB × Drift) contra o mesmo `/sync`, o que dobra o risco de divergência de contrato | Aposentar: mover para tag/branch `legacy/react-native` e remover da main, do CI e do README | P |
| RN-003 | Baixa | `mobile/package.json:30-31,43-44,56`; `mobile/src/screens/relatorios/RelatoriosScreen.tsx:24` | O que só existe no RN são **dependências**, não funcionalidades: `@react-native-firebase/messaging` (nenhum import no código; FCM não está implementado em **nenhum** cliente), `react-native-sensors`, `react-native-pdf`, `react-native-share` (não importados) e `expo-sharing` (usado: compartilhar relatório). Também há a config EAS (`eas.json`) | Nada funcional se perde ao aposentar; o "compartilhar relatório" nativo precisa de `share_plus` no Flutter | Registrar como backlog do Flutter: FCM (exigido pela spec) e compartilhamento de PDF | P |
| RN-004 | Baixa | `mobile/.env.example:7` vs `mobile/src/services/api.ts:27` e `SUBIR_AMBIENTE.md:277,302` | O exemplo usa `EXPO_PUBLIC_API_URL`, mas o código lê `EXPO_PUBLIC_API_BASE_URL`; o fallback é um IP privado fixo `10.0.170.0` (`websocket.ts:19`) | Quem copia o `.env.example` aponta para o IP errado | Só relevante se o RN for mantido | P |

**Recomendação para `mobile/`: obsoleto, aposentar.** Nada de funcional existe só nele.

### 2.3 QA / Testes (persona 15)

| ID | Sev. | Local | Evidência | Impacto | Correção proposta | Esf. |
|---|---|---|---|---|---|---|
| QA-001 | **Crítica** | `backend/internal/service/indicadores_test.go:56-124`; produção em `indicadores.go:30-140` | 7 dos 9 testes **reimplementam a fórmula dentro do teste** e testam a própria cópia (ex.: `ica := roundTo(consumoTotalRacao/pesoTotalProduzido, 3)`). Só `roundTo` e `classificarIEP` são reais. `TestCalcularICA_ValoresConhecidos` comenta que o resultado esperado é **0,1657** (fisicamente impossível para frango) e passa porque só confere `0 < ica < 3` | `IndicadoresService.Calcular` (ICA, GPD, IEP, viabilidade, que entram na remuneração) tem **cobertura zero de fato**. Um erro de fórmula em produção não quebra nenhum teste | Testes de caracterização chamando `Calcular` com um repositório falso (exige uma interface para `LoteRepository`, hoje concreto em `indicadores.go:17`), com valores calculados à mão pelo zootecnista (persona 3) | M |
| QA-002 | Alta | `backend/internal/handler/auth_handler_test.go:21-117`; `backend/internal/service/alerta_service_test.go:15-…` | Os testes de handler montam um `gin` handler **inline** no teste (`c.ShouldBindJSON` dentro do teste, resposta `"mock-token"`) e não usam `AuthHandler`. Os testes de alerta calculam `percentual > 0.5` no próprio teste; os verificadores reais `verificarMortalidadeDiaria` … `verificarChecklistPendente` (`alerta_service.go:155-433`) não são chamados | ~26 dos 96 testes do README são tautológicos. Os 10 alertas automáticos e o login HTTP estão sem cobertura | Reescrever usando os tipos reais; `AlertaService.VerificarAlertas(lote)` com fixtures | M |
| QA-003 | **Crítica** | `backend/cmd/server/main.go:297` (`POST /sync`), `backend/internal/handler/sync_handler.go` | Nenhum teste de sync no backend. O Flutter tem `sync_service_test.dart` (8) e `pending_operation_test.dart` (5), mas só do lado cliente, com mock | Perda ou duplicação de dados no sync (severidade Crítica pela escala) não seria detectada | Testes de integração com Postgres real (testcontainers-go ou o service do CI): push idempotente (mesmo UUID duas vezes), pull incremental por `updated_at`, conflito entre dois dispositivos, exclusão | M |
| QA-004 | Alta | rotas protegidas em `main.go:179-321` | Nenhum teste de autorização por objeto (produtor A lendo ou alterando lote/granja de B; técnico não vinculado) | O risco mais grave do OWASP API Top 10 (BOLA) sem rede de segurança | Teste de matriz rota × papel × dono com 2 produtores e 1 técnico no seed de teste | M |
| QA-005 | Média | `mobile/package.json:15` (`"test": "jest"`); `web/package.json` (sem script de teste) | 0 testes no RN e no web | Irrelevante se os dois forem aposentados; se o web ficar, precisa de vitest + MSW | Conforme decisão do usuário | P |
| QA-006 | Alta | ausência de contrato (`backend/docs/` ignorado em `.gitignore:68-71`) | Nenhum teste de contrato API ↔ clientes. WEB-002/003/004 mostram o efeito: o web inteiro diverge do backend sem nenhum teste quebrar | Clientes quebram silenciosamente a cada mudança de DTO | Gerar o OpenAPI (anotações `swag` já existem, ex.: `auth_handler.go:85-95`), versioná-lo e validar respostas no teste de integração; gerar o cliente Dart/TS a partir dele | M |
| QA-007 | Média | `flutter_app/test/widget_test.dart:3-6` | Teste placeholder `expect(1 + 1, equals(2))` | Infla a contagem | Remover | P |
| QA-008 | Média | `.github/workflows/ci.yml` (todo o arquivo) | Os 353 testes Flutter **não rodam no CI**; não há relatório nem limite mínimo de cobertura | Regressões no app principal passam despercebidas | Job `flutter test --coverage` (OPS-003) | P |

**Estratégia proposta (ordem):**
1. **Caracterização dos cálculos zootécnicos** (antes de qualquer refatoração): extrair uma interface de `LoteRepository` e escrever testes table-driven de `IndicadoresService.Calcular` para ICA/CA, GPD, IEP/FEP, IEA, viabilidade, mortalidade acumulada, dias de vida, lote vazio, sem pesagem e divisão por zero, com valores calculados à mão pelo zootecnista. Espelhar os mesmos casos no Flutter (`features/lote_detail/domain/entities/indicadores_test.dart`), se ele também calcular.
2. **Alertas**: um teste por regra (10 regras), com valores no limiar, logo abaixo e logo acima.
3. **Auth**: `AuthHandler` real com `httptest` (login ok/erro, refresh, refresh expirado, rate limit de login); middleware já coberto.
4. **Autorização por objeto**: matriz de rotas × papéis com Postgres real (testcontainers ou `services: postgres` do CI, que já existe e não é usado).
5. **Sync**: integração com Postgres real (idempotência, conflitos, exclusões, sync interrompido).
6. **Contrato**: OpenAPI versionado e validação de schema nas respostas; clientes gerados.
7. **Flutter**: widget tests dos fluxos diários (registro de pesagem, mortalidade, ração, água) e teste do interceptor Dio de refresh.
8. **E2E** (depois da consolidação dos clientes): login → registro diário → indicadores → finalizar lote → certificado, com `integration_test` do Flutter contra o compose.

### 2.4 DevOps / SRE (persona 16)

| ID | Sev. | Local | Evidência | Impacto | Correção proposta | Esf. |
|---|---|---|---|---|---|---|
| OPS-001 | Alta | `backend/server` (60 MB); `.gitignore:5` (só `bin/`) | Binário ELF com debug_info versionado no commit `1337619`, já enviado ao origin. É ~97% do `.git` (27 MB) e expõe caminhos locais do desenvolvedor | Todo clone baixa +25 MB; binário fora de sincronia com o código; vazamento menor de informação | `git rm --cached backend/server`; adicionar `backend/server` e `/backend/egranja` ao `.gitignore`. Limpar o histórico (`git filter-repo --path backend/server --invert-paths` + force-push) é simples porque o binário está só no último commit, mas **exige decisão do usuário** (reescreve o origin/main) | P |
| OPS-002 | Alta | `.github/workflows/ci.yml:82-105` | `mobile-lint`: `npm ci` falha (RN-001) e, mesmo que passasse, `npx eslint` não tem config (não existe `.eslintrc*` em `mobile/`; ESLint 8 aborta com "No ESLint configuration found") | CI vermelho em todo push/PR | Remover os jobs `mobile-lint` e `build-apk` se o RN for aposentado | P |
| OPS-003 | Alta | `.github/workflows/ci.yml` | **Faltam jobs**: Flutter (`flutter analyze`, `flutter test`, `build web`), web (se mantido: lint + build), `govulncheck`, `npm audit`, build de imagens Docker, `go vet`. O README:53 promete "lint, test, build, docker" | O cliente principal (Flutter) não tem nenhuma verificação automatizada | Novo pipeline: backend (vet, golangci-lint, test com Postgres, govulncheck), Flutter (analyze, test --coverage, build web), docker build (sem push) | M |
| OPS-004 | Média | `.github/workflows/ci.yml:10,24-32` | `GO_VERSION: "1.22"`, mas `backend/go.mod:3` exige `go 1.24.0`; o setup-go instala 1.22 e depende do download automático do toolchain. `golangci/golangci-lint-action@v6` com `version: latest`: a latest é golangci-lint v2, que a action v6 não aceita (requer v7+). Não há `.golangci.yml` | O lint do backend provavelmente falha (não deu para confirmar sem `gh`/Actions); a versão de Go é inconsistente | `go-version-file: backend/go.mod`; `golangci-lint-action@v8` com versão fixa; adicionar `.golangci.yml` | P |
| OPS-005 | Alta | `docker/docker-compose.yml:158-159`; `SUBIR_AMBIENTE.md:243,266,272` | O compose exige `env_file: ../backend/.env`, que é ignorado pelo git; o SUBIR_AMBIENTE diz que ".env já foi criado" e que "as migrations já foram aplicadas", o que só vale na máquina do autor | Num clone novo (Windows ou Linux), `docker compose up` falha com "env file … not found". Depois disso o backend sobe sem tabelas, porque não há AutoMigrate (`main.go:405-410`) nem init de migrations no Postgres | Passo explícito `copy backend\.env.example backend\.env`; montar `backend/migrations` em `/docker-entrypoint-initdb.d` ou usar um runner de migrations (golang-migrate) no startup; reescrever o SUBIR_AMBIENTE | M |
| OPS-006 | Alta | `backend/migrations/002_seed.sql:13-19`; `backend/Makefile:52-58` | O seed com usuários `tecnico/tecnico123` e `produtor/produtor123` é uma **migration numerada**; `make migrate` aplica `migrations/*.sql` em sequência, seed incluído, sem tabela de controle de versão | Rodar `make migrate` em produção cria contas com senha pública. Reaplicar as migrations não é idempotente | Mover o seed para `seeds/dev.sql`, fora do caminho de migration; adotar golang-migrate (`schema_migrations`) | P |
| OPS-007 | Média | `web/Dockerfile:1-14` | Imagem de **desenvolvimento**: `npm install` (não `npm ci`), `CMD npm run dev` (servidor Vite) como root, sem multi-stage nem nginx; **não existe `.dockerignore`** em nenhum projeto, então o `COPY . .` leva o `node_modules` do host (binários Windows de esbuild/rollup) para o container | Num host Windows com `node_modules` instalado, o Vite no container pode quebrar; não há imagem de produção para o dashboard | Multi-stage `node:22-alpine` (`npm ci && npm run build`) → `nginx:alpine` non-root; `.dockerignore` em `web/` e `backend/` | P |
| OPS-008 | Baixa | `backend/Dockerfile:6,18,22,24` | Bom: multi-stage, non-root, healthcheck, `-ldflags "-w -s"`. Problemas: `alpine:3.19` sem suporte desde nov/2025; `GOARCH=amd64` fixo (quebra em ARM/Apple Silicon); `curl` na imagem final só para o healthcheck; sem `.dockerignore`, o contexto de build leva o binário de 60 MB e o `.env` | Superfície e tamanho maiores | `alpine:3.22` ou `distroless/static:nonroot`; `TARGETARCH`; healthcheck pelo próprio binário (`./egranja -health`) ou wget do busybox | P |
| OPS-009 | Média | `docker/docker-compose.yml:72,74,92-96,116,128-129`; `docker/mosquitto/mosquitto.conf:14,34-35` | Credenciais padrão (`egranja_dev`, `minioadmin/minioadmin`); Postgres, MinIO e Mosquitto publicados em `0.0.0.0`; Mosquitto `allow_anonymous true`, `max_connections -1`, `message_size_limit 0`; `minio/minio:latest` e `minio/mc:latest` sem versão fixa; `version: "3.8"` obsoleto; `web` depende do backend sem `condition: service_healthy`. Um único compose serve dev e "prod" | Se o mesmo compose for usado num servidor, banco, storage e broker ficam abertos com senha conhecida | Separar `docker-compose.yml` (dev, portas em `127.0.0.1`) de `docker-compose.prod.yml` (sem defaults: `${VAR:?obrigatória}`, Mosquitto com `password_file` + ACL, imagens fixadas) | M |
| OPS-010 | Média | `backend/cmd/server/main.go:387-392` | Logger zap com `Development: true`, `Encoding: "console"`, `CapitalColorLevelEncoder` fixos; não há request-id nem métricas (sem Prometheus/OTel) | Logs coloridos e não estruturados em produção; impossível correlacionar requisições | `zap.NewProduction()` (JSON) quando `GIN_MODE=release`; middleware de request-id; `/metrics` | P |
| OPS-011 | Média | `backend/internal/handler/health_handler.go:42-62,68` | O `/health` só faz ping no DB (503 se falhar); não verifica MinIO, MQTT nem se as migrations foram aplicadas (com o banco vazio responde "healthy"); a versão é fixa em `"1.0.0"`; não há separação liveness/readiness; a mensagem de erro do driver vai na resposta pública (`"error: " + err.Error()`) | O orquestrador não distingue "vivo" de "pronto"; o healthcheck fica verde com o banco sem schema | `/health/live` e `/health/ready` (DB + storage) | P |
| OPS-012 | Média | repositório inteiro | Não há estratégia de **backup** do Postgres (volume `egranja-postgres-data`) nem do MinIO, nem documentação de restore | Perda definitiva de dados de lotes, fotos e áudios num incidente | `pg_dump` agendado (sidecar ou cron) + `mc mirror` para storage externo; procedimento de restore testado | M |
| OPS-013 | Baixa | `backend/Makefile:40-48` (`seed`), `:59-61` (`swagger`), `:15` (`run` com include `.env`) | `make seed` procura `migrations/seed.sql`, que não existe (o arquivo é `002_seed.sql`); `make migrate` exige `psql`, `make` e `sh` no host, que não estão no Windows padrão; o `.PHONY` está incompleto | Os comandos do README não funcionam no Windows | Comandos equivalentes via `docker exec` ou script PowerShell, ou golang-migrate em container | P |
| OPS-014 | Baixa | `backend/internal/config/config.go:75,113-116` | O `JWT_SECRET` padrão `chave-secreta-desenvolvimento` só gera **warning**, mesmo com `GIN_MODE=release` | Produção pode subir com segredo conhecido (detalhe com AppSec) | `Fatal` se o segredo for o padrão e `GIN_MODE=release` | P |
| OPS-015 | Baixa | `.gitignore` | Falta `backend/server`; não há padrão para binários Go sem extensão na raiz do módulo; o `flutter_app/.gitignore` próprio existe (ok) | Repetição do OPS-001 | Adicionar `/backend/server`, `/backend/egranja`, `*.prof` | P |

**SUBIR_AMBIENTE.md funciona do zero em Windows? Não.** Passo a passo de um clone limpo:
1. `docker compose -f docker/docker-compose.yml up -d` → **falha**: `backend/.env` não existe (OPS-005).
2. Depois de criar o `.env` a partir do `.env.example`: o Postgres sobe vazio; o backend sobe e o `/health` passa (só faz ping no banco), mas toda rota falha por falta de tabelas. O documento diz que as migrations "já foram aplicadas" (linha 266).
3. Os comandos PowerShell de migration (linhas 284-286) funcionam se executados, e são a única parte realmente adequada ao Windows.
4. O dashboard em `:3000` sobe, mas mostra dados mock (WEB-001/002).
5. A seção mobile descreve o app **React Native**; o Flutter, que é o cliente atual, não é mencionado (DOC-002).

### 2.5 Documentação (persona 18, só diagnóstico)

| ID | Sev. | Local | Evidência | Impacto | Correção proposta | Esf. |
|---|---|---|---|---|---|---|
| DOC-001 | Média | `README.md:3,20,28-30,45,74-81,148-154,193` | Descreve o app móvel como React Native/Expo/WatermelonDB. O Flutter (214 arquivos, cliente principal) **não é citado** no README nem no SUBIR_AMBIENTE | Quem chega ao projeto trabalha no cliente errado | Reescrever arquitetura, stack e estrutura com Flutter (mobile + web) como cliente principal, conforme a decisão sobre web/ e mobile/ | P |
| DOC-002 | Média | `SUBIR_AMBIENTE.md:266,272,291-306` | Afirmações que só valem na máquina do autor (".env criado", "migrations já aplicadas"); só instrui o Expo; nenhum passo de Flutter (`flutter pub get`, `dart run build_runner`, `flutter run -d chrome`) | Ver OPS-005 | Reescrever para Windows e Linux a partir de um clone limpo | M |
| DOC-003 | Média | `.gitignore:68-71`; `backend/Makefile:59-61`; anotações como `backend/internal/handler/auth_handler.go:85-95` | Existem anotações `swag` nos handlers, mas o OpenAPI gerado (`backend/docs/swagger.*`) é **ignorado pelo git** e não há rota `/swagger` em `main.go`. Não existe contrato de API publicado | Os clientes divergem (WEB-003); não há documentação de API | Gerar e **versionar** `openapi.yaml`, servir o Swagger UI só em dev, e checar no CI que o arquivo está atualizado | M |
| DOC-004 | Baixa | `README.md:60,66,67,73,91,98,167,199,211` | Números divergentes: "64 endpoints" (há **89** registros de rota em `main.go` + `/health` + WS); "20 handlers" (há **29**); "26 tabelas" (há **28** `CREATE TABLE`: 27 em `001` + 1 em `003`); "Makefile 15 comandos" (ok); "especificação ~1700 linhas" (há **1962**); "Go 1.22+" (o `go.mod` exige **1.24**); "96 testes" (contagem certa, mas ~26 tautológicos, ver QA-001/002) | Credibilidade e onboarding | Atualizar com números gerados por script | P |
| DOC-005 | Baixa | `README.md:113,137-139,199` | `make seed` falha (OPS-013); `make migrate` no Windows exige psql/make; a seção "4." está ausente (a numeração pula de 3 para 5) | Onboarding falha | Corrigir junto com DOC-002 | P |
| DOC-006 | Baixa | `flutter_app/README.md:1-16`; `web/README.md` | Os dois são READMEs de template (Flutter "A new Flutter project"; Vite) | Nada documentado por cliente | README próprio por cliente ou um único na raiz | P |
| DOC-007 | Baixa | raiz | Não existem ADRs, CHANGELOG nem doc de arquitetura alvo | Decisões estruturais (aposentar RN/web) sem registro | Criar `docs/adr/` e `CHANGELOG.md` na Onda 5 | P |

## 3. Contagem por severidade

| Severidade | Qtde | IDs |
|---|---|---|
| Crítica | 3 | WEB-001, QA-001, QA-003 |
| Alta | 12 | WEB-002, WEB-003, WEB-004, RN-001, QA-002, QA-004, QA-006, OPS-001, OPS-002, OPS-003, OPS-005, OPS-006 |
| Média | 16 | WEB-005, WEB-006, WEB-007, RN-002, QA-005, QA-007, QA-008, OPS-004, OPS-007, OPS-009, OPS-010, OPS-011, OPS-012, DOC-001, DOC-002, DOC-003 |
| Baixa | 14 | WEB-008, WEB-009, WEB-010, WEB-011, RN-003, RN-004, OPS-008, OPS-013, OPS-014, OPS-015, DOC-004, DOC-005, DOC-006, DOC-007 |

Total: 45 achados.

## 4. Pipeline de CI proposto (esboço; implementar na Onda 1)

- `backend`: `setup-go` com `go-version-file: backend/go.mod` → `go vet ./...` → `golangci-lint-action@v8` (versão fixa) → `go test -race -coverprofile` com o service Postgres (migrations aplicadas antes) → `govulncheck ./...`.
- `flutter`: `subosito/flutter-action` (canal stable compatível com `sdk: ^3.11.3`) → `flutter pub get` → `dart run build_runner build --delete-conflicting-outputs` + `git diff --exit-code` (gerados em dia) → `flutter analyze` → `flutter test --coverage` → `flutter build web`.
- `docker`: `docker build` do backend (e do web, se mantido), sem push; `docker compose config` para validar o compose.
- `web` (só se mantido): `npm ci` → `npm run lint` → `npm run build`.
- Remover `mobile-lint` e `build-apk` se o RN for aposentado.

## 5. Perguntas que só o usuário pode responder

1. **`mobile/` (React Native):** posso aposentar (tag `legacy/react-native` e remover da main/CI/README)? Há algum build publicado (EAS/Play Store) em uso por produtores?
2. **`web/` (React):** aposentar em favor do Flutter web, ou existe demanda real por um painel Admin separado (README:231)? Os mocks foram de propósito, para demo comercial?
3. **Binário `backend/server`:** além de `git rm --cached`, autoriza reescrever o histórico do origin/main (force-push) para tirar os 25 MB? Mais alguém já clonou o repositório?
4. **Ambiente de produção:** existe hoje? Onde (VPS com o mesmo compose, cloud)? Isso define a urgência de OPS-005/006/009/012.
5. **Backup:** qual RPO/RTO aceitável e onde guardar os backups (S3, outro disco)?
6. **Migrations:** posso adotar golang-migrate com tabela `schema_migrations`? (Muda o procedimento de deploy.)
7. **FCM:** a spec pede push, mas nenhum cliente implementa. Entra no escopo da refatoração ou fica como requisito pendente?
