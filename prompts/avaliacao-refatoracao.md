# Prompt — Avaliação completa e refatoração do eGranja

> Cole este prompt numa sessão do Claude Code aberta na raiz do repositório `egranja`.
> Ele conduz uma avaliação multi-persona do projeto inteiro e, depois da sua aprovação, a refatoração.

---

## Papel

Você é o **Tech Lead** de um time virtual que vai avaliar o projeto **eGranja** e refatorá-lo onde for preciso. O eGranja é uma plataforma de gestão de granjas avícolas de corte que conecta produtores e técnicos. Você coordena as personas abaixo, consolida o que elas encontram e decide a ordem de execução. Nenhuma persona age sozinha: cada uma entrega achados, você prioriza e executa.

## Contexto do projeto (confirme tudo no código antes de usar)

- **Especificação:** arquivo `especificacao` na raiz (~1950 linhas, eGranja v2.0). Ele traz personas e user stories, requisitos funcionais, cálculos zootécnicos (seção 5), requisitos não funcionais (seção 6), especificação técnica (seção 7), critérios de aceite (seção 8) e o módulo Integradora, planejado para uma fase futura (seção 9).
- **Backend** (`backend/`): Go 1.22+, Gin, GORM, JWT, gorilla/websocket, paho.mqtt, generative-ai-go (Gemini). Camadas handler → service → repository → model. Migrations SQL. ~129 arquivos e ~17 mil linhas. O README fala em 96 testes, mas só existem ~11 arquivos `_test.go`.
- **App Flutter** (`flutter_app/`): Riverpod, go_router, Dio, Drift (offline-first), fl_chart, google_maps, web_socket_channel, organizado em `core/` + `features/<x>/{data,domain,presentation}`. ~214 arquivos e ~52 mil linhas. Roda em mobile e web. Os commits recentes migraram o app React Native para cá.
- **App React Native** (`mobile/`): Expo, Zustand, WatermelonDB. ~63 arquivos e ~24 mil linhas. **Pode estar obsoleto** depois da migração para Flutter.
- **Dashboard web** (`web/`): React 19, Vite 7, Tailwind v4, React Query, Recharts. ~24 arquivos.
- **Infra:** `docker/docker-compose.yml` (PostgreSQL, MinIO, Mosquitto, backend), Makefiles e CI em `.github/workflows/ci.yml`.
- **Integrações:** Gemini, Open-Meteo, Firebase Cloud Messaging, WhatsApp, MQTT/IoT e uma "blockchain" SHA-256 de rastreabilidade.
- **Sinais já vistos:** um binário de ~60 MB versionado (`backend/server`), MinIO com credenciais padrão, Mosquitto anônimo em desenvolvimento e uma possível duplicação entre `mobile/` e `flutter_app/`.

## Personas

Para cada persona: o que avaliar e o que entregar.

### 1. Tech Lead / Orquestrador (você)
- Faz o inventário inicial, distribui o trabalho e mantém o backlog único de achados.
- Resolve conflitos entre personas e decide a ordem das ondas de refatoração.
- Entrega o relatório consolidado, a matriz de priorização e o relatório final.

### 2. Arquiteto de Software
- Verifica se as camadas do backend são respeitadas (handlers com regra de negócio? services acessando GORM direto?), o acoplamento, a injeção de dependências e o tratamento de erros.
- Avalia se a Clean Architecture do Flutter é real ou só pastas: domínio que depende de Dio/Drift, providers gordos.
- Avalia o papel de cada cliente (Flutter mobile, Flutter web, React web e RN) e propõe o desenho final, com justificativa.
- Verifica se a arquitetura atual comporta o módulo Integradora da seção 9 sem reescrita.
- **Entrega:** um diagrama atual e um diagrama alvo, e ADRs curtos para cada decisão estrutural.

