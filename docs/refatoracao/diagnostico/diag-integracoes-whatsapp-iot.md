# Diagnóstico — Integrações, IA, WhatsApp e IoT/Tempo Real (eGranja)

Personas: **12. Engenheiro de IoT e Tempo Real**, **13. Engenheiro de Integrações e IA**, **13-A. Especialista em WhatsApp Business Platform**.
Fase 1, somente leitura. Go não está instalado e o Docker não está rodando, então nada foi executado: todas as evidências vêm da leitura do código (`arquivo:linha`, relativo à raiz do repositório).

---

## 0. Resumo

| Severidade | WA | INT | IOT | Total |
|---|---|---|---|---|
| Crítica | 0 | 1 | 1 | **2** |
| Alta | 2 | 2 | 5 | **9** |
| Média | 5 | 13 | 11 | **29** |
| Baixa | 4 | 4 | 4 | **12** |
| **Total** | 11 | 20 | 21 | **52** |

Pontos principais:
1. **WhatsApp não usa nenhuma API**, nem a oficial nem uma não oficial. O app Flutter abre o *click-to-chat* oficial (`https://wa.me/<num>?text=`), e é a própria pessoa que aperta "enviar" no WhatsApp dela. Isso **segue a especificação** (§4.12 pede deep link) e não traz risco de banimento nem custo. Por outro lado, o backend tem endpoints órfãos que gravam `status="enviado"` sem enviar nada, e há um IDOR na exclusão de destinatário. Nenhum item da Cloud API existe (templates, webhook, assinatura, token, fila). Eles só passam a valer se o usuário decidir automatizar os envios (ver §4).
2. **Mídia e push não existem de fato.** O upload descarta o arquivo e devolve uma URL fictícia (perda silenciosa de fotos e áudios). O FCM nunca envia nada (falta a fonte de device token e o app não tem `firebase_messaging`).
3. **Gemini:** o modelo pode ser configurado por `GEMINI_MODEL`, mas o default `gemini-2.0-flash` está fixo em 3 lugares, e a auditoria grava sempre esse valor. O endpoint `/ia/analisar` não tem limite diário. As chamadas não têm timeout nem teto de tokens.
4. **IoT:** o broker é anônimo e sem TLS. Não há validação de plausibilidade. Os alertas de sensor só vão para o log (nenhum push e nenhum WebSocket). O endpoint HTTP do gateway com API key, pedido na especificação, não existe. A gravação é síncrona, uma linha por leitura.
5. **WebSocket:** qualquer usuário que se cadastre como `tecnico` entra no chat de **qualquer** lote. O JWT vai na query string e é logado. O hub fica em memória e não escala horizontalmente. O servidor agrupa mensagens com `\n` num único frame, e o cliente Flutter não sabe separar.

---

## 1. Achados — WhatsApp (persona 13-A)

| ID | Persona | Sev. | Local | Evidência | Impacto | Correção proposta | Esf. |
|---|---|---|---|---|---|---|---|
| WA-001 | 13-A | Média | `backend/internal/handler/whatsapp_handler.go:164-206` (status em `:195`) | `EnviarWhatsapp` só cria `WhatsappSendHistory{Status: "enviado"}`. Não chama nenhuma API, e nenhum cliente chama esse endpoint (grep por `enviar_whatsapp`/`whatsapp_recipients` em `flutter_app/`, `web/` e `mobile/` não encontra nada) | O histórico pode registrar envios que nunca aconteceram (falha silenciosa e dado falso). O código morto confunde quem lê | Com deep link: renomear para "registrar compartilhamento" e gravar `status='compartilhado'`, só depois de o cliente confirmar. Com Cloud API: trocar por enfileiramento no outbox (§4) com status `queued`, atualizado pelo webhook | P |
| WA-002 | 13-A / AppSec | **Alta** | `whatsapp_handler.go:130-141`; `backend/internal/repository/whatsapp_repository.go:41-50` | O handler valida o acesso ao lote do path e chama `DeleteRecipient(rid)`, que executa `DELETE ... WHERE id = ?` **sem filtrar por `lote_id`** | Um usuário com acesso a qualquer lote apaga destinatários de lotes de outro produtor, desde que conheça o UUID (IDOR / BOLA) | `DeleteRecipient(loteID, rid)` com `WHERE id = ? AND lote_id = ?`, mais um teste de autorização | P |
| WA-003 | 13-A | Média | `whatsapp_handler.go:176-197` | `RecipientID`, `PesagemID` e `MortalidadeID` não são conferidos contra o lote. `TipoEnvio` é string livre (as tags `validate` do model nunca são executadas, só o `binding` do Gin). Um valor fora de `('pesagem','mortalidade','resumo_diario','fechamento')` bate no CHECK de `001_initial.sql:279` | Dá para gravar histórico no destinatário de outro lote. Entrada inválida retorna 500 em vez de 400 | Validar a pertença de cada ID ao lote (`FindRecipientByID`, que existe em `whatsapp_repository.go:53` e não é usado) e aplicar `binding:"oneof=..."` | P |
| WA-004 | 13-A / DBA | Média | `backend/migrations/001_initial.sql:274` | `whatsapp_recipient_id UUID NOT NULL REFERENCES whatsapp_recipients(id)` não tem `ON DELETE`. `DeleteRecipient` (repo `:42`) faz hard delete | Um destinatário que já tem histórico não pode ser removido: erro de FK, 500 | Nova migration: soft delete (`deleted_at`) ou `ON DELETE SET NULL` com o número desnormalizado no histórico | P |
| WA-005 | 13-A / PO | **Alta** | `flutter_app/lib/features/lote_detail/presentation/screens/forms/nova_pesagem_screen.dart:276-332`; `.../nova_mortalidade_screen.dart:94-145`; `flutter_app/lib/features/config/presentation/providers/whatsapp_config_provider.dart:49,74` | A especificação (§4.12 e §4.3, linhas 189 e 195 de `especificacao`) pede um botão "Enviar via WhatsApp" **em cada card**, um modal para **escolher um destinatário salvo ou adicionar um novo**, **pré-visualização** da mensagem e **registro em `whatsapp_send_histories`**, além do modelo de **resumo diário**. O Flutter só oferece o envio logo depois de criar a pesagem ou a mortalidade, para **um único número de "integrador" guardado no aparelho** (secure storage/localStorage). Não há prévia, histórico nem resumo diário | O requisito US-03 fica só parcialmente atendido. O número se perde ao trocar de aparelho ou reinstalar e não vale por lote | Usar os endpoints `/lotes/:id/whatsapp_recipients` que já existem. Criar o modal de seleção e a prévia, e chamar o "registrar compartilhamento" depois do `launchUrl` | M |
| WA-006 | 13-A / Domínio | Média | `flutter_app/lib/core/utils/whatsapp_utils.dart:41-81` | A mensagem de pesagem tem só galpão, data, amostras, peso médio e total de aves. O modelo da especificação (linhas 355-367) exige lote, idade, aves vivas, padrão da linhagem, diferença %, uniformidade, GPD e CA parcial. A de mortalidade não traz % do dia, acumulado nem aves vivas. Peso com `toStringAsFixed(0)` e sem separador pt-BR | O técnico ou a integradora recebe menos informação do que a especificação promete | Montar a mensagem no **backend** (`GET /lotes/:id/pesagens/:pid/whatsapp_texto`), com indicadores calculados no servidor e formatação pt-BR. O cliente só abre o deep link. A mesma função serve de base para os parâmetros dos templates (§3) | M |
| WA-007 | 13-A | Média | `backend/internal/handler/relatorio_handler.go:55-65`; `flutter_app/pubspec.yaml` (sem `share_plus`) | O PDF de fechamento existe no backend (§4.11 diz "compartilhável via WhatsApp"), mas o deep link só leva texto e o app não tem *share sheet* de arquivo | O relatório de fechamento não chega ao WhatsApp | Curto prazo: `share_plus` com o PDF baixado (o usuário escolhe o WhatsApp). Com Cloud API: template com header DOCUMENT e media ID (§4) | P |
| WA-008 | 13-A / LGPD | Baixa | `whatsapp_config_provider.dart:73`; `whatsapp_utils.dart:22`; `whatsapp_handler.go:34`; `backend/internal/model/whatsapp_recipient.go:14` | O número só passa por "remover não dígitos". Não há validação E.164 nem DDI obrigatório. O backend aceita qualquer string de até 20 caracteres | Um número sem DDI 55 abre a conversa errada ou não abre. Não existe chave canônica | Normalizar para E.164 (`+55DDNNNNNNNNN`) com libphonenumber (`nyaruka/phonenumbers` no Go, `phone_numbers_parser` no Dart) e guardar `numero_e164` | P |
| WA-009 | 13-A / PO | Baixa | `backend/cmd/server/main.go:253` | A rota é `POST /lotes/:id/enviar_whatsapp`. A especificação (linhas 1193-1194) define `/lotes/{id}/pesagens/{pid}/enviar_whatsapp` e `/mortalidades/{mid}/enviar_whatsapp` | Contrato divergente | Levar ao checkpoint e alinhar | P |
| WA-010 | 13-A | Baixa | `mobile/src/screens/lote/LotePesagensTab.tsx:108,113` | O RN usa `whatsapp://send?text=` **sem `phone`** | O usuário precisa escolher o contato manualmente. App possivelmente obsoleto | Resolver junto com a decisão sobre o `mobile/` | P |
| WA-011 | 13-A / LGPD | Baixa | `001_initial.sql:260-268` | `whatsapp_recipients` guarda nome e telefone de **terceiros** (técnico, integradora) sem base legal registrada, sem retenção e sem origem do consentimento | Dado pessoal de terceiro sem governança. Com Cloud API, enviar sem opt-in do destinatário viola a política da Meta | Colunas `consentimento_em`, `consentimento_origem`, `opt_out_em` e retenção atrelada ao lote (ver §4.6) | P |

**Diagnóstico 13-A sobre a Cloud API (situação atual):**

| Item do checklist 13-A | Situação |
|---|---|
| API oficial ou não oficial | **Nenhuma.** Só o deep link oficial `wa.me` / `api.whatsapp.com/send`. Não há Baileys, whatsapp-web.js, Z-API etc. (grep em todo o repositório). Sem risco de banimento |
| `graph.facebook.com/vXX/{phone_number_id}/messages` | Ausente. Nenhuma variável `WHATSAPP_*` em `backend/.env.example` nem em `backend/internal/config/config.go:13-61` |
| Templates, janela de 24 h, `pt_BR` | Não aplicável hoje. No deep link quem envia é a pessoa, então não há janela nem template |
| Mídia (PDF por media ID ou link) | Ausente (WA-007) |
| Webhook (`hub.verify_token`, `X-Hub-Signature-256`, idempotência, status) | Ausente. Nenhuma rota pública de webhook em `main.go:151-322` |
| Token de System User, `phone_number_id`, WABA ID, versão da Graph | Ausentes |
| Opt-in / opt-out ("SAIR") / E.164 | Ausentes (WA-008, WA-011) |
| Códigos de erro (131047, 131026, 130429...), retry, fila, rate limit, custo | Ausentes |
| Canal bidirecional | Ausente. Potencial avaliado em §4.8 |

