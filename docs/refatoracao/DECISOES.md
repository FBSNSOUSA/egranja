# Decisões da refatoração eGranja v2

O usuário autorizou a execução autônoma de todas as ondas em 2026-12-03. As perguntas levantadas no diagnóstico foram decididas pelo Tech Lead com os padrões abaixo. Cada decisão pode ser revista: o impacto de mudá-la está indicado quando não for trivial.

Os relatórios de origem estão em `docs/refatoracao/diagnostico/`.

## Plataforma e repositório

| # | Decisão | Origem |
|---|---|---|
| D01 | **Flutter é o único cliente**, para mobile e web, e inclui as telas de administração. `mobile/` (React Native) e `web/` (React) foram removidos da branch; o código está preservado na tag local `legacy/react-native-web`. | RN-001, WEB-001…004, ADR-001 |
| D02 | O binário `backend/server` foi removido do versionamento e entrou no `.gitignore`. **O histórico não foi reescrito**: isso exigiria force-push e fica para o usuário decidir. | OPS-001 |
| D03 | O SDK do Flutter ficou em `^3.10.0`, para compilar com o Flutter 3.38 estável. Os pacotes novos precisam ser compatíveis com essa versão (ex.: `flutter_map` 8.3.x). | FLT-001, MET-012 |
| D04 | **Open source sempre**. Exceções: os provedores de IA, que passam pelo registro configurável e podem ser pagos; a WhatsApp Cloud API, que é opcional e vem desligada por padrão; e a APNs no iOS, documentada para o futuro. | regra do usuário |
| D05 | Nenhum push, PR ou force-push. Todo o trabalho fica em commits locais na branch `refactor/egranja-v2`. | regra do prompt |

## Segurança e acesso

| # | Decisão | Origem |
|---|---|---|
| D10 | Novo papel **`admin`** (plataforma). O cadastro público cria só `produtor`. Técnicos são criados pelo admin e vinculados a produtores em `tecnico_produtores`. | SEC-001 |
| D11 | Autorização central em `internal/authz`: toda rota com recurso filho valida a cadeia filho → lote → galpão → granja → dono, técnico vinculado ou colaborador com o papel adequado. Um colaborador "visualizador" não escreve. | GO-001…004, SEC-002, SEC-009, SEC-010 |
| D12 | O JWT de acesso vale 30 min, com claim `typ=access`. O refresh vale 30 dias, é rotativo e fica registrado numa tabela com revogação; existe logout no servidor. O refresh não serve como acesso, nem no WebSocket. | SEC-004, IOT-003 |
| D13 | `JWT_SECRET` e as chaves de cifragem são **obrigatórios** fora de `APP_ENV=development`: o backend não sobe sem eles. | SEC-003 |
| D14 | O seed sai das migrations. `make seed-dev` só roda com `APP_ENV=development` e cria as contas de teste. | SEC-005, OPS-006, DB-003 |
| D15 | O rate limit usa o IP real só atrás de proxy confiável (`TRUSTED_PROXIES`). Login, cadastro, refresh e esqueci-a-senha têm limites próprios. | SEC-006 |
| D16 | No compose, Postgres, MinIO e Mosquitto escutam só em `127.0.0.1` e com credenciais vindas do `.env`. O Mosquitto passa a exigir usuário e senha e tem ACL por gateway. | SEC-007, SEC-008, IOT-002 |
| D17 | A "blockchain" passa a se chamar **trilha de auditoria**. A verificação recalcula o SHA-256 de cada bloco e a inclusão é serializada (advisory lock). O certificado diz o que garante: integridade interna, não âncora externa. | SEC-019, GO-006 |

## Domínio zootécnico

| # | Decisão | Origem |
|---|---|---|
| D20 | **CA = ração consumida ÷ peso vivo total**, como na especificação. O IEP segue a fórmula da especificação. | DOM-004 |
| D21 | Os indicadores são calculados **na data da última pesagem**: idade, consumo e aves vivas daquela data. O peso projetado para hoje é exibido à parte, como projeção. | DOM-001…003 |
| D22 | **Fechamento do lote:** CA e IEP oficiais usam aves entregues, peso entregue e consumo líquido (recebida − sobra). A sobra pode ser transferida ao próximo lote. Tudo roda numa transação. | DOM-005, GO-005 |
| D23 | A curva de benchmark é interpolada de forma geométrica (log-linear) entre semanas. A curva "Misto" é usada para todos os sexos até chegarem as tabelas por sexo, com rótulo "curva mista". A fonte é marcada como "a validar". | DOM-007, DOM-008 |
| D24 | A pesagem aceita **ave a ave** (itens individuais, que permitem CV e uniformidade ±10%) ou **em grupo** (quantidade e peso total, sem CV). A API e o banco usam **gramas**; a UI mostra g ou kg com vírgula decimal. | DOM-012, UX-001 |
| D25 | Há uma lista única de causas de mortalidade no backend, exposta por endpoint, e o app a consome. Eliminação (refugo/descarte) é registrada separadamente e entra na mortalidade total e na viabilidade. | DOM-006 |
| D26 | Na carência, a data de referência é a data prevista de abate. Finalizar um lote em carência é **bloqueado**, a menos que haja justificativa registrada. | DOM-013 |
| D27 | O fuso é **por granja**, com padrão `America/Sao_Paulo`. | — |
| D28 | O estoque de ração é estimado pelo consumo médio dos últimos 3 dias. | DOM-009 |
| D29 | Quando código e especificação §7.3 divergem nos endpoints, prevalece o código. A especificação é atualizada em `docs/`. | — |

