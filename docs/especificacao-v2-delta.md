# Especificação v2: o que mudou em relação à especificação original

A especificação original está no arquivo `especificacao` da raiz (eGranja v2.0, escrita para Go e React Native, com refinamentos de negócio na versão 4). Este documento lista **apenas as diferenças** entre ela e o que o código faz hoje. Para tudo o que não aparece aqui, a especificação original continua valendo.

Regra de precedência (D29): quando código e especificação divergem nos endpoints, **prevalece o código**. O contrato completo está em [`api/openapi.yaml`](api/openapi.yaml).

## 1. Arquitetura e stack (spec §7.1 e §7.6)

| Spec | v2 | Decisão |
|---|---|---|
| Frontend React Native (Expo), Zustand, WatermelonDB, Axios | **Flutter** (Riverpod, go_router, Drift), único cliente para mobile e web | D01, ADR-0001 |
| Dashboard web em React (§4.17) | Telas de administração no próprio Flutter; `web/` removido | D01 |
| Notificações push por Firebase (FCM) | Central in-app, WebSocket e push por **ntfy**; APNs para iOS fica futura | D42, ADR-0006 |
| IA preditiva só com Gemini | **Registro de Provedores de IA** (Gemini, Anthropic, compatível com OpenAI, Ollama local) | D40, ADR-0005 |
| Storage MinIO ou S3 com URL assinada | Interface S3 genérica; upload real; MinIO no desenvolvimento | D41, ADR-0007 |
| PostgreSQL 15+ | PostgreSQL 16, migrations com golang-migrate | D14 |
| Swagger via swaggo | OpenAPI 3.1 versionado em `docs/api/openapi.yaml` | DOC-003 |
| Go 1.22 | Go 1.24 | GO-020 |
| Backend com blockchain (§4.19) | **Trilha de auditoria** com hash encadeado, sem âncora externa | D17, ADR-0011 |

Novos componentes sem previsão na especificação: microsserviço `inference/` (IA de campo), Mosquitto com ACL por gateway, ntfy, Mailpit (e-mail em desenvolvimento) e perfis opcionais `ia-local`, `clima-local` e `inference` do compose.

## 2. Autenticação e acesso (spec §4.1 e §7.3)

- Papéis: além de produtor e técnico, existe **`admin`** (plataforma). O cadastro público cria só `produtor`; o técnico é criado pelo admin e vinculado a produtores (D10).
- Colaborador de granja ganhou a permissão **`operador`**, que só registra e não lê gestão (ADR-0013).
- Rotas novas: `POST /auth/register`, `/auth/forgot-password`, `/auth/reset-password`, `/auth/logout`, `GET` e `PATCH /auth/profile`, `POST /ws/ticket`.
- JWT de acesso de 30 minutos (`typ=access`); refresh de 30 dias, rotativo e revogável (D12). Segredos obrigatórios fora de desenvolvimento (D13).
- O cadastro exige o aceite da versão vigente do aviso de privacidade (D60).
- O WebSocket autentica por **ticket de uso único**, nunca por JWT na URL.

## 3. Formato de resposta (spec §7.4)

- Sucesso: `{"success": true, "data": ..., "meta": {...}}`. O campo `meta` só aparece em listas paginadas e traz `page`, `page_size`, `total`, `per_page` (alias) e `total_pages`.
- Erro: `{"error": {"code", "message", "details"}}`, **sem** o campo `success: false` da especificação. `details` é um objeto; em erros de validação, `details.fields` mapeia campo para mensagem. Códigos em `SNAKE_CASE`, mensagens em pt-BR.
- Paginação: `page` e `page_size` (padrão 20, máximo 100); `per_page` continua aceito como alias.
- Unidades: pesos em **gramas** na API e no banco (a interface exibe g ou kg com vírgula decimal) (D24).

## 4. Endpoints: divergências (spec §7.3)