---

## 2. Achados — Integrações e IA (persona 13)

| ID | Persona | Sev. | Local | Evidência | Impacto | Correção proposta | Esf. |
|---|---|---|---|---|---|---|---|
| INT-001 | 13 | **Crítica** | `backend/internal/service/upload_service.go:101-106,108-119`; `go.mod` (sem `minio-go`) | `// Em producao, aqui faria o upload para MinIO`, depois `io.Copy(io.Discard, file)`. A função devolve `URL: "/media/fotos/<uuid>.jpg"` e um `ThumbnailURL` que nunca foram gerados. Nenhuma rota serve `/media` | **Todas as fotos e áudios do chat** (evidência de diligência técnica, §4.7) são descartadas sem aviso, enquanto o cliente acredita que o upload deu certo. Perda de dados irreversível | Criar a interface `ObjectStorage {Put, PresignGet, Delete}` com `minio-go/v7`. Bucket privado, chave `lotes/<lote_id>/<uuid>.<ext>` derivada do MIME detectado. Guardar a **chave** (não a URL) em `mensagens`. Servir por URL pré-assinada GET de 15 min, gerada ao listar. Thumbnail assíncrono. Até isso existir, devolver 501 em vez de fingir sucesso | M |
| INT-002 | 13 | **Alta** | `backend/internal/service/notificacao_service.go:65-71`; `backend/cmd/server/main.go:85-86`; `flutter_app/pubspec.yaml` (sem `firebase_messaging`) | `getDeviceToken` nunca é atribuído, então `EnviarPush` sempre `return nil`. `main.go` faz `_ = notificacaoService`. Não há tabela nem endpoint de device token. O app Flutter não registra token | Os requisitos de push (alertas §4.10 linha 323, chat linha 241, vacinação linha 405, IoT §4.18) não funcionam. Falha 100% silenciosa | Tabela `dispositivos_push(usuario_id, token, plataforma, last_seen, invalid_at)`, `POST/DELETE /me/dispositivos`, `firebase_messaging` no Flutter e injeção do `NotificacaoService` em alerta, chat, MQTT e clima | M |
| INT-003 | 13 / AppSec | **Alta** | `backend/internal/handler/ia_handler.go:151-168` | `Analisar` chama o Gemini **sem** o `CountByUsuarioHoje` que `Consultar` faz em `:75-84` | Um usuário em loop gera custo ilimitado no Gemini. Viola §4.16 ("máx. 100 chamadas/dia por usuário") | Aplicar o mesmo limite. Cachear a análise por lote por 24 h ou até o próximo registro (§4.16, "Cache de respostas") | P |
| INT-004 | 13 | Média | `ia_handler.go:75-84,113,131-134` | É "count, depois chama, depois grava". N requisições paralelas passam pelo limite. Chamadas que falham ou que não foram gravadas (`:131` só loga) não contam | O limite diário pode ser burlado | Reservar a cota antes da chamada (INSERT com `status='pendente'`, ou contador `UPDATE ... SET n=n+1 WHERE n < max RETURNING`) | P |
| INT-005 | 13 | Média | `backend/internal/service/ia_service.go:56-59,94-100,150-156` | `genai.ClientConfig` sem `HTTPOptions.Timeout`. `GenerateContentConfig` sem `MaxOutputTokens`, `Temperature` ou `SafetySettings`. O contexto é o do request, que o `WriteTimeout` de 30 s não cancela | Requisições penduradas, respostas longas e caras, latência imprevisível | `context.WithTimeout(ctx, 20s)`, `MaxOutputTokens` de ~800 (chat) e ~1500 (análise), temperatura de 0.3–0.4, retry de 1 tentativa só em 429/503 com backoff | P |
| INT-006 | 13 / AppSec | Média | `ia_service.go:85` | `fmt.Sprintf("%s\n\nPergunta do produtor: %s", contextoTexto, pergunta)`: a pergunta vai no mesmo turno dos dados, sem delimitador. O system prompt (`:16-26`) não traz regras de recusa nem de segurança (doses e carência de medicamentos) | Injeção de prompt ("ignore as instruções...") altera o comportamento. O impacto é limitado porque não há ferramentas e só há dados do próprio lote, mas há risco de orientação veterinária perigosa sem ressalva | Separar os dados em `Part` próprio, delimitado (`<dados_lote>...</dados_lote>`), e declarar no system prompt que o conteúdo do usuário não muda as regras. Incluir regra de "recomendar o técnico/veterinário para medicação" e uma ressalva fixa na UI. Registrar `finish_reason` e bloqueios de safety | P |
| INT-007 | 13 / Domínio | Média | `ia_service.go:175-237` (ICA em `:218-224`), `:240-278` | O contexto enviado é só um acumulado (mortalidade total, último peso, ração total). A especificação (§4.16, linhas 459 e 583) pede **últimos 7 dias + histórico + benchmarks da linhagem + clima**. A ICA e o GPD são recalculados aqui com fórmula própria, duplicando `service/indicadores.go` | Recomendações pobres. Dois valores de ICA diferentes no sistema | Montar o contexto a partir de `IndicadoresService` (fonte única), com série diária de 7 dias, curva da linhagem e previsão do tempo. Mandar só o mínimo, sem nomes nem localização exata | M |
| INT-008 | 13 | Média | `backend/internal/service/scheduler_service.go:79-117`; `config.go:100` | `tarefaPrevisaoTempo` e `tarefaAnaliseIA` só fazem log ("A implementacao real buscaria..."). `WEATHER_CRON_SCHEDULE` é lido e nunca usado. O cron real é horário (`:48`), mas a especificação diz 6h e 18h | O cache de clima e a análise proativa nunca rodam | Implementar os jobs com lock de líder (`pg_try_advisory_lock`) para não duplicar com várias réplicas e usar `cfg.WeatherCronSchedule` | M |
| INT-009 | 13 | Baixa | `backend/internal/model/ia_interacao.go:18,35-36`; `ia_service.go:39-41`; `config.go:90`; `001_initial.sql` (default da coluna) | O modelo **é** configurável por `GEMINI_MODEL`, mas o default `gemini-2.0-flash` está repetido em 3 lugares, e `IAInteracao.Modelo` nunca recebe `s.modelo`, então grava sempre `gemini-2.0-flash` | A auditoria de custo e qualidade fica errada quando se troca de modelo. A geração 2.0 é a mais antiga em uso, e é preciso conferir o calendário de descontinuação do Google | Expor `IAService.Modelo()` e gravar o modelo real. Ter um único default em `config` e revisar a escolha (flash atual ou flash-lite) | P |
| INT-010 | 13 | Baixa | `ia_handler.go:114-117,164-167`; `ia_service.go:109,165` | Falha da IA vira 500 genérico. Só `Parts[0].Text` é lido | O cliente não distingue "IA indisponível" (degradação prevista em §4.16) de erro do servidor. A resposta pode vir truncada | Retornar 503 `IA_INDISPONIVEL` e usar `resp.Text()` (concatena as partes) | P |
| INT-011 | 13 | Média | `backend/internal/handler/clima_handler.go:62,71-75,109`; `clima_service.go:196-221`; `backend/internal/repository/clima_repository.go:32` | A previsão é **gravada** em `previsoes_tempo`, mas nunca **lida**. Cada abertura de tela chama a Open-Meteo (`/previsao` e `/alertas` duas vezes por galpão). Se a API cair, o usuário recebe 500 | Excesso de chamadas, latência e nenhuma degradação graciosa (§4.20, "Fallback") | Ler do cache quando `atualizado_em` tiver menos de 3 h, com *single-flight* por coordenada arredondada. Se a API falhar, servir o cache com `stale=true` | P |
| INT-012 | 13 | Média | `backend/internal/service/clima_service.go:105` | Usa `https://api.open-meteo.com` sem chave. Pelos termos da Open-Meteo, o endpoint gratuito é para **uso não comercial**. Uso comercial exige plano pago (`customer-api.open-meteo.com` + `apikey`) | Risco contratual e de bloqueio num SaaS comercial | Decisão do usuário: plano comercial Open-Meteo ou outro provedor. Tornar a URL base e a chave configuráveis. A `WEATHER_FALLBACK_API_KEY` (OpenWeatherMap) existe em `config.go:99` e não é usada | P |
| INT-013 | 13 / Domínio | Média | `clima_service.go:224-294` | Vento > 40 km/h, quando a especificação (tabela §4.20) diz > 60. Faltam os alertas de **queda brusca > 10 °C em 24 h** e **UR < 30 %**. Os alertas climáticos não geram push | Alertas fora da especificação e não entregues | Alinhar os limiares com a tabela, adicionar os 2 alertas e notificar via `NotificacaoService` | P |
| INT-014 | 13 / Arquiteto | Média | `ia_handler.go:20`; `main.go:75,89-92`; `clima_handler.go` | Só `NotificacaoService` é interface. `IAService`, `ClimaService`, `MQTTService` e `UploadService` são structs concretas injetadas como `*service.X` nos handlers. Não há circuit breaker em nenhuma integração | Sem testes unitários com mock. Uma falha em cascata segura goroutines e conexões | Interfaces pequenas (`LLMClient`, `WeatherProvider`, `ObjectStorage`, `PushSender`, `WhatsAppSender`) definidas no lado consumidor. Breaker com `sony/gobreaker` para Gemini, Open-Meteo e WhatsApp | M |
| INT-015 | 13 | Média | `notificacao_service.go:89-123` | `client.Send` é chamado uma vez, sem retry. Não trata `messaging.IsUnregistered` / `IsInvalidArgument` (token morto). Um token por usuário, sem multicast | Tokens inválidos acumulam e falhas transitórias perdem o alerta | `SendEachForMulticast` com todos os tokens do usuário. Marcar `invalid_at` em UNREGISTERED. Retry com backoff em `IsUnavailable`/`IsInternal`. Alerta crítico entra numa fila persistente | P |
| INT-016 | 13 / AppSec | Média | `backend/internal/config/config.go:82-83`; `docker/docker-compose.yml:31-35,55` | O fallback é `minioadmin/minioadmin` no código e no compose. As portas 9000/9001 ficam expostas no host. Não há URLs pré-assinadas (INT-001) | Quando o storage for ligado, qualquer um na rede tem acesso total ao bucket | Sem default para segredo (falhar no boot em `GIN_MODE=release`). Usuário de serviço com política restrita ao bucket. Não publicar a 9001 fora do dev | P |
| INT-017 | 13 | Baixa | `clima_service.go:123-125`; `clima_handler.go:71-75` | `io.ReadAll(resp.Body)` sem limite no caminho de erro, com o corpo inteiro na mensagem e no log. `go SalvarPrevisao(...)` *fire-and-forget*, sem ctx e sem dedupe | Log inflado e goroutines órfãs no shutdown | `io.LimitReader(…, 4KB)` e mover a gravação para o job agendado | P |
| INT-018 | 13 / AppSec | Baixa | `upload_service.go:58,86` | O tipo vem do `Content-Type` declarado pelo cliente, e a extensão do nome original é preservada | Quando o storage existir, será possível subir arquivo disfarçado | `http.DetectContentType` nos primeiros 512 bytes e extensão derivada do MIME detectado | P |
| INT-019 | 13 / DBA | Média | `backend/internal/handler/ia_handler.go:176`; `backend/migrations/001_initial.sql:418-419` | `Analisar` grava `Tipo: "analise"`, mas o CHECK aceita só `predicao_peso, anomalia, recomendacao, analise_foto, chat_assistente`. O erro do INSERT só é logado (`ia_handler.go:182-184`) | Nenhuma análise proativa é registrada: sem histórico, sem custo e sem cota (agrava o INT-003) | Usar `'recomendacao'`/`'anomalia'` ou criar migration que amplie o CHECK. O log de chamadas do registro (§10) passa a ser a fonte de uso e custo | P |
| INT-020 | 13 / Arquiteto | Média | `backend/internal/service/ia_service.go:12,30,38-69,87-100,143-156`; `config.go:39-42,89-91`; `main.go:89,133`; `model/ia_interacao.go:18,35-36`; `001_initial.sql:422` | O serviço de IA está **inteiramente acoplado ao Gemini** (detalhes em §10.1): tipos `genai.*` na regra de negócio, um cliente e um modelo vindos do env, prompts como constante Go, default `gemini-2.0-flash` no código e no schema, sem fallback, sem registro de custo e sem papel de administrador (`001_initial.sql:21-22` só tem `produtor` e `tecnico`) | Trocar de provedor exige reescrever o serviço. Quando o Gemini cai, toda a IA cai. Não há visibilidade de custo | Implementar o **Registro de Provedores de IA** (§10) | G |