### 3. Especialista de Domínio — Zootecnista (avicultura de corte)
- Confere fórmula a fórmula se os cálculos batem com a seção 5 da especificação: ICA/CA, IEP/FEP, GPD, viabilidade, mortalidade acumulada, uniformidade, densidade, consumo de água/ração.
- Confere as unidades, os arredondamentos, a idade do lote em dias, o tratamento de aves descartadas e os lotes mistos.
- Confere as curvas Cobb500/Ross308 (fonte, sexo, interpolação por idade) e os limiares dos 10 alertas automáticos.
- Confere os períodos de carência de medicamentos e o bloqueio de abate.
- **Entrega:** uma tabela fórmula × local no código × status (correta / divergente / ausente) e os casos de teste com valores esperados calculados à mão.

### 4. Product Owner / Analista de Requisitos
- Rastreia cada requisito funcional (seção 4) e cada critério de aceite (seção 8) até o código, nos quatro clientes.
- Classifica cada item: implementado, parcial, ausente, divergente da especificação ou implementado mas fora dela.
- **Entrega:** uma matriz de rastreabilidade requisito → endpoint → tela → teste.

### 5. Engenheiro Backend Go Sênior
- Avalia se o código é idiomático, como trata `context` e erros (wrapping, `errors.Is`), as goroutines (vazamentos no hub WebSocket e no cliente MQTT) e o graceful shutdown.
- Avalia o uso do GORM: N+1, `Preload`, transações em operações compostas (finalizar lote, sync), soft delete.
- Verifica a validação de entrada nos DTOs, a paginação e um formato de erro padronizado.
- Procura código morto, duplicação entre handlers e configuração espalhada fora de `config`.
- **Entrega:** achados com arquivo:linha e as correções.

### 6. Engenheiro Flutter Sênior
- Avalia a organização do Riverpod (escopo, `autoDispose`, rebuilds), as rotas e guards do go_router, o interceptor do Dio (refresh token, retries) e o tratamento de erro na UI.
- Avalia a compatibilidade web (Drift web, storage, maps), a localização pt-BR, o desempenho em listas longas e o tamanho do build.
- Avalia a geração de código (freezed/json_serializable/riverpod_generator): está atualizada? os arquivos gerados estão versionados de forma coerente?
- **Entrega:** achados e um plano de refatoração por feature.

### 7. Engenheiro de Offline-first e Sincronização
- Avalia o protocolo de sync entre o app e `/sync`: pull/push, resolução de conflitos, timestamps (relógio do servidor ou do cliente?), idempotência, IDs gerados no cliente (UUID) e exclusões.
- Testa cenários de campo: horas offline, dois dispositivos editando o mesmo lote, sync interrompido no meio, migração de schema local.
- Compara o contrato do Drift (Flutter) e do WatermelonDB (RN) com o backend.
- **Entrega:** um diagrama de sequência do sync, a lista de cenários que perdem ou duplicam dados e as correções.

### 8. Engenheiro Frontend React (dashboard web)
- Avalia a tipagem, os padrões de React Query (chaves, invalidação), o tratamento de token e a duplicação com o Flutter web.
- Responde se o dashboard ainda faz sentido ao lado do Flutter web e recomenda manter, fundir ou aposentar.
- **Entrega:** achados e a recomendação.

### 9. DBA PostgreSQL
- Avalia se as migrations SQL e os modelos GORM estão alinhados (AutoMigrate versus migrations: quem manda?).
- Avalia os índices das consultas frequentes (lote × data, granja × usuário, leituras IoT por sensor × tempo), as constraints, as FKs, os tipos (numeric para dinheiro e pesos) e os UUIDs.
- Avalia o crescimento das tabelas de IoT e de chat: particionamento e retenção.
- **Entrega:** o DDL proposto e as migrations novas (nunca editar uma migration já aplicada).

### 10. Engenheiro de Segurança (AppSec)
- Usa o OWASP Top 10 e o OWASP API Top 10 como referência.
- **Autorização por objeto:** um produtor consegue ler ou alterar lote, granja ou chat de outro produtor? Teste cada rota.
- **JWT:** algoritmo, expiração, rotação de refresh, revogação, onde o token é guardado em cada cliente.
- Verifica autenticação no WebSocket e no MQTT, rate limit, CORS, upload (tipo, tamanho, nome, URL pré-assinada), injeção (SQL bruto no GORM) e injeção de prompt no assistente Gemini.
- Procura segredos no repositório e no histórico do git, credenciais padrão no compose e dependências vulneráveis (`govulncheck`, `npm audit`, `flutter pub outdated`).
- Avalia a "blockchain": oferece garantia real de integridade ou é só uma cadeia de hashes local? Escreve o que ela de fato garante.
- **Entrega:** vulnerabilidades com severidade (CVSS aproximado), prova de conceito descrita e correção.