## Sync offline-first

| # | Decisão | Origem |
|---|---|---|
| D30 | O contrato do `/sync` **pode quebrar**, porque não há app em campo. Os registros têm UUID gerado no cliente, cada operação tem `op_id` (idempotência com UNIQUE) e há `deleted_at` (tombstones). O pull é por delta (`since` em relógio do servidor). | SYNC-001…007, ARQ-001 |
| D31 | Registros diários são eventos independentes: dois aparelhos que registram o mesmo dia **somam**. Uma edição do mesmo registro segue a regra "último a escrever vence", pelo relógio do servidor, e fica um log do conflito. | — |
| D32 | No logout com pendências, o app tenta enviar primeiro. Para descartar, o usuário precisa confirmar explicitamente. | — |
| D33 | O Flutter web atende produtor e técnico. O offline na web é "melhor esforço" e o upload na web usa bytes. | IA-004 |

## Integrações

| # | Decisão | Origem |
|---|---|---|
| D40 | O **Registro de Provedores de IA** (`internal/ai`) usa adaptadores compatível-OpenAI, Anthropic e Gemini, com ordem por capacidade, fallback, circuit breaker, chaves cifradas (AES-GCM, chave mestra em `AI_MASTER_KEY`), log de uso e custo e auditoria. Se `GEMINI_API_KEY` existir, um provedor é criado no primeiro boot. Há um adaptador `mock` habilitado só em desenvolvimento, para testes. | INT-020, ADR-011 |
| D41 | O storage usa a interface S3 genérica. O dev continua com MinIO (AGPL, versão fixada); a troca por SeaweedFS ou Garage fica documentada. O upload passa a gravar de verdade e a servir por URL pré-assinada. | INT-001, IA-001 |
| D42 | **Notificações:** central in-app (tabela + WebSocket) sempre ativa, mais push via **ntfy** (auto-hospedado, OSS) no Android e na web. O FCM foi removido. A APNs fica documentada para iOS. | INT-002, REQ-002 |
| D43 | **WhatsApp:** o deep link `wa.me` continua como padrão, sem custo nem risco. O adaptador da **Cloud API oficial** foi implementado (outbox, templates, webhook com HMAC e idempotência, opt-in), mas fica **desligado** até alguém configurar a WABA. | WA-001…011 |
| D44 | **Clima:** o cliente Open-Meteo tem URL configurável. O dev usa a API pública, aceitável para desenvolvimento; a produção aponta para uma instância auto-hospedada (perfil do compose documentado). | MET-002 |
| D45 | **IoT:** `POST /iot/{galpao}/dados` com API key do gateway, cadastro de gateway e sensor, alertas de sensor gravados e enviados por notificação e WebSocket. As leituras brutas ficam 180 dias, com agregados horários permanentes; o particionamento é nativo do Postgres (sem TimescaleDB). | IOT-010, REQ-008 |
| D46 | O backend roda com 1 réplica. Escalar o WebSocket com um broker fica documentado. | — |

## Novos recursos

| # | Decisão | Origem |
|---|---|---|
| D50 | **Mapa de tempo:** `flutter_map` 8.3.x (BSD) e mapa base OSM pelo proxy do backend, com upstream configurável (tileserver-gl na produção). Camadas: nuvens (NASA GIBS GeoColor e IR animados) e precipitação, temperatura, umidade e vento com partículas (grade Open-Meteo, passado e previsão). Há linha do tempo, alerta de aproximação (chuva em 50 km / 90 min, calor em 24 h) e modo para internet ruim. Raios e radar de solo ficam fora do MVP, por falta de fonte aberta confirmada. | diag-mapa-tempo |
| D51 | **IA de campo:** microserviço Python `inference/` (FastAPI, ONNX Runtime, OpenCV, librosa, todos OSS e de licença permissiva). A ordem é **cama → peso → som**. Tudo entra como Beta, mostra a precisão medida e pode ser desligado por granja. A meta de 48 h vira uma antecedência medida, não uma promessa. Voz humana no áudio é descartada (LGPD). Não se usa Ultralytics (AGPL). | diag-ia-de-campo |
| D52 | **Testes de uso humano:** além dos testes unitários e de integração, roteiros E2E automatizados (Playwright sobre o Flutter web, com semântica habilitada) percorrem cada tela e fluxo com as contas de teste. | pedido do usuário |