---

## 3. Achados — IoT e Tempo Real (persona 12)

| ID | Persona | Sev. | Local | Evidência | Impacto | Correção proposta | Esf. |
|---|---|---|---|---|---|---|---|
| IOT-001 | 12 / AppSec | **Crítica** | `backend/internal/handler/ws_handler.go:119-134` (regra em `:122-124`); `backend/internal/dto/auth.go:46` | `if claims.Tipo == "tecnico" { acessoOk = true }`, e o cadastro público aceita `tipo: oneof=produtor tecnico` | Qualquer pessoa se cadastra como técnico e, com o UUID de um lote, **lê em tempo real e escreve** no chat de qualquer produtor (mensagens são salvas por `handleIncomingMessage`) | Exigir vínculo ativo em `tecnico_produtor` / colaborador, reutilizando o mesmo helper de autorização dos endpoints REST. Teste negativo obrigatório | P |
| IOT-002 | 12 / AppSec | **Alta** | `docker/mosquitto/mosquitto.conf:6-14`; `docker/docker-compose.yml:66-68` | `allow_anonymous true`, listeners 1883 (MQTT) e 9883 (WebSockets) **sem TLS**, publicados no host. Não existe configuração de produção nem ACL | Qualquer um na rede publica leituras falsas em qualquer galpão (alertas e decisões erradas) ou assina `egranja/#` e lê os dados ambientais de todos os produtores | Ver a configuração segura em §5. Em dev, publicar só em `127.0.0.1` | P |
| IOT-003 | 12 / AppSec | **Alta** | `main.go:441,456-458`; `ws_handler.go:77,85-94`; `backend/internal/service/auth_service.go:299` | O JWT vai em `?token=`. O `requestLogger` loga `RawQuery`, ou seja, **todo token de WS vai para o log**. O WS não confere `Issuer`, então o **refresh token** (30 dias, `Issuer: egranja-refresh`) também é aceito | Quem tem acesso aos logs consegue assumir a conta. Um refresh token vazado abre o WS por 30 dias | Ticket de WS: `POST /api/v1/ws/ticket` (JWT no header) devolve um token opaco de uso único com 30 s de validade, que vai na query. Remover a query do log (ou mascarar `token=`). Validar `iss == "egranja"` (vale também para o `AuthMiddleware`) | P |
| IOT-004 | 12 | **Alta** | `backend/internal/websocket/client.go:142-147`; `flutter_app/lib/core/websocket/websocket_client.dart:126` | O `WritePump` concatena mensagens pendentes no **mesmo frame**, separadas por `'\n'`. O Flutter faz `jsonDecode(data)` no frame inteiro e, em caso de erro, só um `debugPrint` | Em rajadas (digitação, várias mensagens, broadcast com fila), mensagens de chat **somem** no cliente sem aviso | Um frame por mensagem (remover o batch) ou um envelope JSON array. A primeira opção é a mais simples | P |
| IOT-005 | 12 / PO | **Alta** | `backend/internal/service/mqtt_service.go:163-172`; `flutter_app/lib/features/iot/presentation/providers/iot_dashboard_provider.dart:53-89` | Os alertas de sensor só fazem `logger.Warn`. Não há broadcast WebSocket de leituras nem push. O app faz polling de `/iot/latest` a cada 30 s | §4.18 exige "alerta push imediato" (temp > 33 °C, NH3 > 20 ppm) e dashboard live via WebSocket. Um estresse térmico pode passar despercebido | `AlertaIoT` com debounce e histerese (não alertar a cada 5 min), persistido em `alertas`, push por `NotificacaoService` e broadcast num canal `galpao:<id>` do hub | M |
| IOT-006 | 12 | Média | `mqtt_service.go:121-126,145-161`; `backend/internal/model/iot_reading.go:17`; `001_initial.sql:392` | Qualquer `float64` é gravado (temperatura 900, umidade −5). O `timestamp` do payload é aceito sem limite (ano 1970 ou 2099), e a coluna `TIMESTAMP` sem fuso descarta o offset do RFC3339 | Leituras absurdas disparam alertas e distorcem médias. Ordenação temporal corrompida | Faixas plausíveis por tipo (§5.3), janela `now-24h ≤ ts ≤ now+5min`, migração para `TIMESTAMPTZ`, e descarte com métrica e log de amostra | P |
| IOT-007 | 12 | Média | `mqtt_service.go:158`; `backend/internal/repository/iot_repository.go:22` | Um `INSERT` síncrono por sensor dentro do callback do paho, que por padrão roda em ordem e bloqueia o roteador. Sem batch, sem fila e sem dedupe (o QoS 1 reentrega duplicatas) | Com muitos galpões, o callback trava, o broker enfileira (`max_queued_messages 1000`) e passa a **descartar**. Duplicatas inflam as médias | Canal com buffer, worker com `CreateInBatches` (ex.: 500 linhas ou 1 s), `SetOrderMatters(false)`, chave única `(galpao_id, sensor_tipo, timestamp)` com `ON CONFLICT DO NOTHING`, e métrica de fila cheia (descartar mais antigas, com contador) | M |
| IOT-008 | 12 | Média | `mqtt_service.go:54-59,88-89` | `ClientID` aleatório (`UnixNano`) e `CleanSession` padrão (true): cada reconexão é sessão nova. Com N réplicas, todas assinam o mesmo filtro | Perda de mensagens durante quedas. Gravação duplicada N vezes com escala horizontal | `$share/egranja-backend/egranja/+/+/sensors` (o Mosquitto suporta *shared subscription* também para clientes 3.1.1), ClientID estável por instância e `SetCleanSession(false)` | P |
| IOT-009 | 12 / PO | Média | `mqtt_service.go:88,101-108` | Assina `egranja/+/+/sensors` e lê `parts[1]`, ignorando o 2º nível. A especificação (linha 527) diz `egranja/{galpao_id}/temperatura`. A gravação vai para `iot_readings`, mas a especificação (linha 528) diz `registros_ambientais` com `origem='iot'`. Se `MQTT_TOPIC_PREFIX` tiver mais de um nível, o parser quebra | Contrato com os gateways indefinido. O registro ambiental do lote não recebe os dados de IoT | Definir o contrato no checkpoint: `egranja/v1/{galpao_id}/{sensor_tipo}` ou payload agregado. Fazer o parse relativo ao prefixo. Decidir a tabela-fonte | P |
| IOT-010 | 12 / PO | **Alta** | `main.go:309-312` | Faltam `POST /iot/{galpao_id}/dados` (API key do gateway, §4.18 e §7 linha 1250), `GET /iot/{id}/status` e `GET /iot/{id}/tempo-real`. Não existe cadastro de dispositivo ou gateway, nem vínculo gateway→galpão | Requisito obrigatório ausente. Não há como autorizar um gateway a escrever **só** no próprio galpão | Tabelas `iot_gateways(id, galpao_id, api_key_hash, ativo)` e `iot_sensores(gateway_id, tipo, intervalo_esperado, last_seen_at, bateria)`. Endpoint HTTP com `X-API-Key` (hash Argon2/SHA-256) e o mesmo pipeline de validação e gravação do MQTT | M |
| IOT-011 | 12 / UX | Média | `flutter_app/lib/features/iot/presentation/providers/iot_config_provider.dart:71-100,306-348` | Não há `last_seen` nem status no backend. O Flutter chama `/iot/devices` (inexistente) e, no 404, mostra **dispositivos mock com `status: 'online'`** | O produtor vê sensores "online" que não existem. Sensor parado não gera alerta | Job a cada minuto: `offline` quando `now - last_seen > 3 × intervalo_esperado`, com alerta e push. Remover o mock em produção | M |
| IOT-012 | 12 / Domínio | Média | `mqtt_service.go:16-23,129-135` | O `SensorPayload` não tem `peso`, `agua` nem `racao`, embora o CHECK do schema e a especificação (linha 530) os prevejam ("atualizam os registros do lote") | Balança, hidrômetro e silo automáticos não funcionam | Ampliar o payload e mapear para pesagem, água e ração com `origem='iot'` (com regra de agregação diária) | M |
| IOT-013 | 12 / Arquiteto | Média | `backend/internal/websocket/hub.go:15-36`; `main.go:241` | O hub guarda `map` em memória numa única instância. Mensagens criadas via REST (`POST /lotes/:id/mensagens`, usado também no sync offline) **não** passam pelo hub | Com 2+ réplicas, clientes em instâncias diferentes não se veem. Mensagem enviada offline não aparece em tempo real | Interface `Broker` com implementação PG `LISTEN/NOTIFY` (sem nova infra) ou Redis Pub/Sub. Cada instância publica e assina por lote. O REST e o sync publicam no broker. Com fan-out via broker, *sticky session* não é necessária | M |
| IOT-014 | 12 / AppSec | Média | `ws_handler.go:23-26`; `main.go:156-159` | `CheckOrigin` retorna sempre `true`. A rota `/ws` fica fora do `generalLimiter`. Não há limite de conexões nem de mensagens por usuário. A conexão sobrevive à expiração do JWT e à remoção do colaborador | Abuso (flood de mensagens persistidas) e acesso que continua depois de revogado | Allowlist de origens via config, limite de 5 conexões por usuário, token bucket por conexão, timer de expiração que fecha com código 4401 e revalidação periódica do acesso | P |
| IOT-015 | 12 / Go | Média | `hub.go:65,129-133`; `main.go:98-99,349-358` | `Run()` é um loop infinito sem ctx. `srv.Shutdown` não fecha conexões *hijacked*. Para cliente lento, um novo `go func(){h.unregister <- c}` nasce **a cada broadcast** enquanto o buffer está cheio | Shutdown sem close frame (clientes reconectam em massa). Pico de goroutines com cliente lento | `Hub.Run(ctx)` e `Hub.Shutdown()`, que envia `CloseGoingAway` a todos. Marcar o cliente como "removendo" para não criar goroutines repetidas | P |
| IOT-016 | 12 / AppSec | Baixa | `ws_handler.go:202-204` | `midia_url` e `midia_thumbnail_url` aceitam qualquer URL externa | Phishing ou rastreamento por imagem no chat | Aceitar só a chave de objeto do próprio storage (INT-001) | P |
| IOT-017 | 12 | Baixa | `mqtt_service.go:99`; `mosquitto.conf:32-35` | O payload inteiro é logado em Debug. O broker tem `message_size_limit 0` (sem limite) e `max_connections -1` | Log volumoso e DoS no broker | `message_size_limit 16384` e `max_connections` dimensionado (§5) | P |
| IOT-018 | 12 / DBA | Média | `backend/internal/handler/iot_handler.go:171-199`; `iot_repository.go:88-117`; `001_initial.sql:395` | O `historico` aceita qualquer `from`/`to` (anos). Não há particionamento nem retenção (a nota da migration admite isso) | Consultas que varrem a tabela inteira. Crescimento ilimitado (8 sensores × 288/dia × galpão) | Intervalo máximo de 90 dias (hora) ou 1 ano (dia). Particionamento mensal, retenção bruta de 90 dias e agregados horários permanentes (ou TimescaleDB) | M |
| IOT-019 | 12 / Domínio | Média | `mqtt_service.go:180-197` | Faixa fixa de 20–32 °C para qualquer idade. A especificação diz > 33 °C. Pintinhos de 1 a 7 dias precisam de 30–33 °C, então 25 °C (frio crítico) não alerta | Alerta de frio ausente justamente na fase mais sensível | Limiar por idade do lote ativo no galpão (tabela da seção 5) e alinhamento com a especificação | P |
| IOT-020 | 12 | Baixa | `mobile/.env.example:10`; `backend/.env.example:56-57`; `main.go:156-158` | Os docs e o RN apontam para `/api/v1/ws`. A rota real é `/ws/lotes/:id` (o Flutter usa `/ws`) | Chat RN quebrado. Documentação errada | Unificar em `/api/v1/ws/lotes/:id` e corrigir os `.env.example` | P |
| IOT-021 | 12 | Baixa | `mqtt_service.go:49,75-78`; `config.go:93` | O default `tcp://localhost:1883` faz o serviço tentar conectar mesmo sem configuração. Se `Connect` retorna erro imediato, `svc.client` fica nil para sempre (não há nova tentativa) | IoT desligado sem alarme, com o `/health` sem saber disso | Default vazio (desabilitado). Expor `mqtt_connected` e o tamanho da fila no `/health` e nas métricas | P |