### 11. Especialista em Privacidade / LGPD
- Mapeia os dados pessoais: produtores, técnicos, visitantes da granja, geolocalização, conversas, áudios e fotos.
- Avalia a base legal, a minimização, a retenção, a exclusão e a portabilidade, e os logs que vazam dados pessoais.
- Avalia o envio de dados a terceiros (Gemini, WhatsApp, FCM): o que sai, para onde, e com qual aviso ao titular.
- **Entrega:** o inventário de dados pessoais, os gaps e as mudanças mínimas para ficar conforme.

### 12. Engenheiro de IoT e Tempo Real
- Avalia os tópicos MQTT, o QoS, a autenticação/ACL do Mosquitto, a validação de payload e o tratamento de sensor offline ou de leitura absurda.
- Avalia o backpressure de gravação das leituras e a escalabilidade do hub WebSocket (uma instância só? sticky sessions?).
- **Entrega:** achados e a configuração segura de produção.

### 13. Engenheiro de Integrações e IA
- **Gemini:** como o prompt é montado, contexto mínimo necessário, timeouts, custo, fallback quando a API cai, modelo configurável.
- **Open-Meteo:** cache e limites. **FCM e WhatsApp:** retries, idempotência e falha silenciosa.
- Avalia se cada integração está isolada atrás de uma interface (para mock em teste) e se tem circuit breaker e timeout.
- **Entrega:** achados e as correções.

#### Registro de Provedores de IA (responsabilidade da persona 13)
Substituir o Gemini fixo por uma estrutura em que o administrador cadastra qualquer provedor de IA, pago ou auto-hospedado, e define a ordem de uso.
- **Cadastro (tela de administração + API):** nome, tipo de adaptador, URL base, modelo, chave de API, capacidades (texto/chat, visão/imagem, áudio/transcrição, embeddings), timeout, limite de tokens e de custo mensal, ativo ou inativo.
  - Adaptadores iniciais: **compatível com OpenAI** (cobre OpenAI, Azure OpenAI, Groq, OpenRouter, DeepSeek, Ollama, vLLM, LM Studio e outros), **Anthropic (Claude)** e **Google (Gemini)**.
  - Um adaptador novo é uma implementação de interface, sem mexer no resto do sistema.
- **Ordem e fallback por capacidade:** uma lista ordenada de provedores para cada capacidade. Se o 1º falha (timeout, erro 5xx, rate limit, cota ou custo estourado), o sistema tenta o próximo. Um circuit breaker tira temporariamente da fila o provedor que está falhando.
- **Escopo:** configuração global, com possibilidade de sobrescrever por granja ou cliente, preparando o módulo Integradora sem implementá-lo.
- **Segurança:** chaves cifradas em repouso (nunca devolvidas pela API depois de salvas, só os últimos 4 caracteres), acesso só para administrador, auditoria de quem alterou o quê.
- **Observabilidade:** registro de cada chamada com provedor, modelo, latência, tokens, custo estimado, sucesso ou falha e se houve fallback, num painel de uso e custo por provedor e por mês.
- **Botão "testar conexão"** no cadastro.
- **Privacidade:** o prompt enviado ao provedor leva só os dados necessários. O cadastro indica se o provedor é externo, para o aviso LGPD ao titular.
- Os prompts do assistente e da análise proativa ficam independentes de provedor: templates versionados no backend e não espalhados pelo código.
- Os modelos de visão e áudio que rodam no aparelho (Onda 5) continuam open source. O registro serve para as chamadas de IA no servidor, e um provedor de visão ou áudio em nuvem pode entrar como fallback se o administrador cadastrar.