## LGPD

| # | Decisão | Origem |
|---|---|---|
| D60 | Aviso de privacidade versionado com aceite registrado no cadastro e consentimentos específicos (envio a provedores de IA externos, gravação de áudio e imagem, WhatsApp). | LGPD-002 |
| D61 | Exclusão de conta: os dados pessoais são anonimizados e os dados zootécnicos do lote são mantidos de forma anônima. Há exportação de dados do titular (JSON). | LGPD-001 |
| D62 | Visitantes: o documento é guardado mascarado (só os últimos 4 dígitos visíveis), com acesso só do dono ou do técnico da granja e retenção de 2 anos. | LGPD-003 |
| D63 | Retenção: leituras IoT brutas por 180 dias, mídia do chat por 5 anos e áudios de IA de campo por 1 ano. Os prazos são configuráveis. | — |

## Contexto confirmado pelo usuário (2026-12-03)

| # | Decisão |
|---|---|
| D70 | **O eGranja não tem usuários nem ambiente** (produção ou homologação). Todos podem alterar o que for necessário: contratos de API, schema (a migration inicial pode ser reescrita e consolidada), sync, nomes e estrutura, sem retrocompatibilidade nem migração de dados. A regra de "não editar migration aplicada" não vale para a v2: o schema nasce limpo. |

## Marca Granjex e redesenho visual (2026-12-06)

D80 a D89 ficam reservadas para o pacote de contas e cobrança.

| # | Decisão |
|---|---|
| D90 | **O produto passa a se chamar Granjex** (módulo "Granjex Corte"). Muda tudo o que o usuário vê: títulos, textos, e-mails do backend, manifest web, nome do app Android/web, documentação de uso e README. Não mudam o módulo Go, o pacote Dart, os nomes de container/compose/banco nem os diretórios. A marca evita a palavra "frango". |
| D91 | **Tema único** em `core/theme/granjex_tokens.dart` e `app_theme.dart`: Verde campo #1B6E3A, Verde mata #0E3B21, Âmbar #F2A51A e Âmbar queimado #8F4A00. As cores antigas de `AppColors` apontam para esses tokens. As fontes Barlow (títulos) e Inter (texto) vão **embutidas** como assets com as licenças OFL, sem baixar fonte em tempo de execução, porque o app precisa funcionar sem sinal. O tema escuro **não** foi ativado nesta etapa. |
| D92 | O `applicationId` Android passa a ser `br.com.granjex.app`. As contas de teste passam a usar `@granjex.dev`. Os ícones (mipmaps adaptativos, favicon, PWA) e a abertura são gerados a partir de `brand/png`. Slogan: "Funciona onde o sinal não chega."; linha de apoio: "Sua granja sob controle." |
| D93 | **Campos de valor com milhar:** `NumericInput.grouped`/`money` com `GroupedDecimalInputFormatter` (ponto só como milhar, vírgula como decimal, reagrupa a cada tecla) e `NumberUtils.parseGrouped`. Isso corrige o bug "1.234,56" → 1,23. Valem para dinheiro, peso total entregue e teto de gasto de IA. Campos com milhar não aceitam ponto como decimal. **Revisão:** um ponto digitado (ou colado) seguido de até duas casas e sem vírgula é decimal ("1500.75" → 1.500,75, nunca 150.075); com três dígitos depois ele volta a ser milhar e o campo reagrupa. |
| D94 | **Pesagem com um modo por vez** (ave a ave, por lote, balança automática), com cabeçalho do lote (idade e peso esperado) e painel ao vivo (média, CV, uniformidade, diferença ao padrão, histograma). A curva padrão Cobb 500/Ross 308 vai **embarcada no app** (`curva_padrao.dart`, até 56 dias), para funcionar offline. As leituras da balança vêm de `GET /galpoes/:id/iot/balanca` e precisam de internet. As faixas de estado (ok ≥ −5%, crítico < −10%, CV ≤ 10%, uniformidade ≥ 80%) aparecem como "a validar" até um técnico confirmar. |
| D95 | **Revisão visual obrigatória:** o roteiro `e2e/tests/13-telas-granjex.spec.ts` (ativado por `TELAS_DIR`) fotografa as telas a 390×844 e 1280×900. Os PNGs revisados ficam em `docs/refatoracao/telas-granjex/`. |
| D96 | Os dados de exemplo do seed usam acentos pt-BR nos nomes visíveis. Os valores de enum/CHECK e os dados de referência das migrations não mudam. |