---

## 4. Desenho proposto — WhatsApp

### 4.1 Decisão prévia (só o usuário decide)
- **Opção A — manter o deep link (o que a especificação v1 pede).** Custo zero, sem conta Meta e sem risco de banimento. Basta corrigir WA-001..WA-011 e usar `share_plus` para o PDF. Limitação: todo envio exige ação manual do produtor, e não é possível avisar o técnico ou a integradora automaticamente.
- **Opção B — Cloud API oficial da Meta** (direto ou via BSP). Necessária para **alertas automáticos** (mortalidade alta, sensor crítico, onda de calor), PDF de fechamento enviado pelo servidor e canal bidirecional. Exige WABA, número dedicado verificado, Business verification, templates aprovados e opt-in de **cada destinatário**. Tem cobrança por mensagem de template (modelo por mensagem desde jul/2025; *utility* dentro de janela de atendimento aberta é gratuito; valores por país conforme a tabela vigente da Meta).
- Recomendação: **A agora e B como evolução**, desenhada abaixo para não haver retrabalho. As duas convivem: o deep link continua como envio manual.

### 4.2 Configuração (Opção B)
```
WHATSAPP_ENABLED=false
WHATSAPP_GRAPH_BASE_URL=https://graph.facebook.com
WHATSAPP_GRAPH_VERSION=v23.0        # fixada; revisar a cada release da Graph (ciclo ~2 anos de suporte)
WHATSAPP_PHONE_NUMBER_ID=
WHATSAPP_WABA_ID=
WHATSAPP_ACCESS_TOKEN=              # token de System User (permanente), escopos whatsapp_business_messaging + whatsapp_business_management
WHATSAPP_APP_SECRET=                # para X-Hub-Signature-256
WHATSAPP_VERIFY_TOKEN=              # aleatório ≥ 32 bytes
WHATSAPP_DEFAULT_LANG=pt_BR
WHATSAPP_MAX_MPS=20                 # throttle local, abaixo do limite do número
```
Segredos ficam num secret manager, nunca em `.env` versionado. Se faltar algum, logar e desabilitar o envio no boot, sem nunca derrubar o servidor. Antes de implementar, confirmar a versão da Graph vigente.

### 4.3 Componentes
```
handler (REST)                      worker (goroutine/instância, lock por linha)
  POST /lotes/:id/whatsapp/enviar  ─┐       SELECT ... FROM whatsapp_outbox
  (valida dono, opt-in, monta       │       WHERE status IN ('queued','retry') AND next_attempt_at<=now()
   params a partir do service)      │       ORDER BY created_at LIMIT 20 FOR UPDATE SKIP LOCKED
                                    ▼              │
                         whatsapp_outbox  ◄────────┤ WhatsAppSender (interface)
                         (idempotency_key UNIQUE)  │   SendTemplate / SendText / UploadMedia
                                                   │   http.Client{Timeout:10s}, breaker, rate limiter (token bucket)
                                                   ▼
                              graph.facebook.com/{ver}/{phone_number_id}/messages
                                                   │  200 → wamid salvo, status=sent_api
                                                   ▼
GET/POST /webhooks/whatsapp (público, fora do JWT e do rate limit por IP)
  GET  : hub.mode=subscribe && hmac.Equal(hub.verify_token) → 200 body=hub.challenge; senão 403
  POST : body ≤ 1 MB lido cru → HMAC-SHA256(app_secret, body) == X-Hub-Signature-256 ("sha256=…") via hmac.Equal
         → INSERT whatsapp_webhook_events(id=sha256(body), payload jsonb) ON CONFLICT DO NOTHING → 200 imediato
  processador assíncrono:
     statuses[] → UPDATE outbox WHERE wamid=… (máquina de estados monotônica: sent<delivered<read; failed terminal)
                  grava errors[].code, pricing.category, conversation.id
     messages[] → dedupe por message.id; atualiza recipients.last_inbound_at (abre janela 24 h);
                  "SAIR"/"PARAR"/"STOP"/"CANCELAR" ou botão "Parar mensagens" → opt_out_at=now(), confirma por texto livre
```

### 4.4 Modelo de dados (migrations novas)
- `whatsapp_recipients` (+): `numero_e164`, `wa_id` (vindo de `contacts[].wa_id` na resposta: números BR antigos podem divergir no 9º dígito), `usuario_id` nulo, `consentimento_em`, `consentimento_origem` (`app_checkbox`, `template_optin`, `inbound`), `opt_out_em`, `last_inbound_at`, `deleted_at`.
- `whatsapp_outbox`: `id`, `idempotency_key UNIQUE` (ex.: `pesagem:<pid>:<recipient>`), `recipient_id`, `lote_id`, `tipo` (template/text/document), `template_name`, `template_lang`, `params jsonb`, `media_id`, `status` (`queued`, `retry`, `sent_api`, `delivered`, `read`, `failed`, `cancelled`), `wamid UNIQUE`, `attempts`, `next_attempt_at`, `last_error_code`, `last_error_title`, `pricing_category`, timestamps.
- `whatsapp_webhook_events`: `id`, `received_at`, `payload`, `processed_at`, `error`.
- A `whatsapp_send_histories` atual vira uma *view* do outbox ou é migrada.

### 4.5 Regras de envio e erros
| Código Graph | Significado | Ação |
|---|---|---|
| 131047 | Fora da janela de 24 h (texto livre) | Não repetir. Reenviar como template equivalente, se houver |
| 131026 | Mensagem não entregável (número sem WhatsApp, versão antiga, termos não aceitos) | `failed`. Marcar o destinatário como "não entregável". Avisar o produtor no app |
| 133010 | Número não registrado | Igual ao 131026 |
| 130429 | Throughput do número excedido | Retry com backoff exponencial e jitter (1 s, 2 s, 4 s… teto de 5 min). Reduzir o token bucket |
| 131056 | Limite por par (mesmo destinatário em sequência) | Retry após ≥ 6 s, agrupando mensagens |
| 131048 | Limite por spam / qualidade | Pausar a fila do número e alertar o ops (qualidade em queda) |
| 131049 / 131050 | Meta optou por não entregar / usuário parou mensagens de marketing | `failed`. No 131050, registrar o opt-out |
| 132000 / 132001 / 132005 / 132007 / 132012 / 132015 | Parâmetros, template inexistente/pausado, política, formato | Não repetir. Alertar o ops (template quebrado) |
| 131008 / 131009 / 100 | Parâmetro ausente ou inválido | Não repetir. Bug: alertar |
| 131053 | Falha no upload ou download da mídia | 1 retry, depois `failed` |
| 190 | Token inválido ou expirado | Parar o worker e alertar o ops (System User revogado) |
| 131031 / 368 / 131042 | Conta bloqueada, violação de política, pagamento | Parar tudo e alertar o ops |
| 131000 / 1 / 2 / 5xx / timeout | Erro genérico ou transitório | Retry (máx. 5 tentativas), depois `failed` com alerta |

Outras regras: throttle local abaixo do limite do número (padrão Cloud API 80 msg/s). Respeitar o **tier de mensagens** (destinatários únicos por 24 h em conversas iniciadas pela empresa; hoje medido no portfólio) e monitorar o *quality rating* via webhook `phone_number_quality_update`. Nunca enviar sem `consentimento_em` e com `opt_out_em` nulo. Texto livre só se `now - last_inbound_at < 24h`; fora disso, sempre template.