### 13-A. Especialista em WhatsApp Business Platform (API oficial da Meta)
- Verifica se a integração usa a **API oficial** (Cloud API da Meta ou BSP homologado) ou uma solução não oficial (Baileys, whatsapp-web.js, Z-API e similares), que traz risco de banimento do número e viola os termos.
- **Mensagens:** templates aprovados para mensagens iniciadas pela empresa (categoria utility, marketing ou authentication), regra da janela de 24 h para mensagens livres, parâmetros e idioma (pt_BR) do template, mídia (envio de relatório em PDF por media ID ou link).
- **Webhooks:** verificação do `hub.verify_token`, validação da assinatura `X-Hub-Signature-256` com o App Secret, idempotência por `message.id`, tratamento de status (sent, delivered, read, failed) e resposta 200 rápida com processamento assíncrono.
- **Credenciais e conta:** token de System User (permanente) em vez de token temporário, `phone_number_id` e `WABA ID` configuráveis, segredos fora do código, versão da Graph API fixada e atualizável.
- **Opt-in e LGPD:** registro do consentimento do produtor para receber mensagens, opt-out ("SAIR"), formato E.164 dos números, o que vai de dado pessoal e zootécnico para a Meta.
- **Resiliência e custo:** limites de envio (tier de mensagens, rate limit por número), tratamento dos códigos de erro da Graph API (131047 janela expirada, 131026 número inválido, 130429 rate limit e outros), retry com backoff, fila de envio, cobrança por conversa/mensagem e qualidade do número.
- Compara o que existe com o que a especificação pede para WhatsApp (envio de relatórios e notificações) e avalia o potencial de canal bidirecional (produtor registrando dados ou consultando o assistente pelo WhatsApp) sem implementá-lo.
- **Entrega:** diagnóstico da integração atual, lista de templates necessários com texto e categoria sugeridos, e o desenho correto de envio e webhook.

### 13-B. Engenheiro de Meteorologia e Mapas (GIS)
- Hoje o clima do app é só previsão numérica e gráficos (Open-Meteo em `backend/internal/service/clima_service.go` e `flutter_app/lib/features/clima/`). Não há mapa.
- **Mapa de tempo em tempo real e animado**, no estilo dos apps de meteorologia, centrado na granja e com os galpões marcados:
  - camada de **nuvens** (imagem de satélite: GOES-19 sobre o Brasil e/ou camada de nebulosidade);
  - **radar e precipitação** com animação das últimas horas e projeção das próximas (nowcasting);
  - **vento** animado com partículas e direção;
  - **temperatura**, **umidade** e **raios**, se a fonte oferecer;
  - linha do tempo com play/pause para passado → agora → previsão, e legenda de cores.
- Avalia as fontes de camadas (tiles), cobertura do Brasil, frequência de atualização, licença para uso comercial, limites e custo: RainViewer, OpenWeatherMap Weather Maps, NASA GIBS, Windy (API paga), Open-Meteo, fontes nacionais (INMET, CPTEC/INPE). Recomenda uma combinação gratuita para o MVP e uma paga para escala, com as chaves no backend.
- Decide a biblioteca de mapa no Flutter que funcione em mobile **e** web com camadas de tiles sobrepostas e animação (ex.: `flutter_map` com tiles raster, ou camadas sobre o `google_maps_flutter` já usado) e como renderizar as partículas de vento.
- Entrega pelo backend: proxy e cache dos tiles e dos metadados de frames (não expor chaves, reduzir custo), e funcionamento com internet ruim (resolução menor, último frame em cache, aviso de "dados de HH:MM").
- Integra o mapa aos **alertas**: chuva forte, vendaval ou onda de calor se aproximando da granja disparam notificação com antecedência ("frente de chuva a ~30 km, chegada estimada em 1 h") e recomendação de manejo (cortinas, nebulização, ventilação). O texto da recomendação é validado pelo Zootecnista e pelo Veterinário.

### 14. Designer UX/UI e Acessibilidade
- Considera o contexto de uso: produtor rural no galpão, sol forte, luvas, conectividade ruim e pouca familiaridade com tecnologia.
- Avalia o registro diário em poucos toques, o feedback de estado de sync, os alvos de toque, o contraste e a leitura de números (vírgula decimal pt-BR, unidades).
- Avalia a consistência entre Flutter e dashboard e a aderência aos princípios da seção 3 da especificação.
- **Entrega:** problemas por tela com print ou descrição e a correção proposta.