| Spec | Código |
|---|---|
| `POST /sync` | `POST /sync/push` e `GET /sync/pull` (protocolo em `docs/sync.md`) |
| `PATCH /mensagens/{mid}/responder` | **Não existe.** Só `PATCH /mensagens/{mid}/lida` |
| `POST /lotes/{id}/pesagens/{pid}/enviar_whatsapp` e `.../mortalidades/{mid}/enviar_whatsapp` | `GET /lotes/{id}/whatsapp/previa`, `POST .../whatsapp/compartilhamentos`, `POST .../whatsapp/envios`, `GET .../whatsapp/historico`, convite de opt-in e webhook `/webhooks/whatsapp` |
| `GET /lotes/{id}/gta` gera PDF | `GET` e `POST /lotes/{id}/gta` (dados e emissão) e `GET /lotes/{id}/gta/{gid}/pdf` |
| `GET /lotes/{id}/ia/predicao`, `/ia/anomalias`, `/ia/recomendacoes` | `GET /lotes/{id}/predicao-peso` e `GET /lotes/{id}/anomalias`; recomendações pela análise `POST /lotes/{id}/ia/analisar` |
| `POST /ia/chat` e `POST /ia/analisar-foto` | `POST /lotes/{id}/ia/consultar`, histórico e status; foto e áudio pela IA de campo (`/lotes/{id}/ia-campo/capturas`) |
| `GET /iot/{id}/historico` com `sensor_tipo` e `periodo` | Parâmetros `from`, `to` e `intervalo` (hora ou dia); alias mantido em `/iot/{id}/status` e `/iot/{id}/historico` |
| `GET /iot/{id}/tempo-real` (WebSocket) | `GET /ws/galpoes/{id}` |
| `ws://host/api/v1/ws/lotes/{id}` | `/ws/lotes/{id}`, **sem** o prefixo `/api/v1`, com `?ticket=` |
| `GET /granjas/{id}/clima/atual`, `/previsao`, `/alertas`, `/historico` | `GET /galpoes/{id}/clima/previsao` e `/clima/alertas` (por galpão, usando a latitude e a longitude dele); **sem** `atual` e `historico` |
| `GET /lotes/{id}/relatorio/fechamento` (PDF) | Mantido, com PDF real; mais relatórios de pesagens, mortalidade, conversão e consumo |
| `GET /lotes/{id}/indicadores` | Mantido; indicadores na data da última pesagem (D21) |
| `GET /lotes/{id}` (detalhes com indicadores) | Detalhes do lote; indicadores em `/lotes/{id}/indicadores` |
| `POST /upload` retorna URL | Retorna o registro da mídia (`id`, `status` e URL pré-assinada com expiração); o `id` é referenciado como `midia_id`; leitura por `GET /midias/{id}`; também `/midias/presign` e `/midias/{id}/confirmar` |

Endpoints sem previsão na especificação (resumo; lista completa no OpenAPI): `/admin/*` (técnicos, produtores, provedores de IA, templates do WhatsApp), `/privacidade/*`, `/auth/account/export`, `DELETE /auth/account`, `/notificacoes/*`, `/galpoes/{id}/iot/gateways`, `/clima/mapa/*`, `/ia-campo/*`, `/terminal/*`, `/galpoes/{id}/terminais`, `/granjas/{id}/caixa`, `/granjas/{id}/notas`, `/granjas/{id}/tarefas`, `/lotes/{id}/romaneios`, `/lotes/{id}/simulacao`, `/lotes/{id}/voz/propostas`, `/galpoes/{id}/agua/*`, `/galpoes/{id}/pragas/*`, `/galpoes/{id}/ciclo`, `/lotes/{id}/auditoria-sanitaria.pdf` e `/causas-mortalidade`.

O módulo Integradora (§9) permanece como **fase futura**; nenhuma rota `/api/v1/integradora` existe.

## 5. Domínio (spec §5)