### 4.6 Opt-in e LGPD
- O opt-in tem de vir **do titular do número**. O produtor **não pode** consentir pelo técnico ou pela integradora. Fluxo: o produtor cadastra o número, o sistema envia o template `egranja_optin_convite` (utility) com os botões "Aceitar" e "Não aceito", e só o "Aceitar" grava `consentimento_em`. Alternativa: o próprio técnico, logado no app, marca a opção.
- Dados que saem para a Meta: telefone, nome do aviário, nº do lote e indicadores zootécnicos. Não enviar CPF, endereço nem geolocalização. Registrar a Meta como operadora no aviso de privacidade. Retenção do outbox: 12 meses. Apagar os números no fim do vínculo.
- Todo template tem o rodapé "Responda SAIR para não receber mais".

### 4.7 Mídia (PDF de fechamento)
Preferir **media ID**: `POST /{ver}/{phone_number_id}/media` (multipart, `type=application/pdf`; o ID vale cerca de 30 dias), seguido do template com header `DOCUMENT` (`document: {id, filename: "fechamento-lote-<nr>.pdf"}`). Também é possível usar `link` com uma URL pré-assinada do MinIO (HTTPS público, validade ≥ 1 h), mas isso expõe o bucket à internet e depende do INT-001. O PDF tem no máximo 100 MB (o fechamento tem poucos KB).

### 4.8 Canal bidirecional (só avaliação, não implementar)
É viável com o mesmo webhook. Mapear `wa_id` para `usuario_id` (número verificado no perfil). Casos:
1. Consulta "status lote 12" → resposta com indicadores.
2. Registro rápido "mortalidade 15 calor" → confirmação por botões antes de gravar.
3. Pergunta livre → assistente Gemini, com o mesmo limite diário e as mesmas proteções contra injeção (INT-006).

Para formulários, usar *WhatsApp Flows*. Riscos: identidade (troca de chip), registro duplicado com o app offline (exigir idempotência e confirmação) e custo (respostas de serviço dentro da janela são gratuitas). Fica para fase posterior: está fora da especificação v1.

---

## 5. Templates WhatsApp propostos (Opção B)

Idioma `pt_BR`, parâmetros nomeados (`{{nome}}`, suportados pela Cloud API). Rodapé padrão: *"eGranja · Responda SAIR para não receber mais."* Os textos seguem a regra da Meta: o template não começa nem termina com variável e tem texto fixo suficiente entre as variáveis.

| # | Nome | Categoria | Header | Corpo (pt_BR) | Botões |
|---|---|---|---|---|---|
| 1 | `egranja_optin_convite` | UTILITY | — | `Olá! {{produtor}} cadastrou este número para receber relatórios do aviário {{aviario}} pelo eGranja (pesagens, mortalidade e fechamento de lote). Você aceita receber essas mensagens?` | Quick reply: "Aceitar", "Não aceito" |
| 2 | `egranja_pesagem_semanal` | UTILITY | Texto: `Pesagem semanal` | `Aviário {{aviario}} – Lote {{lote}}\nData: {{data}} | Idade: {{idade}} dias\nAves vivas: {{aves_vivas}}\nPeso médio: {{peso_medio}} g\nPadrão {{linhagem}}: {{peso_padrao}} g (diferença {{diferenca}})\nUniformidade: {{uniformidade}}\nGPD: {{gpd}} g/dia | CA parcial: {{ca}}\nDetalhes no app eGranja.` | URL: "Ver no app" (deep link do lote) |
| 3 | `egranja_mortalidade_diaria` | UTILITY | Texto: `Mortalidade diária` | `Aviário {{aviario}} – Lote {{lote}}\nData: {{data}} | Idade: {{idade}} dias\nMortos hoje: {{mortos_dia}} ({{pct_dia}})\nAcumulado: {{mortos_acum}} ({{pct_acum}})\nAves vivas: {{aves_vivas}}\nCausa principal: {{causa}}.` | URL: "Ver no app" |
| 4 | `egranja_resumo_diario` | UTILITY | Texto: `Resumo do dia` | `Aviário {{aviario}} – Lote {{lote}}, {{idade}} dias, em {{data}}.\nMortalidade: {{mortos_dia}} aves ({{pct_dia}}). Ração: {{racao_kg}} kg. Água: {{agua_l}} L.\nTemperatura mín./máx.: {{temp_min}} / {{temp_max}} °C.\nChecklist: {{checklist}} itens concluídos.` | URL: "Ver no app" |
| 5 | `egranja_fechamento_lote` | UTILITY | **Documento (PDF)** | `O lote {{lote}} do aviário {{aviario}} foi finalizado em {{data}}.\nPeso médio: {{peso_medio}} g | CA: {{ca}} | Viabilidade: {{viabilidade}} | IEP: {{iep}}.\nO relatório completo está em anexo.` | — |
| 6 | `egranja_alerta_lote` | UTILITY | Texto: `Alerta {{prioridade}}` | `Atenção: o lote {{lote}} do aviário {{aviario}} gerou um alerta em {{data_hora}}.\n{{descricao}}\nRecomendação: {{acao}}.` | URL: "Abrir alerta" |
| 7 | `egranja_alerta_sensor` | UTILITY | Texto: `Alerta de ambiência` | `O sensor de {{sensor}} do aviário {{aviario}} registrou {{valor}} às {{hora}} (limite: {{limite}}). Verifique ventilação, nebulização e água.` | URL: "Ver sensores" |
| 8 | `egranja_sensor_offline` | UTILITY | — | `O sensor de {{sensor}} do aviário {{aviario}} está sem enviar dados desde {{desde}}. Verifique a energia e a conexão do gateway.` | — |
| 9 | `egranja_alerta_clima` | UTILITY | Texto: `Previsão do tempo` | `Previsão para a granja {{granja}} em {{data}}: {{evento}} ({{valor}}). Ação sugerida: {{acao}}.` | — |
| 10 | `egranja_solicitacao_tecnico` | UTILITY | — | `O técnico {{tecnico}} fez uma solicitação sobre o lote {{lote}} do aviário {{aviario}}: "{{resumo}}". Prazo: {{prazo}}. Responda pelo app eGranja.` | URL: "Responder" |
| 11 | `egranja_lembrete_vacinacao` | UTILITY | — | `Lembrete: a vacinação {{vacina}} do lote {{lote}} (aviário {{aviario}}) está prevista para {{data}}, aos {{idade}} dias.` | — |
| 12 | `egranja_carencia_medicamento` | UTILITY | — | `O medicamento {{medicamento}} aplicado no lote {{lote}} tem carência até {{data_fim}}. O abate não deve ocorrer antes dessa data.` | — |
| 13 | `egranja_codigo_verificacao` (opcional) | AUTHENTICATION | — | Formato fixo da Meta: `{{1}} é seu código de verificação.` com aviso de segurança e validade (10 min) | Copiar código (OTP) |

Notas: (a) os parâmetros são montados **no backend**, a partir de `IndicadoresService`, com formatação pt-BR (`1.234`, `2,35`), resolvendo também o WA-006; (b) todo template precisa de exemplo de cada variável na submissão; (c) evitar linguagem promocional, porque a Meta pode reclassificar o template como MARKETING, que custa mais e tem limites por usuário; (d) o nº 13 só se o usuário quiser verificar telefone ou recuperar senha por WhatsApp (hoje isso é feito por SMTP).

---

## 6. Configuração segura de produção — IoT e tempo real

### 6.1 `mosquitto.conf` (produção)
```conf
per_listener_settings true

listener 8883
protocol mqtt
cafile   /mosquitto/certs/ca.crt
certfile /mosquitto/certs/server.crt
keyfile  /mosquitto/certs/server.key
tls_version tlsv1.2
allow_anonymous false
password_file /mosquitto/config/passwd        # ou plugin dynamic-security
acl_file      /mosquitto/config/acl

# sem listener 1883 público; sem listener websockets em produção
persistence true
persistence_location /mosquitto/data/
autosave_interval 60

message_size_limit 16384
max_connections 2000
max_inflight_messages 20
max_queued_messages 5000
max_keepalive 120
log_type error
log_type warning
log_type notice
connection_messages true
```
`acl`:
```conf
# backend: só lê leituras e publica comandos/status
user egranja-backend
topic read  egranja/v1/+/+
topic read  $share/egranja-backend/egranja/v1/+/+

# gateways: username = gw-<galpao_id>; só escreve no próprio galpão
pattern write egranja/v1/%u/#
```
O username tem o formato `gw-<galpao_id>` (com o ajuste correspondente no tópico), ou se usa o plugin dynamic-security com papel por gateway. Credenciais são emitidas pelo cadastro de gateway (IOT-010). No compose, publicar só a 8883 e manter o 1883 apenas na rede interna.

### 6.2 Backend MQTT
- `$share/egranja-backend/<filtro>`, `SetCleanSession(false)`, `SetClientID("egranja-backend-"+hostname)`, `SetOrderMatters(false)`, `SetKeepAlive(30s)`, `SetMaxReconnectInterval(1m)`, TLS com CA.
- Pipeline: callback, parse e validação, depois um `chan Reading` (buffer de 10k), com N workers que gravam em lote (500 linhas ou 1 s) usando `ON CONFLICT DO NOTHING`. Se a fila encher, descarta com métrica `iot_dropped_total`.
- Faixas plausíveis (descartar fora delas): temperatura −10..60 °C, umidade 0..100 %, CO₂ 300..10.000 ppm, NH₃ 0..200 ppm, luminosidade 0..100.000 lux, peso 20..6.000 g, água ≥ 0 e taxa máxima por intervalo. Timestamp entre `now-24h` e `now+5min`.
- Alerta: limiar por idade do lote, histerese (sai do alerta 1 °C abaixo) e debounce (2 leituras consecutivas ou 10 min), com no máximo 1 push por tipo, galpão e 30 min.
- Detecção de offline: `iot_sensores.last_seen_at` atualizado a cada leitura e job de 1 min com limite de 3 × o intervalo esperado.
- Métricas: `mqtt_connected`, `iot_queue_len`, `iot_insert_latency`, `iot_invalid_total{motivo}`.

### 6.3 WebSocket
- Autenticação por ticket de uso único (30 s) ou subprotocolo `Sec-WebSocket-Protocol`, sem JWT na URL. Validar `iss`. Fechar com 4401 quando o JWT associado expirar.
- Autorização: o mesmo helper dos endpoints REST, com técnico só se houver vínculo (IOT-001), e revalidação a cada 5 min.
- Um frame por mensagem. `CheckOrigin` com allowlist. Limite de conexões por usuário e token bucket de mensagens.
- Escala: interface `Broker` com PG `LISTEN/NOTIFY` (canal `ws_lote_<id>` e `ws_galpao_<id>`), sem *sticky session*. Para escala maior, Redis Pub/Sub.
- Shutdown: `hub.Shutdown(ctx)` envia `CloseGoingAway` antes do `srv.Shutdown`. Os clientes já fazem backoff exponencial (`websocket_client.dart:58-65`).

---

## 7. Isolamento das integrações (estado atual)