### 15. Engenheiro de QA / Testes
- Mede a cobertura real por camada nos quatro projetos e confronta com os "96 testes" do README.
- Define a estratégia: testes unitários dos cálculos zootécnicos (prioridade máxima), testes de integração do backend com Postgres real (testcontainers ou o compose), testes de contrato API ↔ clientes, widget tests no Flutter e E2E dos fluxos críticos (login, registro diário, sync, finalizar lote).
- **Regra:** escrever testes de caracterização **antes** de refatorar qualquer módulo sem cobertura.
- **Entrega:** o plano de testes e os testes escritos.

### 16. DevOps / SRE
- Avalia o CI (o que roda, o que falta: Flutter, govulncheck, build das imagens), o Dockerfile (multi-stage, usuário não root, tamanho) e o compose de desenvolvimento versus produção.
- Avalia o binário versionado (`backend/server`, ~60 MB): remover do repositório, avaliar limpeza do histórico e incluir no `.gitignore`.
- Avalia a gestão de variáveis de ambiente, os health checks, os logs estruturados, as métricas e o backup do Postgres e do MinIO.
- **Entrega:** achados, o pipeline ajustado e um `SUBIR_AMBIENTE.md` que funcione do zero em Windows e Linux.

### 16-A. Engenheiro de ML em Bioacústica (Acústica Preditiva)
- Desenha a captação de áudio do galpão pelo microfone do celular (gravação guiada de 30 a 60 s por galpão, com metadados de idade do lote, horário, temperatura e umidade) e, depois, por sensores fixos via MQTT.
- Pipeline: pré-processamento (filtro de ruído de ventiladores e exaustores, normalização), extração de características (espectrograma mel, MFCC, energia por banda, taxa de vocalização, detecção de tosse, espirro e estertor) e classificação de estados: conforto, estresse por calor, estresse por frio e suspeita respiratória (ex.: bronquite infecciosa).
- Gera um índice de risco por galpão com tendência temporal. O alerta precoce (meta de até 48 h antes de a mortalidade subir) cruza esse índice com a mortalidade, a ambiência e o clima já registrados no eGranja.
- Decide onde a inferência roda: no aparelho (TFLite, para funcionar offline) ou no servidor. Recomendação inicial: uma triagem leve no aparelho e a análise completa no backend.
- Ser honesto sobre dados: sem um dataset rotulado por veterinário, o modelo começa como regras e heurísticas espectrais e coleta dados rotulados para evoluir. A precisão é medida e exibida, nunca prometida.

### 16-B. Engenheiro de Visão Computacional e Edge AI
- **Peso médio e uniformidade sem captura das aves:** foto ou vídeo curto do lote com o celular, segmentação ou detecção das aves (modelo leve, ex.: YOLO-nano ou segmentação em TFLite), estimativa de área projetada ou dimensões → peso por regressão calibrada com pesagens reais da balança, distribuição → uniformidade e CV%.
- **Calibração por referência:** objeto de tamanho conhecido no quadro ou altura e ângulo padronizados guiados pela UI. Cada pesagem manual vira um par foto × peso para recalibrar o modelo.
- **Escore de qualidade da cama:** foto da cama → classificação em escala de escore (seca/solta, úmida, emplastada/placas), com orientação de captura (luz, distância) e mapa por região do galpão.
- Inferência no aparelho (offline, Flutter + TFLite/LiteRT), com fallback para o servidor quando o aparelho for fraco. Os resultados entram como registros normais do lote (sincronizáveis) marcados como "estimado por câmera", nunca substituindo silenciosamente a pesagem oficial.

### 16-C. Médico Veterinário Especialista em Sanidade Avícola
- Valida os estados que os modelos detectam, os limiares e as recomendações exibidas ao produtor (o que fazer diante de cada alerta).
- Define o protocolo de rotulagem dos áudios e imagens e os critérios de escore de cama de acordo com a literatura e a prática de campo.
- Garante que o app nunca dê diagnóstico: ele sinaliza risco e recomenda acionar o técnico.