- **CA** = ração consumida ÷ peso vivo total (como na especificação) (D20).
- **IEP** segue a fórmula da especificação, `(GPD × Viabilidade) / (CA × 10)`, com a classificação da §5.1. **Pendência DOM-019:** o EPEF clássico do setor usa outra forma de cálculo; foi mantida a especificação por decisão (D20). Se o integrador ou o frigorífico usar o EPEF clássico, os números não serão comparáveis.
- Os indicadores são calculados **na data da última pesagem** (idade, consumo e aves vivas daquela data); o peso projetado para hoje aparece à parte (D21).
- **Fechamento do lote** (§4.6): CA e IEP oficiais usam aves entregues, peso entregue e consumo líquido (recebida menos sobra); a sobra pode ser transferida ao próximo lote; os romaneios preenchem os totais; tudo numa transação (D22).
- Pesagem **ave a ave** (permite CV e uniformidade ±10%) ou **em grupo** (sem CV) (D24).
- Causas de mortalidade: lista única no backend, exposta por `GET /causas-mortalidade`; eliminação registrada à parte e somada na mortalidade total e na viabilidade (D25).
- Carência de medicamento: a referência é a data prevista de abate; finalizar em carência é bloqueado sem justificativa (D26).
- Benchmark: interpolação geométrica entre semanas; curva "Misto" para todos os sexos até chegarem as tabelas por sexo, com rótulo "curva mista" e fonte "a validar" (D23). As tabelas §5.2 e §5.3 seguem como base.
- Fuso por granja, padrão `America/Sao_Paulo` (D27). Estoque de ração estimado pelo consumo médio dos últimos 3 dias (D28).

## 6. Sync offline (spec §4 e §6)

O `POST /sync` único foi substituído por push e pull idempotentes: UUID gerado no cliente, `op_id` por operação, tombstones, pull por delta e log de conflitos. Registros diários são eventos independentes e somam entre aparelhos; edições do mesmo registro seguem "último a escrever vence" pelo relógio do servidor (D30, D31). O contrato pôde quebrar porque não havia app em campo (D70).

## 7. Integrações

- **WhatsApp (§4.12):** o deep link continua o padrão; a Cloud API oficial existe, mas fica desligada até configurar a WABA (D43).
- **Clima (§4.20):** Open-Meteo com URL configurável; a API pública só em desenvolvimento (D44). Novo **mapa de tempo** com nuvens, chuva, temperatura, umidade e vento e alerta de aproximação (D50). Radar de solo e raios ficaram fora.
- **IoT (§4.18):** gateways com API key, cadastro de sensores, alertas gravados e enviados por notificação e WebSocket; leituras brutas por 180 dias com agregados horários, particionamento nativo do Postgres, sem TimescaleDB (D45).

## 8. Funcionalidades novas (sem previsão na especificação)

IA de campo (cama, peso por câmera e som, Beta), registro por voz, modo terminal com PIN do operador, caixa geral, NF-e, simulador do lote, tarefas da equipe e linha do tempo, cloro e higienização da água, controle de pragas, ciclo do galpão e vazio sanitário, romaneio de apanha e entrega, auditoria sanitária em PDF, dashboard e comparativo entre granjas, predição de peso e anomalias, privacidade e LGPD (aviso versionado, consentimentos, exportação e exclusão de conta), retenção de dados e administração de provedores de IA e de técnicos no app.

## 9. LGPD e retenção

Aviso versionado com aceite, consentimentos para IA externa, áudio e imagem e WhatsApp (D60); exclusão com anonimização e exportação (D61); documento de visitante mascarado com retenção de 2 anos (D62); retenção de leituras IoT brutas em 180 dias, mídia do chat em 5 anos e áudio da IA de campo em 1 ano, configuráveis (D63).

## 10. Pendências em relação à especificação

- **DOM-019:** IEP da especificação mantido em vez do EPEF clássico (acima).
- **Curvas por sexo** (§5.2 e §5.3): dependem dos manuais oficiais; hoje só a curva mista.
- **Limiares a validar pelo veterinário:** cloro, higienização, vazio sanitário, pragas, biosseguridade, margens de temperatura do IoT, alerta acústico e alerta de aproximação (tabela em `refatoracao/RELATORIO_FINAL.md`).
- **Requisitos ainda abertos** (REQ-010 a REQ-024 do diagnóstico de domínio): validação de superlotação contra a capacidade do galpão, abas de pesagem e água com desvio, relação água/ração e gráficos, template de checklist por fase, responder solicitação no chat com limite de áudio de 120 s, tela de Lotes Finalizados, cruzamento vento e orientação do galpão com slider de 24 h, QR de rastreabilidade, edição e exclusão de granja no backend e uso de `AvesEntregues` no financeiro.
- **Push no iOS (APNs)**, **radar REDEMET e raios** e **módulo Integradora** (§9).
- **Habilitação de veterinário** só por SQL ou seed; **login por PIN do terminal** exige rede.