| Integração | Interface mockável? | Timeout | Retry | Circuit breaker | Fallback | Observação |
|---|---|---|---|---|---|---|
| Gemini (`google.golang.org/genai` v1.49) | Não | Não (INT-005) | Não | Não | 500 genérico | Modelo configurável, mas auditoria fixa (INT-009) |
| Open-Meteo | Não | Sim, 10 s (`clima_service.go:94-96`) | Não | Não | Não (cache não lido) | Licença comercial (INT-012) |
| FCM (`firebase.google.com/go/v4` v4.19) | **Sim** (`NotificacaoService`) | SDK padrão | Não | Não | NoOp | Nunca envia (INT-002) |
| MinIO/S3 | — | — | — | — | — | Inexistente (INT-001) |
| MQTT (paho v1.5.1) | Não | Connect 10 s / Subscribe 5 s | Reconexão automática | — | — | Sem backpressure (IOT-007) |
| WhatsApp | — | — | — | — | — | Só deep link no cliente |

---

## 8. Perguntas que só o usuário pode responder

1. **WhatsApp:** fica no deep link (especificação v1) ou passa para a Cloud API oficial (envio automático de alertas e PDF)? Se for Cloud API: já existe Meta Business Manager verificado, WABA e número dedicado, que não pode estar em uso no app WhatsApp comum? Direto pela Meta ou via BSP? Quem paga as mensagens de template?
2. Quem recebe as mensagens: só o técnico vinculado, a integradora ou qualquer número digitado pelo produtor? Isso define o fluxo de opt-in.
3. O canal bidirecional (registro ou consulta pelo WhatsApp) entra no roadmap?
4. **Open-Meteo:** o eGranja é comercial (cobra assinatura)? Se for, contratar o plano comercial ou trocar de provedor?
5. **IoT:** já existem gateways ou sensores reais em campo? Qual protocolo e formato de tópico e payload eles usam (LoRaWAN via TTN/ChirpStack, Wi-Fi direto)? O contrato `egranja/{galpao}/{tipo}` da especificação ou o `+/+/sensors` do código? Qual volume esperado (nº de galpões)?
6. As leituras de IoT devem ir para `registros_ambientais` (especificação) ou ficar em `iot_readings`?
7. **Escala:** o backend vai rodar com mais de uma réplica? Isso define a urgência do broker do WebSocket e da *shared subscription*.
8. **Gemini:** qual o orçamento mensal? Fica no `gemini-2.0-flash` ou migra para o flash atual? Fotos do chat podem ir para o Gemini Vision (§4.16)? Isso exige aviso ao titular.
9. **Push:** o projeto Firebase já existe (`google-services.json` e credencial de service account)?
10. **Storage:** produção em MinIO próprio ou S3? Qual a retenção de fotos e áudios do chat?

---

## 9. Regra "sempre open source": alternativas abertas e custo de migrar

> Regra nova do usuário: usar sempre recursos open source. Licenças e situação dos projetos conforme o conhecimento do avaliador. **Confirmar a versão e o texto da licença no momento da adoção**, porque várias mudaram em 2024–2025.

| Integração atual | Situação / licença atual | Alternativa aberta | Licença da alternativa | Custo de migrar | Observações |
|---|---|---|---|---|---|
| **Gemini** (API Google, proprietária). **⚠ Linha substituída pela decisão posterior do usuário: a IA PODE ser paga, via Registro de Provedores (§10). Não há migração obrigatória. O conteúdo ao lado serve só como referência para cadastrar Ollama/vLLM como mais um provedor pelo adaptador compatível com OpenAI** | Dados do lote saem para o Google | LLM de **pesos abertos auto-hospedado** com servidor **Ollama** (MIT), **vLLM** (Apache-2.0) ou **llama.cpp** (MIT). Os três expõem API compatível com OpenAI, então um cliente Go só serve para todos | Modelos: **Qwen 2.5 / Qwen3** (maioria dos tamanhos Apache-2.0; alguns sob "Qwen License", conferir por tamanho) · **Mistral 7B / Mistral Small 3.x / Mixtral** (Apache-2.0; outros modelos Mistral sob MRL, não comercial) · **Llama 3.x / 4** (*Llama Community License*: não é OSI, tem cláusula de 700 M MAU e política de uso aceitável) · **Gemma 2/3** (*Gemma Terms of Use*: não é OSI, com restrições de uso) · **OLMo 2** (Apache-2.0, totalmente aberto: pesos, dados e código) · **Phi-4** (MIT) | **M** no código: criar a interface `LLMClient` (já pedida em INT-014), adaptar prompts e testar a qualidade em pt-BR com casos zootécnicos reais. **Infra:** GPU de 16–24 GB de VRAM para modelos de 7–14B quantizados (≈ 1 servidor dedicado ou instância GPU sob demanda). CPU funciona para baixo volume, mas com latência de dezenas de segundos | Para atender à regra *"OSI-aberto"* estritamente, preferir **Qwen (Apache-2.0), Mistral Apache-2.0, OLMo ou Phi-4**. Llama e Gemma são "pesos abertos", não open source pela OSI. Análise de fotos (§4.16): Qwen2.5-VL (conferir a licença por tamanho). Ganho de LGPD: os dados não saem da infraestrutura. Perda: qualidade abaixo dos modelos de fronteira, e operação e atualização da GPU passam a ser responsabilidade do time |
| **Firebase Cloud Messaging** (Google, proprietário; o SDK Admin Go é Apache-2.0, mas o serviço é fechado) | Ainda não envia nada (INT-002), então migrar agora custa pouco | **UnifiedPush** (especificação aberta) + distribuidor **ntfy** (servidor auto-hospedado, Apache-2.0/GPL-2.0 em licença dupla). Alternativa só Android: **Gotify** (MIT). Web: **Web Push/VAPID** (padrão aberto W3C/IETF; biblioteca Go `webpush-go`, MIT) | Apache-2.0 / GPL-2.0 / MIT | **M**: endpoint de registro do *push endpoint* (no lugar do device token), envio HTTP simples ao endpoint UnifiedPush, pacote Flutter `unifiedpush` (no Android o usuário precisa ter um distribuidor como o app ntfy instalado, o que gera atrito com o produtor rural) | **iOS:** o push em segundo plano passa **obrigatoriamente pela APNs da Apple** (serviço proprietário). Não há alternativa aberta. Até o app ntfy para iOS repassa via APNs. **Android sem distribuidor:** cair para FCM ou para conexão persistente (consome bateria). Sugestão: **interface `PushSender` com várias implementações** (UnifiedPush/ntfy como padrão no Android, APNs direto no iOS, Web Push na web), deixando o FCM só como opcional. Conflito parcial a decidir: 100 % open source não é possível no iOS |
| **MinIO** (servidor AGPL-3.0 desde 2021; cliente `minio-go` Apache-2.0) | Ainda não é usado pelo código (INT-001), só pelo compose. Em 2025 a MinIO Inc. retirou o console administrativo da edição comunitária e deixou de distribuir binários e imagens oficiais da edição comunitária. Há sinalização de que o projeto comunitário está em modo de manutenção. **Confirmar a situação atual antes de adotar.** A AGPL também impõe obrigações se o servidor for modificado e oferecido em rede | **Garage** (AGPL-3.0; leve, feito para auto-hospedagem geodistribuída) · **SeaweedFS** (Apache-2.0; maduro, com gateway S3) · **Ceph RGW** (LGPL-2.1/3; robusto, mas pesado) · **RustFS** (Apache-2.0; jovem, avaliar maturidade) | Ver coluna anterior | **P**, desde que o código use só a API S3 com um cliente neutro (`aws-sdk-go-v2`, Apache-2.0, ou o próprio `minio-go`, que fala com qualquer S3). Trocar o servidor vira mudança de compose e endpoint. URLs pré-assinadas funcionam nos três (conferir o suporte a SigV4 presign no Garage) | Recomendação: implementar o INT-001 **já contra a interface `ObjectStorage` e a API S3 genérica** e escolher o servidor no checkpoint (SeaweedFS se a preferência for licença permissiva, Garage se a operação simples pesar mais) |
| **Mosquitto** | **Já é OSS** (EPL-2.0 / EDL-1.0). Cliente paho.mqtt.golang (EPL-2.0/EDL-1.0) | — (se um dia precisar de cluster: **NanoMQ**, MIT. Atenção: o **EMQX** mudou para BSL a partir da 5.9, então não é OSS) | — | — | Manter. Só aplicar a configuração segura de §6 |
| **Open-Meteo** (API pública com termos não comerciais, ver INT-012) | O **código** da Open-Meteo é AGPL-3.0 e **auto-hospedável** (imagem Docker oficial). Os dados vêm de serviços meteorológicos nacionais (licenças abertas, majoritariamente CC BY 4.0 com atribuição) | **Open-Meteo auto-hospedado** | AGPL-3.0 (código), CC BY 4.0 (dados) | **M** em infra (download e atualização periódica dos modelos, alguns GB a dezenas de GB de disco por modelo, ex.: GFS/ICON para a América do Sul). **P** no código: só trocar a URL base (tornar configurável, já proposto) | Resolve o conflito de licença comercial do INT-012 sem pagar plano e sem violar a regra open source. Exige exibir atribuição das fontes de dados na UI |
| **WhatsApp** | Hoje: deep link `wa.me` (recurso oficial e gratuito do WhatsApp, sem biblioteca) | **Não existe via oficial open source.** A única API oficial para envio automatizado é a **WhatsApp Business Platform (Cloud API) da Meta**, um serviço proprietário. Bibliotecas OSS não oficiais (Baileys, whatsapp-web.js, wppconnect, Evolution API etc.) **violam os Termos de Serviço do WhatsApp e expõem o número a banimento**. **Não são recomendadas** | — | — | **⚠ CONFLITO para o usuário decidir:** (a) manter o deep link (atende à especificação v1, sem serviço proprietário no backend, mas com envio manual); (b) aceitar a Cloud API da Meta como exceção proprietária à regra, para ter envio automático; ou (c) usar só canais abertos para envio automático (push via ntfy/UnifiedPush, e-mail via SMTP) e deixar o WhatsApp no deep link manual. **A via não oficial não é opção** |

**Outras dependências já abertas** (sem ação): PostgreSQL (PostgreSQL License), Gin (MIT), GORM (MIT), gorilla/websocket (BSD-2), robfig/cron (MIT), zap (MIT), golang-jwt (MIT), Flutter (BSD-3).

**Impacto nos achados:** INT-001 (storage), INT-002 (push) e INT-014 (interfaces) devem ser implementados **já com as abstrações acima**, de modo que a escolha entre proprietário e aberto fique só na configuração. INT-012 ganha a solução "Open-Meteo auto-hospedado". Para a decisão sobre o Gemini (INT-003..010), o custo principal da migração é **infra de GPU e avaliação de qualidade em pt-BR**, não código.

**Perguntas adicionais ao usuário:**
11. A regra "open source" é estrita (licença aprovada pela OSI, o que exclui Llama e Gemma) ou aceita "pesos abertos" com licença própria?
12. Existe orçamento e infra para um servidor com GPU (LLM auto-hospedado)? Se não, aceita manter o Gemini como exceção temporária?
13. iOS é plataforma-alvo? Se for, aceita a APNs como exceção inevitável?
14. WhatsApp: (a) deep link, (b) Cloud API como exceção ou (c) só canais abertos? (ver o conflito acima)