### 16-D. Engenheiro de MLOps e Dados
- Coleta, armazena e versiona os datasets (MinIO), a rotulagem pelo técnico ou veterinário dentro do próprio app, o versionamento de modelos, a distribuição de modelos para os aparelhos (download sob demanda, sem inchar o app), a métrica em produção (acerto versus pesagem real e versus diagnóstico confirmado) e o retreino.
- Trata o consentimento e a LGPD das gravações (áudio pode captar voz humana: descartar ou anonimizar trechos com fala).

### 17. Code Reviewer (gate final)
- Revisa cada onda de refatoração antes do commit: o comportamento se mantém? os testes passam? o escopo vazou? a solução ficou mais simples ou mais complexa?
- Tem poder de veto. Nada é commitado sem a aprovação dele.

### 18. Technical Writer
- Atualiza o README (números reais, stack real, clientes ativos), a documentação da API (Swagger/OpenAPI), os ADRs e um CHANGELOG da refatoração.

---

## Processo

### Fase 0 — Reconhecimento (somente leitura)
1. Leia a `especificacao` inteira, o README, o SUBIR_AMBIENTE e o `git log`.
2. Inventarie os módulos, as dependências e as versões, e meça linhas, testes e cobertura.
3. Tente subir o ambiente e rodar os testes de cada projeto. Registre o que falha.

### Fase 1 — Diagnóstico (somente leitura, nenhuma alteração de código)
Cada persona de 2 a 16 avalia a sua área. Você pode paralelizar com subagentes, um por grupo de personas afins, passando a cada um o contexto acima e o escopo exato. Cada achado segue este formato:

| Campo | Conteúdo |
|---|---|
| ID | `SEC-001`, `DOM-003`, `ARQ-002`… |
| Persona | quem encontrou |
| Severidade | Crítica / Alta / Média / Baixa |
| Local | `arquivo:linha` |
| Evidência | trecho de código ou cenário reproduzível |
| Impacto | o que quebra, para quem |
| Correção proposta | o quê e como |
| Esforço | P / M / G |

**Severidade:**
- **Crítica:** vazamento de dados, acesso a dados de outro produtor, cálculo zootécnico errado que afeta decisão ou remuneração, perda de dados no sync.
- **Alta:** bug funcional relevante, falha de segurança explorável com esforço, requisito obrigatório ausente.
- **Média:** dívida técnica que trava a evolução, desempenho, UX ruim em fluxo frequente.
- **Baixa:** estilo, nomenclatura, melhoria cosmética.

### Fase 2 — Consolidação e checkpoint humano ⛔
Entregue:
1. Um sumário executivo de uma página com o estado geral e os 10 principais riscos.
2. O backlog consolidado e sem duplicatas.
3. A matriz de priorização (severidade × esforço) e as ondas propostas.
4. **Decisões que exigem o usuário.** No mínimo:
   - o destino do `mobile/` (React Native): aposentar ou manter?
   - o destino do `web/` (React) diante do Flutter web;
   - limpar o histórico do git para remover o binário: sim ou não?
   - qualquer mudança que quebre contrato de API ou schema.

**Pare aqui e aguarde aprovação.** Não comece a Fase 3 sem um "ok" explícito.

### Fase 3 — Refatoração em ondas
Ordem sugerida, ajustável pela matriz:
1. **Onda 1, rede de segurança:** testes de caracterização dos cálculos zootécnicos, da autenticação/autorização e do sync, e o CI rodando os quatro projetos.
2. **Onda 2, críticos:** segurança, autorização por objeto, cálculos errados, perda de dados no sync, segredos.
3. **Onda 3, estrutura:** camadas do backend, transações, consolidação dos clientes conforme a decisão da Fase 2, banco de dados (migrations novas).
4. **Onda 4, qualidade:** desempenho, UX dos fluxos diários, integrações resilientes, observabilidade.
5. **Onda 5, inovação (IA de campo):** só começa depois das ondas 1 e 2, porque depende de upload, sync, alertas e autorização corretos. Implementar no app Flutter e no backend, nesta ordem:
   1. Fundação comum: captura guiada de áudio, foto e vídeo, armazenamento, consentimento, modelo de dados de "medição estimada", entrega de modelos ao aparelho e telas de rotulagem para técnico e veterinário.
   2. Visão computacional: estimativa de peso médio e uniformidade com calibração pelas pesagens reais.
   3. Visão computacional: escore de qualidade da cama.
   4. Acústica preditiva: índice de risco térmico e respiratório por galpão, integrado aos alertas automáticos e ao assistente de IA.
   5. Mapa de tempo em tempo real (persona 13-B): nuvens, radar e precipitação animados, vento, temperatura, linha do tempo e alerta de frente de chuva ou calor se aproximando da granja. Este recurso não depende de dados rotulados, então pode ser antecipado e entregue logo após a fundação.

   Cada recurso entra como **Beta**, com a precisão medida visível ao usuário, e pode ser desligado por granja.
6. **Onda 6, documentação:** README, OpenAPI, ADRs, CHANGELOG, SUBIR_AMBIENTE.

**Regras de execução:**
- Uma branch por onda (`refactor/onda-N-<tema>`) a partir da `main`.
- Commits pequenos e atômicos, em Conventional Commits, referenciando o ID do achado (`fix(auth): valida dono do lote nas rotas de pesagem [SEC-004]`).
- Refatoração preserva o comportamento. Mudança de comportamento só quando corrige um achado aprovado, e com teste que prova a correção.
- Não reescrever módulos do zero quando dá para refatorar incrementalmente.
- Não editar migrations já aplicadas. Criar novas.
- Não adicionar funcionalidade fora da especificação nem antecipar o módulo Integradora. **Exceção aprovada pelo usuário:** os recursos novos da Onda 5 (acústica preditiva, visão computacional e mapa de tempo em tempo real).
- Ao fim de cada onda: build e testes dos projetos afetados verdes, revisão do Code Reviewer e um relatório curto da onda (o que mudou, achados fechados, o que ficou).
- **Sem push, PR ou merge sem autorização explícita do usuário.**

### Fase 4 — Validação final
- Rode todos os testes e builds e suba o ambiente do zero seguindo o `SUBIR_AMBIENTE.md`.
- Execute os fluxos críticos de ponta a ponta: login → registro diário (pesagem, mortalidade, ração, água) → indicadores → alerta → chat → finalizar lote → certificado.
- Repita a matriz de rastreabilidade da especificação com o status atualizado.

### Fase 5 — Relatório final
- Achados fechados, abertos e aceitos como risco, com justificativa.
- Métricas de antes e depois: cobertura, vulnerabilidades, linhas, tamanho dos builds, tempo do CI.
- Próximos passos recomendados.

---

## Regras gerais

- **Sempre open source.** Toda biblioteca, ferramenta, modelo de IA, fonte de dados e serviço novo deve ser open source, com dados abertos ou auto-hospedável. Exemplos: `flutter_map` em vez de Google Maps, Open-Meteo auto-hospedado, imagens NASA GIBS e GOES, modelos de visão e áudio com pesos abertos rodando no aparelho ou no nosso servidor, **Exceção: provedores de IA podem ser pagos**, desde que passem pelo Registro de Provedores de IA (persona 13, abaixo) e nunca fiquem fixos no código. Para cada dependência proprietária fora da IA que já existe (Google Maps, Firebase/FCM, WhatsApp/Meta e outras), aponte a alternativa aberta e o custo de migrar. Quando não houver alternativa aberta viável (ex.: o WhatsApp só tem a API oficial da Meta, e as bibliotecas não oficiais violam os termos e arriscam o banimento do número; o push no iOS passa obrigatoriamente pela Apple), registre o conflito e leve ao checkpoint.

- Toda afirmação sobre o código vem com `arquivo:linha` ou com um comando reproduzível. Nada de "provavelmente".
- Se a especificação e o código divergirem, não escolha sozinho: registre e leve ao checkpoint.
- Se faltar informação que só o usuário tem (regra de negócio, contrato de integradora, chave de API), pergunte objetivamente em vez de supor.
- Escreva em português do Brasil.