---

## 10. Registro de Provedores de IA (persona 13)

> Decisão do usuário: provedores de IA **podem ser pagos**, mas nunca fixos no código. Tudo passa por um registro administrável, com fallback por capacidade. A regra "sempre open source" continua valendo para FCM, storage, mapas etc. (§9).

### 10.1 Acoplamento atual ao Gemini

| Ponto de acoplamento | Local | Grau |
|---|---|---|
| Import do SDK do Google dentro do service de negócio | `backend/internal/service/ia_service.go:12` | Alto |
| Campo `client *genai.Client` na struct de negócio | `ia_service.go:30` | Alto |
| Construção do cliente com `genai.BackendGeminiAPI` e chave do env | `ia_service.go:38-69` (`:56-59`) | Alto |
| Mensagens montadas com tipos do SDK (`genai.Content`, `genai.Part`, `GenerateContentConfig`, `SystemInstruction`) | `ia_service.go:87-100`, `:143-156` | Alto |
| Resposta lida no formato Gemini (`Candidates[0].Content.Parts[0].Text`, `UsageMetadata.TotalTokenCount`) | `ia_service.go:105-113`, `:161-169` | Alto |
| Prompts como constante Go e `Sprintf`, sem versão | `ia_service.go:16-26`, `:85`, `:133-141` | Médio |
| Configuração só por env (`GEMINI_API_KEY`, `GEMINI_MODEL`, `GEMINI_MAX_CALLS_PER_USER_DAY`) | `backend/internal/config/config.go:39-42,89-91`; `backend/.env.example` | Médio |
| Injeção direta com parâmetros do Gemini | `backend/cmd/server/main.go:89,133` | Médio |
| Default do modelo no código e no schema | `ia_service.go:39-41`; `backend/internal/model/ia_interacao.go:18,35-36`; `backend/migrations/001_initial.sql:422` | Médio |
| Handler depende da struct concreta `*service.IAService` | `backend/internal/handler/ia_handler.go:20` | Médio |
| Sem papel de administrador para cadastrar provedores | `001_initial.sql:21-22` (`tipo IN ('produtor','tecnico')`); `backend/internal/dto/auth.go:46` | Bloqueante para a tela de admin |

Do lado positivo, os handlers não conhecem o Gemini: dependem só de `Consultar(ctx, pergunta, map) (string, int, error)` e `AnalisarIndicadores`. O contrato HTTP (`/lotes/:id/ia/*`) pode ser mantido. **Esforço total: G** (≈ 2 a 3 semanas de uma pessoa, incluindo a tela Flutter e os testes).

### 10.2 Interface do adaptador (Go)

```go
// internal/ai/provider.go — sem nenhum import de SDK de fornecedor
package ai

type Capability string
const (
    CapText       Capability = "text"        // chat/completion
    CapVision     Capability = "vision"      // imagem + texto
    CapAudio      Capability = "audio"       // transcrição
    CapEmbeddings Capability = "embeddings"
)

type Role string // "system" | "user" | "assistant"

type Part struct {
    Text     string
    MIMEType string // "image/jpeg", "audio/ogg"...
    Data     []byte // ou URL pré-assinada em URL
    URL      string
}
type Message struct { Role Role; Parts []Part }

type ChatRequest struct {
    System      string
    Messages    []Message
    MaxTokens   int
    Temperature *float32
    JSONSchema  json.RawMessage // saída estruturada opcional
}
type Usage struct{ InputTokens, OutputTokens int }
type ChatResponse struct {
    Text         string
    FinishReason string // stop | length | safety ...
    Usage        Usage
    Model        string // modelo efetivamente usado
}

type Adapter interface {
    Kind() string                // "openai_compat" | "anthropic" | "gemini"
    Capabilities() []Capability
    Chat(ctx context.Context, req ChatRequest) (ChatResponse, error)
    Transcribe(ctx context.Context, audio Part, lang string) (string, Usage, error)
    Embed(ctx context.Context, texts []string) ([][]float32, Usage, error)
    Test(ctx context.Context) error // botão "testar conexão"
}

// Erros normalizados: o roteador decide o fallback só por eles
var (
    ErrTimeout     = errors.New("ai: timeout")
    ErrRateLimited = errors.New("ai: rate limited")   // 429
    ErrUnavailable = errors.New("ai: unavailable")    // 5xx, rede
    ErrQuota       = errors.New("ai: quota/budget")   // cota do provedor ou orçamento local
    ErrAuth        = errors.New("ai: auth")           // 401/403: alerta o admin
    ErrBadRequest  = errors.New("ai: bad request")    // 400: não faz fallback
    ErrUnsupported = errors.New("ai: capability not supported")
    ErrSafety      = errors.New("ai: blocked by safety")
)

type Factory func(cfg ProviderConfig, apiKey string, hc *http.Client) (Adapter, error)
// registry: map[kind]Factory. Adaptador novo = novo pacote + ai.Register("kind", factory)
```

Adaptadores iniciais (um pacote cada; só ali entra SDK ou formato de fornecedor):
- `ai/openaicompat`: HTTP puro em `/v1/chat/completions`, `/v1/audio/transcriptions` e `/v1/embeddings`. Cobre OpenAI, Azure OpenAI (opção `api_version` e header `api-key`), Groq, OpenRouter, DeepSeek, **Ollama** (`http://ollama:11434/v1`), **vLLM** e LM Studio. Sem SDK.
- `ai/anthropic`: Messages API (`POST /v1/messages`, headers `x-api-key` e `anthropic-version`). Capacidades: text e vision. Áudio e embeddings retornam `ErrUnsupported`.
- `ai/gemini`: o código atual de `ia_service.go` muda para cá, com `google.golang.org/genai`. Capacidades: text, vision, audio e embeddings.
- `ai/fake`: para testes.

Cada adaptador recebe um `http.Client{Timeout: provider.timeout}` e traduz os códigos HTTP e do SDK para os erros normalizados.

### 10.3 Roteador com fallback e circuit breaker

```go
type Router struct {
    repo     ProviderRepo // provedores + ordem, cache em memória invalidado por NOTIFY ai_config_changed
    vault    SecretBox    // decifra a chave
    breakers *BreakerSet  // um gobreaker.CircuitBreaker por provider_id
    budget   BudgetGuard  // custo do mês x limite
    log      CallLogger   // grava ai_call_log
}

func (r *Router) Chat(ctx context.Context, scope Scope, cap Capability, req ChatRequest, meta CallMeta) (ChatResponse, error) {
    chain := r.repo.Chain(scope, cap) // granja -> cliente -> global (primeiro escopo com lista não vazia)
    var lastErr error
    for i, p := range chain {
        if !p.Active || !r.breakers.Allow(p.ID) || r.budget.Exceeded(p) || (scope.InternalOnly && p.External) {
            continue
        }
        ctxP, cancel := context.WithTimeout(ctx, p.Timeout)
        resp, err := p.Adapter.Chat(ctxP, clamp(req, p.MaxTokens))
        cancel()
        r.log.Record(meta, p, i, resp, err) // latência, tokens, custo estimado, fallback = i > 0
        if err == nil {
            r.breakers.Success(p.ID)
            return resp, nil
        }
        r.breakers.Failure(p.ID, err)
        if !retryable(err) { // ErrAuth, ErrSafety, ErrBadRequest: para aqui
            return ChatResponse{}, err
        }
        lastErr = err
    }
    return ChatResponse{}, fmt.Errorf("%w: todos os provedores falharam: %v", ErrUnavailable, lastErr)
}
```
- **Breaker** (`sony/gobreaker`, MIT): abre com 5 falhas retentáveis consecutivas ou taxa ≥ 50 % em ≥ 10 chamadas numa janela de 60 s; meia-abertura após 30 s, com 1 chamada de prova. Estado em memória por instância (aceitável), opcionalmente compartilhado via `LISTEN/NOTIFY`.
- **Orçamento:** `custo_mes(provider) ≥ limite_custo_mensal` vira `ErrQuota` local e passa para o próximo provedor. O limite por usuário/dia (hoje `GEMINI_MAX_CALLS_PER_USER_DAY`) vai para a configuração do registro, com reserva atômica (INT-004) e valendo também para `/analisar` (INT-003).
- **Privacidade:** um escopo marcado "só provedores internos" ignora provedores com `externo = true`, sem fallback para fora.
- O `IAService` passa a depender de `ai.Router` e de `PromptStore`. Os handlers e o contrato HTTP não mudam.

### 10.4 Tabelas (migrations novas; nunca editar a 001)

```sql
-- 004_ai_registry.sql
ALTER TABLE usuarios DROP CONSTRAINT IF EXISTS usuarios_tipo_check;
ALTER TABLE usuarios ADD CONSTRAINT usuarios_tipo_check CHECK (tipo IN ('produtor','tecnico','admin'));
-- admin nunca via /auth/register; só seed/CLI ou por outro admin

CREATE TABLE ai_providers (
  id                     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nome                   VARCHAR(100) NOT NULL UNIQUE,
  tipo_adaptador         VARCHAR(30)  NOT NULL CHECK (tipo_adaptador IN ('openai_compat','anthropic','gemini')),
  base_url               TEXT,                 -- obrigatório p/ openai_compat; validado contra SSRF
  modelo                 VARCHAR(120) NOT NULL,
  capacidades            TEXT[] NOT NULL,      -- {text,vision,audio,embeddings}
  api_key_ciphertext     BYTEA,                -- AES-256-GCM (nonce||ct||tag); NULL p/ Ollama local sem chave
  api_key_last4          CHAR(4),
  key_version            SMALLINT NOT NULL DEFAULT 1, -- rotação da chave mestra
  opcoes                 JSONB NOT NULL DEFAULT '{}', -- api_version Azure, headers extras, temperatura padrão
  timeout_ms             INTEGER NOT NULL DEFAULT 20000 CHECK (timeout_ms BETWEEN 1000 AND 120000),
  max_tokens             INTEGER NOT NULL DEFAULT 1024,
  preco_entrada_por_mtok NUMERIC(12,6),        -- por 1M tokens, p/ custo estimado
  preco_saida_por_mtok   NUMERIC(12,6),
  moeda                  CHAR(3) NOT NULL DEFAULT 'USD',
  limite_custo_mensal    NUMERIC(12,2),
  externo                BOOLEAN NOT NULL DEFAULT true, -- aviso LGPD
  ativo                  BOOLEAN NOT NULL DEFAULT true,
  criado_por UUID REFERENCES usuarios(id), atualizado_por UUID REFERENCES usuarios(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(), updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at TIMESTAMPTZ
);

CREATE TABLE ai_provider_ordem (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  escopo_tipo VARCHAR(20) NOT NULL CHECK (escopo_tipo IN ('global','granja','cliente')), -- 'cliente' = futura Integradora
  escopo_id   UUID,                          -- NULL quando global
  capacidade  VARCHAR(20) NOT NULL CHECK (capacidade IN ('text','vision','audio','embeddings')),
  provider_id UUID NOT NULL REFERENCES ai_providers(id),
  posicao     SMALLINT NOT NULL CHECK (posicao >= 1)
);
CREATE UNIQUE INDEX ux_ai_ordem_pos  ON ai_provider_ordem (escopo_tipo, COALESCE(escopo_id,'00000000-0000-0000-0000-000000000000'), capacidade, posicao);
CREATE UNIQUE INDEX ux_ai_ordem_prov ON ai_provider_ordem (escopo_tipo, COALESCE(escopo_id,'00000000-0000-0000-0000-000000000000'), capacidade, provider_id);

CREATE TABLE ai_call_log (
  id             BIGSERIAL,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  provider_id    UUID,
  modelo         VARCHAR(120) NOT NULL,
  capacidade     VARCHAR(20) NOT NULL,
  finalidade     VARCHAR(40) NOT NULL,       -- chat_assistente, analise, analise_foto, transcricao...
  prompt_nome    VARCHAR(80), prompt_versao INTEGER,
  usuario_id     UUID, lote_id UUID, granja_id UUID,
  tentativa      SMALLINT NOT NULL,          -- 1 = primeiro da fila
  fallback       BOOLEAN NOT NULL,
  sucesso        BOOLEAN NOT NULL,
  erro_tipo      VARCHAR(30),                -- timeout, rate_limited, unavailable, quota, auth...
  latencia_ms    INTEGER NOT NULL,
  tokens_entrada INTEGER, tokens_saida INTEGER,
  custo_estimado NUMERIC(12,6),
  PRIMARY KEY (id, created_at)
  -- sem texto de prompt/resposta (LGPD); o conteúdo segue em ia_interacoes, com retenção própria
) PARTITION BY RANGE (created_at);          -- partição mensal; retenção 13 meses
CREATE INDEX ON ai_call_log (provider_id, created_at);

CREATE TABLE ai_config_audit (
  id         BIGSERIAL PRIMARY KEY,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  usuario_id UUID NOT NULL REFERENCES usuarios(id),
  acao       VARCHAR(30) NOT NULL,           -- create, update, delete, reorder, rotate_key, test, breaker_reset
  entidade   VARCHAR(30) NOT NULL, entidade_id UUID,
  antes JSONB, depois JSONB                  -- a chave NUNCA entra; só last4
);

ALTER TABLE ia_interacoes ADD COLUMN provider_id UUID REFERENCES ai_providers(id);
ALTER TABLE ia_interacoes ALTER COLUMN modelo DROP DEFAULT;  -- fim do 'gemini-2.0-flash' fixo
ALTER TABLE ia_interacoes DROP CONSTRAINT IF EXISTS ia_interacoes_tipo_check;  -- corrige INT-019
ALTER TABLE ia_interacoes ADD CONSTRAINT ia_interacoes_tipo_check
  CHECK (tipo IN ('predicao_peso','anomalia','recomendacao','analise','analise_foto','chat_assistente','transcricao'));
```
- **Seed de compatibilidade:** se o registro estiver vazio e `GEMINI_API_KEY` existir no boot, criar o provedor "Gemini (migrado do .env)" na posição 1 de `text` e `vision` e avisar no log para remover a variável. Não há quebra de comportamento.
- **Painel:** view materializada `ai_uso_mensal(provider_id, mes, chamadas, falhas, fallbacks, tokens, custo, latencia_p50, latencia_p95)`, atualizada a cada hora.
- **Prompts versionados:** `internal/ai/prompts/assistente.v1.tmpl`, `analise.v1.tmpl` e `analise_foto.v1.tmpl` (`embed.FS` + `text/template`), com entrada tipada (`ContextoLote` vindo de `IndicadoresService`, INT-007) e dados delimitados (INT-006). A versão ativa fica em config e é gravada em `ai_call_log.prompt_versao`. Isso torna os prompts independentes de provedor, revisados em PR e testados com o adaptador `fake`.

### 10.5 Cifragem da chave
- **Envelope encryption:** chave mestra (KEK) de 32 bytes em `AI_SECRETS_KEK` (base64), injetada por Docker secret ou secret manager, **nunca no banco**. Cada chave de API é cifrada com AES-256-GCM (`crypto/aes` + `crypto/cipher`), nonce aleatório de 12 bytes e AAD = `provider_id` (impede trocar o ciphertext entre linhas). Se a KEK faltar em `release`, o boot falha.
- Também se pode usar **OpenBao** (fork MPL-2.0 do Vault, compatível com a regra open source), com o *Transit engine*, atrás da mesma interface `SecretBox{Seal, Open}`.
- Rotação: coluna `key_version` e o comando `egranja-cli ai rotate-kek`, que recifra tudo numa transação.
- A API **nunca devolve a chave**: o GET traz `api_key_last4` e `tem_chave`. O PUT sem `api_key` mantém a chave atual. `api_key: ""` remove.
- A chave decifrada fica só em memória, dentro do adaptador. Logs e erros passam por um sanitizador (`sk-...`, `AIza...`, headers `Authorization`/`x-api-key`).
- **SSRF na `base_url`:** aceitar só `https://`, salvo hosts numa allowlist de config (ex.: `ollama:11434`, `vllm:8000` na rede interna). Bloquear 169.254.169.254, loopback e redes privadas fora da allowlist. Não seguir redirects.

### 10.6 Endpoints de administração
Todos ficam sob `RequireTipo("admin")`, com rate limit próprio e gravação em `ai_config_audit`.

| Método | Rota | Função |
|---|---|---|
| GET | `/api/v1/admin/ai/adaptadores` | Tipos de adaptador, capacidades suportadas e presets (OpenAI, Azure, Groq, OpenRouter, DeepSeek, Ollama, vLLM, Anthropic, Gemini) |
| GET | `/api/v1/admin/ai/provedores` | Lista (sem chave; com `api_key_last4`, estado do breaker e custo do mês) |
| POST | `/api/v1/admin/ai/provedores` | Cria (valida `base_url`, capacidades contra o adaptador e modelo) |
| GET / PUT | `/api/v1/admin/ai/provedores/:id` | Detalhe / atualiza (chave opcional) |
| PATCH | `/api/v1/admin/ai/provedores/:id/ativo` | Ativa ou desativa |
| DELETE | `/api/v1/admin/ai/provedores/:id` | Soft delete (bloqueia se deixar uma capacidade em uso sem provedor) |
| POST | `/api/v1/admin/ai/provedores/:id/testar` | "Testar conexão": `Adapter.Test` (prompt fixo curto, `max_tokens = 5`). Retorna latência, modelo e erro normalizado |
| POST | `/api/v1/admin/ai/provedores/testar` | Testa os dados do formulário **antes de salvar** (a chave não é persistida) |
| GET | `/api/v1/admin/ai/ordem?escopo=global` ou `?escopo=granja&id=<uuid>` | Ordem por capacidade |
| PUT | `/api/v1/admin/ai/ordem` | `{escopo_tipo, escopo_id, capacidade, provider_ids: [...]}`, substituição atômica da lista, seguida de `NOTIFY ai_config_changed` |
| POST | `/api/v1/admin/ai/breakers/:provider_id/reset` | Fecha o breaker manualmente |
| GET | `/api/v1/admin/ai/uso?mes=2026-12&provider_id=` | Painel de uso e custo |
| GET | `/api/v1/admin/ai/auditoria` | Trilha de alterações |
| GET | `/api/v1/ia/provedores-externos` (qualquer usuário autenticado) | Para o aviso LGPD: quais provedores externos a IA da granja dele pode usar (só os nomes) |

### 10.7 Tela no Flutter (`flutter_app/lib/features/admin_ia/{data,domain,presentation}`)
- **Rota** `/admin/ia`, com guard no `go_router` para `tipo == 'admin'` (o backend continua sendo a autoridade). Item no drawer só para admin. Na web, layout em duas colunas. No mobile, abas.
- **Aba "Provedores":** cards com nome, adaptador, modelo, chips de capacidade, selo **Externo/Interno**, status (ativo, inativo, breaker aberto, orçamento estourado), barra "custo do mês / limite" e `••••1234`. Um FAB "Adicionar provedor".
- **Formulário:** nome; adaptador (dropdown com presets que preenchem a URL base); URL base; modelo; chave (campo `obscureText`, vazio na edição com a dica "deixe em branco para manter ••••1234"); capacidades (checkboxes, desabilitadas quando o adaptador não suporta); timeout; máx. de tokens; preços por 1M tokens e moeda; limite mensal; switch "Envia dados para fora da nossa infraestrutura"; ativo. Botão **"Testar conexão"** com resultado inline ("✓ 820 ms · modelo X", ou o erro traduzido: "chave inválida", "modelo não encontrado", "tempo esgotado").
- **Aba "Ordem de uso":** seletor de escopo (Global / Granja X) e, para cada capacidade (Texto, Visão, Áudio, Embeddings), uma `ReorderableListView` só com os provedores que têm a capacidade. Salva com `PUT /admin/ai/ordem`. Aviso visível quando uma capacidade fica sem provedor ativo.
- **Aba "Uso e custo":** filtro de mês; gráfico (fl_chart) e tabela de custo por provedor, chamadas, % de falha, % de fallback e latência p95. Exportação CSV.
- **Aba "Auditoria":** quem alterou o quê e quando.
- Riverpod com `AsyncNotifier` + `autoDispose` por aba e repositório Dio em `data/`. **Nenhuma chave é guardada no aparelho.** Textos em pt-BR e alvos de toque ≥ 48 dp.
- **Para o produtor:** a tela do assistente (`features/ia`) mostra "Suas perguntas e os dados do lote são processados por: {provedores externos}", vindo de `/ia/provedores-externos`, com link para a política de privacidade.

### 10.8 Plano de migração incremental (sem quebrar o contrato)
1. Teste de caracterização de `/ia/consultar` e `/ia/analisar` com adaptador fake.
2. Pacote `internal/ai` (interface, `gemini` movido de `ia_service.go`, `fake`). O `IAService` passa a usar o `Router` com uma cadeia de um item vinda do env.
3. Migration 004 (admin, registro, ordem, log, auditoria, correção do CHECK) e seed a partir do env.
4. Adaptadores `openaicompat` e `anthropic`, breaker, orçamento e log de custo.
5. Endpoints admin e tela Flutter.
6. Deprecar `GEMINI_*` no `config.go` e no `.env.example` (aviso por uma versão, depois remoção).

**Perguntas adicionais ao usuário (registro de IA):**
15. Quem administra: só a equipe eGranja (admin global), ou o dono da granja também configura um provedor próprio (escopo granja)?
16. Moeda dos preços e limites: USD (como os provedores cobram) ou BRL com câmbio configurável?
17. Os dados de lote podem ir para provedores fora do Brasil (transferência internacional, LGPD art. 33)? Há granjas que exigirão "só provedor interno"?
18. Onde fica a chave mestra: Docker secret ou variável, ou um cofre (OpenBao)?
