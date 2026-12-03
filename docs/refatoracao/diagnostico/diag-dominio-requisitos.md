# Diagnóstico — Domínio (Zootecnista) e Requisitos (PO)

Projeto: eGranja · Fase 1 (somente leitura) · Personas 3 (Especialista de Domínio — Zootecnista) e 4 (Product Owner / Analista de Requisitos)
Referência: `especificacao` §4 (requisitos), §5 (cálculos), §7.3 (endpoints), §8 (critérios de aceite).
Clientes avaliados em profundidade: backend Go e flutter_app. `web/` e `mobile/` aparecem só quando calculam ou exibem algo que afeta o domínio.
Nada foi executado: Go não está instalado e o Docker não está rodando. Os valores esperados foram calculados à mão (conferidos com `node -e`).

---

## 1. Resumo

- Todos os índices zootécnicos são calculados **só no backend**, em `backend/internal/service/indicadores.go:30-176`. O Flutter apenas exibe o que recebe (`flutter_app/lib/features/lote_detail/domain/entities/indicadores.dart:115-150`). Não há fórmula duplicada no Flutter, no `web/` ou no `mobile/`. Existe uma duplicata no backend, em `backend/internal/service/ia_service.go:209-228`, com os mesmos defeitos.
- **Defeito estrutural principal:** GPD, desvio vs. padrão e ICA misturam a **idade de hoje** e o **consumo acumulado até hoje** com o **peso da última pesagem**, que pode ter vários dias. Com a pesagem semanal que a própria especificação prevê, o IEP sai muito subestimado e o alerta de peso dispara sem motivo. Exemplo: o IEP cai de 430,7 para 290,3 (Caso C).
- O fechamento do lote ignora aves entregues, peso entregue e sobra de ração. O CA e o IEP "finais" (base da remuneração por IEP) saem da última pesagem e das aves vivas teóricas.
- O formulário de mortalidade do Flutter oferece 9 causas. **Apenas 3 passam na validação do backend.** As outras 6 recebem 422 e o registro é perdido.
- Uniformidade e CV não existem em nenhuma camada. O modelo de pesagem por amostras agregadas, que a própria especificação define, nem permite calculá-los.
- Push nunca é enviado (o FCM está ligado mas sem fonte de token). O cron de clima, IA e checklist é stub. O modo offline do Flutter mostra "Salvo localmente" sem persistir nada.

---

## 2. Tabela fórmula × local × status

Legenda: **OK** = correto e igual à especificação · **DIV** = divergente · **AUS** = ausente · **PARC** = parcial.

| # | Índice (spec §5.1) | Fórmula da especificação | Local no código | Status | Observação |
|---|---|---|---|---|---|
| F1 | Dias de vida | hoje − alojamento | `backend/internal/model/lote.go:62-68` | DIV (leve) | `int(time.Now().Sub(DataAlojamento).Hours()/24)`. `DataAlojamento` é `date` (00:00 UTC) e `time.Now()` depende do fuso do servidor, então o dia vira às 21h BRT se o servidor estiver em UTC. Depois de finalizado usa `DataFinalizacao` (correto). O dia do alojamento é o dia 0 (coerente com as tabelas). |
| F2 | Aves vivas | Qtd original − Σ mortalidade | `indicadores.go:48`; `lote_handler.go:377-383` | OK | Sem trava para Σ mortes > alojadas (resultado negativo, ver DOM-016). |
| F3 | Mortalidade % | Mortas / Alojadas × 100 | `indicadores.go:51-53` | OK | Arredonda para 2 casas. Proteção contra divisão por zero presente. |
| F4 | Viabilidade | (Alojadas − Mortas)/Alojadas × 100 | `indicadores.go:56` | OK | `100 − mortalidadePct`, depois do arredondamento (erro máximo de 0,005 p.p.). Não usa aves entregues no fechamento (DOM-005). |
| F5 | GPD | (PM − PI) / Idade | `indicadores.go:79-82` | **DIV** | Idade = dias de vida **hoje**, não a idade na data da pesagem (DOM-001). |
| F6 | Peso padrão e desvio % | benchmark da linhagem na idade | `indicadores.go:67-76`; `benchmark/data.go:57-100` | **DIV** | Usa a idade de hoje contra um peso antigo (DOM-002). Interpolação linear semanal (DOM-008). Curva "Misto" para qualquer sexo (DOM-007). |
| F7 | CA / ICA | Consumo total ração (kg) / **Peso total produzido** (kg) | `indicadores.go:125-137` | **DIV** | Usa **ganho** `(PM − PI) × vivas` em vez do peso vivo total (DOM-004). Consumo até hoje ÷ peso da última pesagem (DOM-003). |
| F8 | EA / IEA | 1 / CA | `indicadores.go:132-135` | OK (herda F7) | Calculado mas não exibido no Flutter (REQ-023). |
| F9 | IEP | (GPD(g) × Viab%) / (CA × 10) | `indicadores.go:141-148` | DIV (herda F5 e F7) | A fórmula em si confere com a especificação. Valores errados por causa de F5 e F7. A fórmula da especificação difere ~1,5% do EPEF clássico (DOM-019). |
| F10 | Classificação IEP | <260 Ruim; 260–350 Regular; 350–400 Bom; >400 Excelente | `indicadores.go:203-214`; `flutter_app/lib/core/theme/indicator_colors.dart:22-35` | DIV (limite) | Com 400 exato: backend "Bom", Flutter "Excelente" (DOM-020). |
| F11 | Uniformidade | Aves em ±10% do PM / pesadas × 100 | — | **AUS** | Não há peso individual (DOM-012). |
| F12 | CV | DP / PM × 100 | — | **AUS** | Idem. |
| F13 | Consumo/ave (kg) | Consumo líquido / Aves vivas | `indicadores.go:118-121` | PARC | Usa Σ `feed_consumptions`, não "líquido" (recebido − sobra). A sobra nunca é registrada (DOM-005). |
| F14 | Saldo de ração | Recebido − Consumido | `indicadores.go:105-106`; `feed_repository.go:81-101` | OK | `origem='sobra_final'` somaria como recebimento, mas nunca é criada. |
| F15 | Dias de estoque | (não definida na spec) | `indicadores.go:108-115`; `alerta_service.go:361-367` | DIV (domínio) | Consumo médio da vida inteira, em vez do consumo recente (DOM-009). |
| F16 | Relação água/ração | Água (L)/Ração (kg) — diária (§4.5 "do dia", §4.10) | `indicadores.go:158-167`; `water_repository.go:75-97` | **DIV** | Usa totais acumulados do lote (DOM-010). |
| F17 | Consumo água/ave/dia (mL) | §4.5 | — | **AUS** | DOM-021. |
| F18 | Densidade (aves/m²) | aves / (comprimento × largura) | `backend/internal/model/galpao.go:54-62` | PARC | Função existe mas nunca é chamada nem exposta (DOM-021). |
| F19 | Projeção de peso | PM + GPD × dias restantes | `indicadores.go:179-200` | PARC | Herda o GPD errado (F5). Projeta a partir do peso antigo somando só os dias de hoje até o abate. Não é exibida no Flutter (REQ-003). |
| F20 | Peso médio da pesagem | Peso total / qtd | `backend/internal/model/pesagem.go:38-42`; `pesagem_item.go:31-33`; `nova_pesagem_screen.dart:45-56` | DIV (unidade) | A especificação usa kg (máscara 0,000). O Flutter envia **gramas**, o RN converte kg→g (`mobile/src/screens/pesagem/NovaPesagemScreen.tsx:172`) e o web exibe como **kg** (`web/src/pages/LoteDetalhe.tsx:170,221`). Contrato sem unidade explícita (DOM-018). |
| F21 | Curvas Cobb500/Ross308 | Tabelas §5.2/§5.3 (Misto 2022) | `benchmark/data.go:16-38` | OK vs spec | Valores idênticos à especificação. Coerência interna confirmada: GPD da tabela = (P−42)/dia; CA da tabela = consumo acumulado/peso vivo (ex.: 4430/2857 = 1,5506). A fidelidade ao manual oficial **não foi verificada** (pergunta ao usuário). |
| F22 | Interpolação por idade | (não definida) | `data.go:70-99` | DIV (domínio) | Linear entre pontos semanais. Extrapola após 49 d. Dia < 0 → nil (DOM-008). |
| F23 | Carência de medicamento | "alerta antes do abate" (§4.14) | `backend/internal/repository/medicamento_repository.go:37-47` | **DIV** | Compara `data_fim + carência` com **agora**, não com a data prevista de abate. Sem alerta automático e sem bloqueio (DOM-013). |
| F24 | Mortalidade semanal aceitável / temperatura por idade | §5.5, §5.6 | — | **AUS** | Tabelas não usadas. IoT com limiares fixos (DOM-014, DOM-022). |

### 2.1 Limiares dos 10 alertas (§4.10) — `backend/internal/service/alerta_service.go`

| # | Alerta | Spec | Código | Status |
|---|---|---|---|---|
| 1 | Mortalidade alta no dia | > 0,5% das aves vivas · CRÍTICA | `:155-194` — mortes de hoje / (vivas no início do dia) > 0,5 · CRÍTICA | OK na fórmula. "Hoje" = `time.Now().Truncate(24h)` = meia-noite UTC (DOM-015). |
| 2 | Mortalidade acumulada | > 3% do lote · ALTA | `:197-224` | OK |
| 3 | Peso abaixo | < 90% benchmark · ALTA | `:256-271` (desvio < −10) | Limiar OK, entrada errada (DOM-002, 007, 008) |
| 4 | Peso muito abaixo | < 80% · CRÍTICA | `:242-255` (desvio < −20) | Idem |
| 5 | Queda consumo água | > 15% vs dia anterior · CRÍTICA | `:275-306` | DIV: compara os 2 últimos **registros**, não os totais de dias consecutivos (DOM-011) |
| 6 | Relação água/ração | fora de 1,6–2,0 · MÉDIA | `:309-330` | DIV: relação acumulada (DOM-010) |
| 7 | Ração acabando | estoque < 2 dias · ALTA | `:333-383` | DIV: consumo médio da vida (DOM-009) |
| 8 | Pesagem não registrada | > 8 dias · MÉDIA | `:386-430` | OK |
| 9 | Checklist não completado | até 20h · MÉDIA | `:433-470` | DIV: `agora.Hour()` no fuso do servidor; `hoje` em UTC (DOM-015) |
| 10 | Próximo ao abate | < 5 dias · MÉDIA | `:473-490` | OK |
| — | Push ao produtor / CRÍTICO ao técnico | §4.10 | `notificacao_service.go:65-71,136-139`; nenhum chamador | **AUS** (REQ-002). Os alertas só são calculados quando alguém chama `GET /alertas`. |

---

## 3. Casos de teste com valor esperado (calculados à mão)

Premissas comuns: Cobb 500 misto, PI = 42 g, 20.000 aves alojadas.

**Caso A — fechamento "padrão" aos 42 d.** 800 mortes (vivas 19.200), PM 2.857 g, consumo 4,430 kg/ave viva = 85.056 kg.
- Viabilidade = 19.200/20.000 × 100 = **96,00%**
- GPD = (2857 − 42)/42 = **67,0 g/d**
- CA (spec) = 85.056 / (2,857 × 19.200) = 85.056 / 54.854,4 = **1,551**. O código dá **1,574** (usa ganho: 85.056 / (2,815 × 19.200)).
- IEP (spec) = 67,02 × 96 / (1,5506 × 10) = **415,0**. O código dá **408,9**. O EPEF clássico (PM/idade) daria 421,2.
- IEA = 1/1,551 = **0,645**.

**Caso B — 7 dias (padrão exato).** PM 202 g, consumo 0,180 kg/ave.
- CA esperada (spec e tabela §5.2) = **0,891**. O código dá **1,125** (+26%).

**Caso C — pesagem defasada (cenário semanal típico).** Última pesagem no dia 35 = 2.348 g (exatamente o padrão). Hoje é o dia 41. Consumo acumulado padrão no dia 41 ≈ 4.289,7 g/ave. Viabilidade 96%.
- GPD esperado (na data da pesagem) = (2348 − 42)/35 = **65,9 g/d**. O código dá (2348 − 42)/41 = **56,2**.
- Desvio esperado = **0,0%** (estava no padrão do dia 35). O código compara com o padrão do dia 41 (2.784,3 g) e dá **−15,7%**, o que dispara o alerta "Peso abaixo do padrão" (ALTA) indevidamente.
- CA esperada no dia 35 = 3448/2348 = **1,468**. O código dá 4289,7/2306 = **1,860**.
- IEP esperado (dia 35) = **430,7 (Excelente)**. O código dá **290,3 (Regular)**.

**Caso D — interpolação na 1ª semana.** Dia 3, Cobb: linear entre 42 g (d0) e 202 g (d7) = **110,6 g**. A tabela diária do manual fica perto de 85–90 g (valor aproximado, **confirmar no manual**). Um lote que esteja exatamente no padrão aparece ~20% abaixo, o que dispara alerta ALTA ou CRÍTICA.

**Caso E — estoque de ração.** Dia 40, 19.500 vivas, consumo acumulado ≈ 4,149 kg/ave → 80.912 kg; saldo 5.000 kg.
- Código: média 2.022,8 kg/d → **2,47 dias → sem alerta**.
- Esperado com o consumo real do dia (~190 g/ave/d ≈ 3.705 kg/d): **1,35 dia → alerta ALTA**.

**Caso F — causas de mortalidade.** POST com `causa: "Natural"` (opção do Flutter). Esperado: 201. Obtido: **422** (`oneof` em `dto/mortalidade.go:13`).

**Caso G — limites.** IEP = 400,0: esperado "Bom" (spec 350–400). Backend "Bom"; Flutter "Excelente". Lote com 0 aves ou sem pesagem: GPD, ICA e IEP devem ser `null` (o código já protege com `> 0`, ok).

**Caso H — fechamento real.** 19.000 aves entregues, 55.100 kg entregues (PM real 2.900 g), sobra 1.000 kg sobre 86.056 kg consumidos.
- CA esperada = (86.056 − 1.000)/55.100 = **1,544**.
- Código: ignora entregues e sobra e usa a última pesagem e as aves vivas teóricas.

Observação: os testes atuais (`backend/internal/service/indicadores_test.go:56-116`) recomputam a fórmula dentro do próprio teste e não chamam `Calcular`. Não pegariam nenhum dos casos acima.

---

## 4. Matriz de rastreabilidade

Legenda: ✅ implementado · 🟡 parcial · ❌ ausente · ⚠️ divergente · ➕ fora da especificação

### 4.1 Requisitos funcionais (§4), agrupados por módulo

| Req | Backend (endpoint / arquivo) | Flutter (tela) | Status | Nota |
|---|---|---|---|---|
| 4.1 Login, JWT 24h, refresh 30d, auto-login | `POST /auth/login`, `/auth/refresh` (`cmd/server/main.go:168-170`); `config.go:76-77`; msg `auth_handler.go:74` | `login_screen.dart`, `core/auth/auth_interceptor.dart` | ✅ | Armazenamento seguro fica com a persona AppSec. |
| 4.1 Técnico vinculado a vários produtores | `tecnico_handler.go`; `/tecnico/*` (`main.go:292-293`) | `home_tecnico_screen.dart` | ✅ | |
| 4.2 Home produtor: cabeçalho, online/offline, badge | — | `home_screen.dart:68-201`, `app_shell.dart` | 🟡 | Badge de mensagens não lidas não verificado. |
| 4.2 Card: aves vivas, peso + cor vs benchmark, mortes de ontem, badge (>0,5%/dia ou <90%) | `LoteResponse` sem peso padrão (`lote_handler.go:358-393`) | `core/widgets/lote_card.dart:63-70,103-107,307-308` | ⚠️ | Sem cor de peso, sem "mortes ontem", regra do badge diferente (REQ-013, DOM-017). |
| 4.2 Drawer (Lotes Finalizados…) | — | `app_shell.dart:310-429` | 🟡 | Falta "Lotes Finalizados" (REQ-021). |
| 4.3 Home técnico: agrupado, filtros, alertas, Nova Solicitação | `/tecnico/lotes`, `/tecnico/alertas` | `home_tecnico_screen.dart:19-74` | 🟡 | Filtro de alerta usa `mortalidade_total` (`:72-74`). Sem "Nova Solicitação" (REQ-017). |
| 4.4 Novo lote (+42 d, qtd > 0, tipo, linhagem, PI 42 g) | `POST /lotes` (`lote_handler.go:106-206`) | `novo_lote_screen.dart:29-43,218-255` | 🟡 | **Sem validação contra a capacidade do galpão** (REQ-010). |
| 4.4 Galpão: GPS, orientação, dimensões, ventilação, cortinas | `model/galpao.go:16-21`; `POST /galpaos` | `galpao_detalhe_screen.dart`, `mapa_galpoes_screen.dart` | 🟡 | Sem PUT de galpão. Densidade não exposta. |
| 4.4 Mapa, rosa dos ventos, incidência do vento/sol, slider 24h, alerta vento × orientação | `clima_handler.go` (sem cruzamento com orientação) | `galpao/presentation/widgets/galpao_wind_sun_view.dart` | 🟡 | Sem slider. Sem alerta cruzado (REQ-022). |
| 4.5 Aba Resumo: indicadores coloridos | `GET /lotes/:id/indicadores` | `lote_resumo_tab.dart:137-270` | ⚠️ | Valores errados (DOM-001..005). Sem IEA. Cor de mortalidade errada. |
| 4.5 Gráficos: peso vs curva, mortalidade, CA semanal | `relatorio/pesagens`, `/mortalidade` | `lote_detail_provider.dart:128-206` | 🟡 | `pesoBenchmark: const []` (`:154`). Sem CA semanal (REQ-023, DOM-025). |
| 4.5 Projeção "Ao ritmo atual…" | `indicadores.go:169-200` | não usado | ⚠️ | REQ-003. |
| 4.5 Aba Pesagens (idade, padrão, desvio, CV, WhatsApp, histórico) | `GET/POST /lotes/:id/pesagens` | `lote_pesagens_tab.dart:291-376` | 🟡 | REQ-012, DOM-012. |
| 4.5 Aba Mortalidade (resumo hoje/7d/total) | `GET/POST /mortalidades` | `lote_mortalidade_tab.dart` | 🟡 | Resumo no topo ausente. |
| 4.5 Aba Ração (recebimentos, consumos, saldo, dias, consumo/ave) | `/feed_receipts`, `/feed_consumptions`, `/racao/saldo` | `lote_racao_tab.dart` | 🟡 | Dias de estoque com método impreciso (DOM-009). |
| 4.5 Aba Água (mL/ave, relação, alertas, gráfico) | `/water_consumptions` (`agua_handler.go`) | `lote_agua_tab.dart` | 🟡 | Só lista (REQ-011). |
| 4.6 Finalização (data, entregues, peso entregue, sobra → feed_receipt, relatório automático, somente leitura) | `PATCH /lotes/:id/finalizar` (`lote_handler.go:240-297`) | `finalizar_lote_screen.dart:169-218` | ⚠️ | `SobraRacaoKg` é ignorada. Nenhum relatório gerado. Registros continuam aceitos em lote finalizado (DOM-005, DOM-016). |
| 4.7 Chat texto, foto, áudio | `/lotes/:id/mensagens`, WS (`main.go:158,240-242`), `/upload` | `chat_screen.dart` | 🟡 | Sem limite de 2 min no áudio (`:284-288`). |
| 4.7 Solicitação formal com prazo e status | `model/mensagem.go:15-20`; **sem** `PATCH /mensagens/:mid/responder` | só exibe (`chat_screen.dart:624-626`) | 🟡 | Técnico não cria pelo app (REQ-015). |
| 4.7 Visita técnica | `POST /lotes/:id/visitas` | só exibe (`chat_screen.dart:619-620`) | 🟡 | |
| 4.7 Push de mensagens | — | — | ❌ | REQ-002. |
| 4.8 Pesagem por amostras, PM, CV, desvio | `pesagem_handler.go:127-154` | `nova_pesagem_screen.dart` | ⚠️ | Unidade em g (spec kg). Vírgula decimal rejeitada. Sem CV (DOM-012, DOM-018). |
| 4.8 Mortalidade (causas EMBRAPA, foto, alerta >0,5%) | `dto/mortalidade.go:13` | `nova_mortalidade_screen.dart:35-45` | ⚠️ | Listas de causas divergentes (DOM-006). Sem alerta após salvar. Sem foto no Flutter. |
| 4.8 Ração e água (hidrômetro) | ok / sem leitura de hidrômetro | forms | 🟡 | |
| 4.9 Checklist diário (12 itens + itens por fase, notificação 7h, % no card) | `checklist_handler.go`; cron stub `scheduler_service.go:119-123` | `checklist_repository_impl.dart:27-36` | 🟡 | 10 itens genéricos, sem itens por fase (REQ-014). |
| 4.10 10 alertas + push + técnico + histórico | `alerta_service.go`; `GET /alertas` | `notificacoes_screen.dart` | ⚠️ | Ver §2.1. Sem push. Sem histórico persistido (só cálculo na hora). |
| 4.11 Relatório de fechamento PDF / comparativo / CSV | `relatorio_handler.go:55-65`; `relatorio_service.go:121-163, 283-330` | `relatorios_screen.dart`, `relatorios_provider.dart:148-178` | ⚠️ | O "PDF" é texto puro servido como `application/pdf`. O Flutter baixa e descarta (REQ-004). |
| 4.12 WhatsApp (modal, destinatários, pré-visualização, modelos, histórico) | `whatsapp_handler.go:153-206` | `core/utils/whatsapp_utils.dart:17-53` | ⚠️ | Telefone único. Modelos sem os campos da spec. O Flutter não registra histórico (REQ-016). |
| 4.13 Multi-granja (seleção, dashboard, comparativo) | `granja_handler.go:241-312` | `granja_list_screen.dart` | ⚠️ | Dashboard e comparativo sem indicadores (REQ-005). O Flutter chama PATCH/DELETE inexistentes (REQ-019). |
| 4.14 Vacinação + calendário + lembretes | `/vacinacoes` | `vacinacoes_screen.dart` | 🟡 | Sem calendário nem lembrete. |
| 4.14 Medicamentos + alerta de carência antes do abate | `medicamento_repository.go:37-47` | `medicamentos_screen.dart:218-286` | ⚠️ | DOM-013. |
| 4.14 Visitantes + alerta de vazio sanitário < 48h | `sanidade_handler.go:388-470` | `visitantes_screen.dart` | 🟡 | Sem alerta de 48h em nenhuma camada. |
| 4.14 Biosseguridade (checklist, fotos, score) | — | — | ❌ | REQ-006. |
| 4.14 GTA digital (PDF) | `GET /lotes/:id/gta` → JSON (`sanidade_handler.go:586-619`) | — | ⚠️/❌ | Sem destino, finalidade e certificado. Sem PDF. Sem tela. |
| 4.15 Custos, remuneração, resultado, margens, relatório | `financeiro_handler.go:272-378` | `financeiro/*` | 🟡 | Custo/margem por ave usa vivas em vez de entregues (REQ-024). |
| 4.16 IA: predição com confiança, anomalias diárias, recomendações, Vision, assistente, cache, fallback, 100/dia | `ia_handler.go:62-203`, `ia_service.go`; cron `scheduler_service.go:106-117` (stub) | `ia_assistente_screen.dart`, `ia_analise_screen.dart` | 🟡 | Só assistente e análise sob demanda. Limite de 100/dia só em `Consultar` (REQ-007). |
| 4.17 Dashboard web | `web/src/services/api.ts:120-124` → `/dashboard/*` inexistente | n/a | ⚠️ | Mocks (`Dashboard.tsx:30-57`) (REQ-020). |
| 4.18 IoT: MQTT, salvar, alertas push, WS live, status, POST com API key | `mqtt_service.go`; GET `/galpoes/:id/iot/*` (`main.go:310-312`) | `iot_dashboard_screen.dart` | 🟡 | Sem POST com API key, sem status, sem broadcast WS, alertas só logados (REQ-008). |
| 4.19 Blockchain (eventos, QR) | `blockchain_service.go`; `/rastreabilidade/*` (`main.go:319-321`) | — | 🟡 | O evento de finalização não grava mortalidade, CA e IEP. Não há evento de GTA. Sem QR no Flutter (REQ-018). |
| 4.20 Clima: widget, 6 alertas, cron 6h/18h, cache, histórico, contexto IA | `clima_service.go:224-300`; `GET /galpoes/:id/clima/*` | `clima_screen.dart` | 🟡 | Cron stub. Faltam "queda brusca" e "UR < 30%". Clima fora do contexto da IA (REQ-009). |
| ➕ Fora da especificação | `/granjas/:id/colaboradores` (`main.go:190-192`), `/auth/register`, `/forgot-password`, `ambiencia`, relatórios de pesagens, mortalidade, conversão e consumo | telas correspondentes | ➕ | Levar ao checkpoint (colaboradores muda o modelo de acesso). |

### 4.2 Critérios de aceite (§8), item a item

| # | Critério | Backend | Flutter | Teste | Status |
|---|---|---|---|---|---|
| 1 | Login com token persistido pula a tela | ✅ | ✅ `auth_service.dart` | `auth_service_test.dart` | ✅ |
| 2 | Refresh renova automaticamente | ✅ | ✅ `auth_interceptor.dart:78,159` | parcial | ✅ |
| 3 | Lotes e registros offline sincronizados | ❌ `/sync` stub (`sync_handler.go:60-96`) | ⚠️ não persiste (REQ-001) | `sync_service_test.dart` (unitário) | ❌ |
| 4 | Indicador online/offline + pendências | — | ✅ `offline_indicator.dart`, `sync_state.dart` | widget test | 🟡 (contagem sempre 0, a fila nunca é alimentada) |
| 5 | Gráficos de peso (real vs benchmark) e mortalidade | ✅ dados | ⚠️ benchmark vazio | — | ⚠️ |
| 6 | ICA, IEA, GPD, IEP, viabilidade em tempo real | ⚠️ fórmulas defasadas | 🟡 sem IEA | tautológico | ⚠️ |
| 7 | Card com aves vivas e peso colorido vs benchmark | ❌ sem peso padrão no `LoteResponse` | ⚠️ | `lote_card_test.dart` | ⚠️ |
| 8 | Água com relação automática | ⚠️ acumulada | ❌ não exibe na aba | — | ⚠️ |
| 9 | Projeção de peso e data na aba Resumo | ✅ (GPD errado) | ❌ | — | ⚠️ |
| 10 | Finalizar com sobra + PDF | ⚠️ sobra ignorada; PDF falso | 🟡 | — | ⚠️ |
| 11 | API padronizada com paginação | ✅ `dto/response.go` | — | — | ✅ (persona Backend) |
| 12 | APK via CI/CD | fora de escopo (persona DevOps) | | | — |
| 13 | Alertas mortalidade >0,5%, peso <90%, água anormal | ⚠️ (entradas erradas) | ✅ lista | `alerta_service_test.dart` (tautológico) | ⚠️ |
| 14 | CRÍTICOS por push ao técnico | ❌ | ❌ | — | ❌ |
| 15 | Checklist diário com histórico | ✅ | 🟡 | — | 🟡 |
| 16 | Chat com texto, foto e áudio | ✅ | ✅ | `chat_provider_test.dart` | 🟡 (sem limite de 2 min) |
| 17 | Solicitações com prazo chegam por push | 🟡 modelo | ❌ criação/push | — | ❌ |
| 18 | Visita técnica com checklist e fotos | 🟡 | ❌ criação | — | 🟡 |
| 19 | WhatsApp abre app nativo com mensagem formatada | — | 🟡 `wa.me`, modelo incompleto | — | 🟡 |
| 20 | Relatório de fechamento PDF com todos os indicadores | ⚠️ texto puro | ❌ não exibe | — | ⚠️ |
| 21 | Comparativo entre lotes | 🟡 (usa última pesagem) | ✅ `comparativo_lotes_screen.dart` | — | 🟡 |
| 22 | Exportação CSV | ✅ `relatorio_service.go:166` | ❌ baixa e descarta | — | 🟡 |
| 23 | Relatório financeiro PDF | 🟡 | 🟡 | — | 🟡 |
| 24 | Seleção de granja | ✅ | ✅ | — | ✅ |
| 25 | Dashboard consolidado com indicadores | ⚠️ só contagens | ❌ | — | ⚠️ |
| 26 | Comparativo inter-granja com ranking | ❌ sem métricas | ❌ | — | ❌ |
| 27 | Vacinação com calendário e lembretes push | 🟡 | 🟡 | — | 🟡 |
| 28 | Medicamento com alerta de carência antes do abate | ⚠️ | ⚠️ | — | ⚠️ |
| 29 | Visitantes com alerta < 48h | ❌ alerta | ❌ | — | 🟡 |
| 30 | Biosseguridade com score | ❌ | ❌ | — | ❌ |
| 31 | GTA PDF | ⚠️ JSON | ❌ | — | ❌ |
| 32 | Hash chain registra eventos críticos | 🟡 | — | `blockchain_service_test.go` | 🟡 |
| 33 | QR Code por lote | 🟡 dado do QR (`blockchain_handler.go:185-192`) | ❌ | — | 🟡 |
| 34 | Custos por categoria | ✅ | ✅ | — | ✅ |
| 35 | Remuneração da integradora | ✅ | ✅ | — | ✅ |
| 36 | Resultado, margem por kg e por ave | 🟡 (por ave usa vivas) | ✅ | — | 🟡 |
| 37 | Comparativo de resultado entre lotes | ❌ não localizado | ❌ | — | ❌ |
| 38 | Predição de peso com confiança | ❌ | ❌ | — | ❌ |
| 39 | Anomalias com alertas inteligentes | 🟡 sob demanda; cron stub | 🟡 | — | 🟡 |
| 40 | Recomendações por fase e clima | 🟡 sem clima | 🟡 | — | 🟡 |
| 41 | Gemini Vision | ❌ | ❌ | — | ❌ |
| 42 | Assistente com contexto do lote | ✅ | ✅ | — | ✅ (o contexto herda o ICA/GPD errados) |
| 43 | Limite de 100 chamadas/dia | 🟡 só `Consultar` | — | — | 🟡 |
| 44 | Fallback sem Gemini | ✅ `ia_service.go:288` | — | — | ✅ |
| 45–51 | Dashboard web (7 itens) | ⚠️ endpoints `/dashboard/*` inexistentes | n/a | — | ⚠️ (mock) |
| 52 | MQTT subscriber por galpão | ✅ | — | — | ✅ |
| 53 | Dados de sensores salvos | 🟡 | — | — | 🟡 |
| 54 | Alertas push imediatos (temp > 33 °C, NH3 > 20 ppm) | ⚠️ 32 °C fixo, só log | — | — | ⚠️ |
| 55 | Dashboard IoT live via WS | ❌ sem broadcast | 🟡 polling | — | 🟡 |
| 56 | Status dos sensores | ❌ | 🟡 | — | ❌ |
| 57 | Endpoint REST com API key | ❌ | — | — | ❌ |
| 58 | Widget climático 48h | 🟡 | ✅ `clima_screen.dart` | `clima_service_test.go` | 🟡 |
| 59 | Alertas meteorológicos (calor, queda, chuva, vento) | 🟡 falta queda brusca | ✅ | — | 🟡 |
| 60 | Clima no contexto da IA | ❌ | — | — | ❌ |
| 61 | Histórico climático | 🟡 cache por consulta | — | — | 🟡 |
| 62 | Cron 6h/18h | ❌ stub hora a hora | — | — | ❌ |
| 63 | Fallback sem clima | ✅ | ✅ | — | ✅ |
| 64 | Galpão com GPS, orientação, dimensões, ventilação, cortinas | ✅ | ✅ | — | ✅ |
| 65 | Mapa com retângulos orientados | — | ✅ `mapa_galpoes_screen.dart` | — | ✅ |
| 66 | Vento com laterais coloridas | — | ✅ `galpao_wind_sun_view.dart` | — | ✅ |
| 67 | Slider 24h | — | ❌ | — | ❌ |
| 68 | Trajetória solar | — | ✅ | — | ✅ |
| 69 | Alerta vento × orientação × cortinas | ❌ | ❌ | — | ❌ |
| 70 | Densidade automática | 🟡 código morto | ❌ | — | ❌ |

**Contagem dos 70 critérios** (63 linhas: sem o 12, que é DevOps, e com os 7 itens do web contados como um): ✅ 14 · 🟡 21 · ⚠️ 12 · ❌ 16.

### 4.3 Endpoints da §7.3 ausentes ou renomeados

- Ausentes no backend: `PATCH /mensagens/{mid}/responder`; `POST /lotes/{id}/pesagens/{pid}/enviar_whatsapp` e `.../mortalidades/{mid}/enviar_whatsapp` (substituídos por `POST /lotes/{id}/enviar_whatsapp`, `whatsapp_handler.go:153`); `GET /lotes/{id}/ia/predicao`, `/anomalias`, `/recomendacoes`; `POST /ia/analisar-foto`; `POST /ia/chat` (substituídos por `/lotes/{id}/ia/consultar|analisar`, `main.go:305-306`); `POST /iot/{galpao_id}/dados`; `GET /iot/{galpao_id}/status`; `/iot/{galpao_id}/tempo-real`.
- Clima: a especificação define `/granjas/{id}/clima/atual|previsao|alertas|historico`. O código expõe `/galpoes/{id}/clima/previsao|alertas` (`main.go:315-316`).
- IoT: a especificação usa o prefixo `/iot/{galpao_id}/…`; o código usa `/galpoes/{id}/iot/…` (`main.go:310-312`).

---

## 5. Achados

| ID | Persona | Severidade | Local | Evidência | Impacto | Correção proposta | Esforço |
|---|---|---|---|---|---|---|---|
| DOM-001 | Zootecnista | **Crítica** | `backend/internal/service/indicadores.go:79-80`; `backend/internal/model/lote.go:62-68` | `gpd := (*ultimoPesoMedio - lote.PesoInicialG)/float64(resp.DiasDeVida)`: `DiasDeVida` é a idade de **hoje**, o peso é da última pesagem. Caso C: 56,2 vs. 65,9 g/d. | GPD subestimado sempre que a pesagem não é de hoje (pesagem semanal = maior parte do tempo). Contamina IEP, projeção e o contexto da IA. | `GetUltimaPesagem` retornando data + PM. Idade = `pesagem.Data − DataAlojamento`. Teste com o Caso C. | P |
| DOM-002 | Zootecnista | **Crítica** | `indicadores.go:67-76`; `alerta_service.go:228-271` | `GetPesoPadrao(linhagem, resp.DiasDeVida)` compara o peso do dia 35 com o padrão do dia 41: desvio −15,7% dispara ALTA "peso abaixo". | Falsos alertas ALTA/CRÍTICA; produtor e técnico tomam decisões sobre um problema inexistente; perda de confiança nos alertas. | Usar a idade da pesagem no padrão e no desvio. | P |
| DOM-003 | Zootecnista | **Crítica** | `indicadores.go:85-137` | Consumo acumulado **até hoje** ÷ peso da **última pesagem**. Caso C: CA 1,860 vs. 1,468; IEP 290,3 vs. 430,7. | CA/IEP errados (afetam decisão e remuneração por IEP). Classificação muda de "Excelente" para "Regular". | Somar o consumo até a data da pesagem (`WHERE data <= pesagem.data`) ou estimar o peso de hoje. Documentar qual regra vale. | M |
| DOM-004 | Zootecnista | **Crítica** | `indicadores.go:126`; duplicado em `ia_service.go:221` | `pesoTotalProduzido := (PM − PI) × vivas`. A especificação pede "Peso Total Produzido" e a coluna CA dos benchmarks é consumo / peso vivo (4430/2857 = 1,551). Caso A: 1,574 vs. 1,551 e IEP 408,9 vs. 415,0. Caso B: 1,125 vs. 0,891. | CA sistematicamente pior que o padrão da linhagem (+26% na 1ª semana, +1,5% aos 42 d). Compara alhos com bugalhos no benchmark e reduz o IEP. | Usar `PM × vivas/1000`. Se a regra desejada for CA "corrigida" (ganho), alinhar a especificação e os benchmarks (pergunta ao usuário). Centralizar num único pacote `zootecnia`. | P |
| DOM-005 | Zootecnista | **Crítica** | `backend/internal/handler/lote_handler.go:273-277`; `backend/internal/dto/lote.go:92`; `backend/internal/service/relatorio_service.go:72-91` | `SobraRacaoKg` é recebido e descartado: não cria `feed_receipt origem='sobra_final'`. `GerarFechamento` usa `Calcular()` (última pesagem e aves vivas teóricas), não `AvesEntregues`/`PesoTotalEntregue`. Caso H: CA esperada 1,544. | O relatório de fechamento, o comparativo entre lotes (`relatorio_service.go:283-330`) e o resultado financeiro usam números provisórios. Remuneração por IEP e auditoria da integradora ficam erradas. | No fechamento: transação que grava a sobra, calcula PM real = peso entregue/aves entregues, CA = (consumo − sobra)/peso entregue, viabilidade final e IEP final. Persistir um snapshot dos indicadores finais. | M |
| DOM-006 | Zootecnista / PO | **Crítica** | `flutter_app/lib/features/lote_detail/presentation/screens/forms/nova_mortalidade_screen.dart:35-45` vs. `backend/internal/dto/mortalidade.go:13` e `backend/internal/model/mortalidade.go:16` | Flutter: Natural, Descarte, Morte Subita, Ascite, "Problemas locomotores", Desidratacao, Esmagamento, Onfalite, Outros. Backend `oneof`: Indefinida, Ascite, 'Morte Subita', 'Problemas Locomotores', Refugo, Onfalite, Infecciosa, Outra. Só 3 batem. | 6 de 9 escolhas recebem 422 e a mortalidade não é gravada. Aves vivas, viabilidade e IEP ficam inflados e o alerta de mortalidade não dispara. | Lista única vinda do backend (endpoint ou constante gerada) seguindo a §4.8 (EMBRAPA). Migrar "Descarte"→"Refugo", "Outros"→"Outra". Mapear os registros legados. | P |
| DOM-007 | Zootecnista | Alta | `backend/internal/benchmark/data.go:41-44`; `indicadores.go:68` | Só existe curva "Misto". `lote.Tipo` (Femea/Macho) é ignorado. | Lotes de fêmeas ficam abaixo do padrão misto (perto dos 90% do alerta). Machos parecem acima e escondem problemas. | Acrescentar as curvas por sexo do manual (Cobb/Aviagen) e selecionar por `Tipo`. Depende da fonte oficial (pergunta). | M |
| DOM-008 | Zootecnista | Alta | `data.go:70-99` | Interpolação linear entre pontos semanais. Dia 3 = 110,6 g contra ~85–90 g da tabela diária (aprox.). A curva é convexa e a corda superestima o padrão. | Falsos alertas de peso na 1ª e 2ª semanas, justamente na fase mais sensível. | Carregar a tabela **diária** do manual (dias 0–56) ou interpolação exponencial/spline. Testes por dia. | M |
| DOM-009 | Zootecnista | Alta | `alerta_service.go:361-367`; `indicadores.go:108-115` | `consumoMedioDiario = consumido/diasDeVida`. Caso E: 2,47 dias (sem alerta) vs. 1,35 real. | O alerta "Ração acabando" chega tarde no fim do lote, quando o consumo diário é ~2× a média. Risco de jejum não planejado. | Média dos últimos 3 dias de consumo registrado (ou consumo padrão da linhagem para os próximos dias × aves vivas). | P |
| DOM-010 | Zootecnista | Média | `backend/internal/repository/water_repository.go:75-97`; `indicadores.go:158-167` | Relação = Σ água do lote / Σ ração do lote. | Uma anomalia diária fica diluída no acumulado; o alerta da §4.10 nunca dispara a tempo. | Relação do último dia com os dois registros (água e ração da mesma data). Exibir as duas (dia e acumulada). | P |
| DOM-011 | Zootecnista | Média | `alerta_service.go:275-306` | Compara os 2 últimos **registros** de água, sem agrupar por dia nem exigir dias consecutivos. | Duas leituras no mesmo dia geram falso alerta CRÍTICO; um registro antigo mantém o alerta para sempre. | `SUM(quantidade) GROUP BY data` e comparar D com D−1. Ignorar se D não for hoje ou ontem. | P |
| DOM-012 | Zootecnista / PO | Alta | `backend/internal/model/pesagem_item.go:11-17`; `nova_pesagem_screen.dart:615-650`; ausente em `indicadores.go` | Não há peso individual. A amostra é (qtd, peso total). Uniformidade e CV (§4.5, §4.8, modelo WhatsApp) não são calculados em lugar nenhum. | Requisito obrigatório ausente. Uniformidade é um indicador chave de manejo e de classificação na integradora. | Decidir o método (pergunta): (a) pesagem individual com lista de pesos → CV e uniformidade ±10%; (b) se continuar agregado, documentar que CV não se aplica. | M |
| DOM-013 | Zootecnista | Alta | `backend/internal/repository/medicamento_repository.go:37-47`; `lote_handler.go:240-297`; `sanidade_handler.go:586-619` | "Em carência" se `data_fim + carência > now()`. Não compara com `DataPrevistaAbate`. Nem a finalização nem a GTA verificam. | Lote pode ir ao abate com resíduo de medicamento (risco sanitário e legal, Portaria SDA 798/2023). Nenhum alerta antecipado. | Calcular `liberacao = data_fim + carência`. Alerta ALTA se `liberacao > DataPrevistaAbate`. Bloqueio (ou confirmação com justificativa) em `Finalizar` e na GTA. Tratar `data_fim` nulo (em tratamento). | M |
| DOM-014 | Zootecnista | Média | `backend/internal/service/mqtt_service.go:177-235` | Temperatura < 20 / > 32 °C e UR < 40 / > 80% fixos, sem a idade do lote. Spec: > 33 °C. Os alertas só vão para o log (`:163-171`). | Pinto de 1–3 d (ideal 32–33 °C) gera alerta falso; frango de 40 d a 31 °C (estresse) não alerta. Ninguém é notificado. | Faixa por idade da tabela §5.5 (com o lote ativo do galpão). Limiar da spec (33 °C, NH3 20 ppm). Persistir e notificar. | M |
| DOM-015 | Zootecnista | Média | `alerta_service.go:156,434-441`; `lote.go:62-68` | `time.Now().Truncate(24*time.Hour)` = meia-noite **UTC**. `agora.Hour() < 20` usa o fuso do processo. | Se o servidor estiver em UTC: a mortalidade "de hoje" some depois das 21h BRT, o checklist alerta às 17h, a idade vira às 21h. | Fuso `America/Sao_Paulo` (ou o da granja) em config. Datas civis via `time.Date(y,m,d,0,0,0,0,loc)`. | P |
| DOM-016 | Zootecnista | Média | `backend/internal/handler/mortalidade_handler.go:150-170`; `pesagem_handler.go:127-154`; `backend/internal/handler/agua_handler.go:118-130` | Nenhum create verifica `lote.IsAtivo()`, data ≥ alojamento e ≤ hoje, ou mortalidade ≤ aves vivas. | Mortalidade % > 100, aves vivas negativas, registros em lote finalizado (a spec diz somente leitura), idade negativa. | Validações de domínio num service comum. 409/422 com mensagem clara. | P |
| DOM-017 | Zootecnista / UX | Média | `flutter_app/lib/features/lote_detail/presentation/screens/tabs/lote_resumo_tab.dart:168-173` + `indicator_colors.dart:61-68`; `flutter_app/lib/core/widgets/lote_card.dart:63-70,103-107` | O resumo colore a mortalidade **acumulada** com limiares **diários** (0,3/0,5%). O card usa 3/5%. O badge usa ">3% ou média diária > 0,1%" em vez de ">0,5%/dia ou peso < 90%" (§4.2). | 1% acumulado no dia 14 (normal, §5.6) aparece vermelho; o mesmo lote fica verde no card. Cores contraditórias. | Cor acumulada pela tabela §5.6 por semana. Cor diária pelo limiar de 0,5%. Badge = alertas ativos do backend. | P |
| DOM-018 | Zootecnista / PO | Média | `nova_pesagem_screen.dart:635-647`; `mobile/src/screens/pesagem/NovaPesagemScreen.tsx:172`; `web/src/pages/LoteDetalhe.tsx:170,221`; `web/src/pages/Lotes.tsx:46` | Spec: peso total em kg (0,000). Flutter: gramas e `double.tryParse` rejeita vírgula. RN: kg → g. Web: exibe `peso_medio` como kg (2857 → "2857,00 kg"). | Risco de erro de 1000× entre clientes. Teclado pt-BR com vírgula bloqueia a pesagem. | Fixar no contrato (`peso_total_g`) ou documentar a unidade no Swagger. Aceitar vírgula. Corrigir o web. | P |
| DOM-019 | Zootecnista | Baixa | `especificacao` §5.1; `indicadores.go:141-142` | IEP spec = GPD(PM−PI)×Viab/(CA×10). O EPEF clássico usa PM/idade: Caso A 415,0 vs. 421,2. | Diferença de ~1,5% em relação ao índice usado pelas integradoras. | Confirmar com o usuário qual fórmula a integradora usa. | P |
| DOM-020 | Zootecnista | Baixa | `indicadores.go:203-214` vs. `indicator_colors.dart:22-35` | IEP 400: backend "Bom", Flutter "Excelente". | Rótulo e cor inconsistentes no limite. | Usar sempre `classificacao_iep` do backend. | P |
| DOM-021 | Zootecnista / PO | Média | `backend/internal/model/galpao.go:54-62` (sem uso); ausente em `indicadores.go` | Densidade aves/m² e consumo de água mL/ave/dia (§4.4, §4.5) não são expostos. | Requisitos ausentes; densidade é dado de bem-estar e de licenciamento. | Expor densidade (e kg/m² no fechamento) no galpão e nos indicadores. mL/ave = água do dia × 1000 / vivas. | P |
| DOM-022 | Zootecnista | Média | — | As tabelas §5.5 (temperatura por idade) e §5.6 (mortalidade semanal) não são usadas. Não há aviso de > 10% sem causa (PNSA/MAPA). | Benchmark de mortalidade por semana e obrigação sanitária ignorados. | Alerta semanal por §5.6 e alerta de notificação obrigatória > 10%. | M |
| DOM-023 | Zootecnista / QA | Média | `backend/internal/service/indicadores_test.go:56-116`; `alerta_service_test.go` | Testes recalculam a fórmula inline; não chamam `Calcular` nem `VerificarAlertas`. | Nenhum dos bugs DOM-001..011 seria detectado. | Extrair funções puras (`CalcularIndices(input)`) e testes de tabela com os casos A–H. | M |
| DOM-024 | Zootecnista | Alta | `relatorio_service.go:373-393` + `mortalidade_repository.go:64` | `FindByLote` ordena `data DESC` e o acumulado é somado nessa ordem. O primeiro ponto (mais recente) fica com o acumulado de um dia só. | Gráfico e relatório de mortalidade acumulada invertidos/errados. | Ordenar ASC no relatório (ou parâmetro de ordem). | P |
| DOM-025 | Zootecnista | Média | `flutter_app/lib/features/lote_detail/presentation/providers/lote_detail_provider.dart:128-156,170-199` | `pesoBenchmark: const []`. Pontos de peso na ordem DESC da API. Mortalidade limitada a `per_page: 100` sem agregar por dia. | Gráfico peso vs. padrão (critério 5) não cumpre; eixo do tempo invertido. | Usar `/benchmarks/:linhagem` e `/relatorio/pesagens`. Ordenar por idade. | P |
| DOM-026 | Zootecnista | Baixa | `backend/internal/repository/lote_repository.go:177-190` | `Order("data DESC")` sem desempate. | Duas pesagens no mesmo dia: escolha arbitrária. | `ORDER BY data DESC, created_at DESC`. | P |
| REQ-001 | PO | **Crítica** | `flutter_app/lib/features/lote_detail/presentation/providers/mortalidade_provider.dart:162-168`; `pesagens_provider.dart:154-160`; `nova_pesagem_screen.dart:243-248`; `flutter_app/lib/core/sync/sync_state.dart:161-165`; `backend/internal/handler/sync_handler.go:39,60-96` | Em `NetworkException`, a mensagem diz "Salvo localmente" mas nada é enfileirado (`addPendingOp` não tem chamador). A pesagem apaga o rascunho porque `criar` retorna `true`. O `/sync` do backend devolve sucesso sem gravar e espera `operacoes` enquanto o Flutter envia `operations`. | Critério 3 falha: o produtor offline perde pesagens e mortalidade achando que salvou. Detalhe e correção com a persona 7 (Sync). | Enfileirar no Drift antes de chamar a API. Não apagar o rascunho em falha de rede. Implementar `/sync` idempotente. | G |
| REQ-002 | PO | Alta | `backend/internal/service/notificacao_service.go:65-71,136-139`; `backend/cmd/server/main.go:85` | `getDeviceToken`/`getTecnicoByLote` nunca são atribuídos. `EnviarPush`/`EnviarParaTecnico` não têm chamadores. | Nenhum push: alertas críticos, solicitações, lembretes de vacina, checklist das 7h (critérios 14, 17, 27, 54). | Registrar o token do dispositivo (endpoint). Job que avalia alertas e notifica com deduplicação. Técnico nos CRÍTICOS. | M |
| REQ-003 | PO | Alta | `indicadores.go:169-200`; `lote_resumo_tab.dart:137-270` | `projecaoPeso` desserializado mas nunca renderizado. | Critério 9 ausente no cliente principal. | Card de projeção na aba Resumo (depois de corrigir DOM-001). | P |
| REQ-004 | PO | Alta | `relatorio_service.go:121-163`; `backend/internal/handler/relatorio_handler.go:55-65`; `flutter_app/lib/features/relatorios/presentation/providers/relatorios_provider.dart:148-178` | O "PDF" é `bytes.Buffer` de texto com `Content-Type: application/pdf`. O Flutter faz GET e mostra "gerado com sucesso" sem salvar nem compartilhar. Nada é gerado ao finalizar. | Critérios 10, 20, 22 e 23 não atendidos; o PDF enviado à integradora fica corrompido. | Gerar o PDF de verdade (gofpdf/maroto). O Flutter salva ou compartilha (`share_plus`). Gerar no fechamento. | M |
| REQ-005 | PO | Alta | `backend/internal/handler/granja_handler.go:241-275,284-312` | O dashboard só conta galpões e lotes. O comparativo devolve só id e nome. | Critérios 25 e 26: sem total de aves, mortalidade média, IEP médio nem ranking. | Agregar os indicadores (depois de corrigir os DOM) por granja e ordenar por IEP. | M |
| REQ-006 | PO | Alta | `sanidade_handler.go:388-470,586-619`; rotas em `main.go:259-269` | Sem biosseguridade (checklist e score). GTA em JSON sem destino, finalidade e certificado, sem PDF nem tela. Sem alerta de vazio sanitário de 48h. Sem calendário ou lembretes de vacina. | Critérios 27, 29, 30 e 31 ausentes ou parciais; compliance sanitária comprometida. | Implementar por etapas, priorizando GTA PDF + carência (DOM-013) e o alerta de 48h. | G |
| REQ-007 | PO | Alta | `backend/internal/handler/ia_handler.go:74-84` (só em `Consultar`); `:151` (`Analisar` sem limite); `scheduler_service.go:106-117` | Sem predição de peso com confiança, sem anomalias diárias (cron stub), sem Vision. Limite de 100/dia contornável via `/analisar`. | Critérios 38, 39, 41 e 43. | Endpoint de predição com cache diário. Job de anomalias. Limite aplicado num middleware comum. | G |
| REQ-008 | PO | Alta | `mqtt_service.go:163-171`; rotas `main.go:310-312` | Sem `POST /iot/{galpao}/dados` com API key, sem status de sensor, sem broadcast WS de leituras, alertas só no log. | Critérios 54–57. | Endpoint de gateway com API key. Status por último `timestamp`. Publicar no hub WS. | M |
| REQ-009 | PO | Alta | `scheduler_service.go:79-104`; `clima_service.go:224-300`; `ia_service.go:175-240` | Cron de previsão é stub (e hora a hora em vez de 6h/18h). Faltam "queda > 10 °C em 24h" e "UR < 30%". Sem histórico. Clima fora do contexto da IA. Endpoints por galpão em vez de granja. | Critérios 59–62. | Implementar o job, os dois alertas e incluir a previsão no prompt. | M |
| REQ-010 | PO | Média | `lote_handler.go:136-176`; `flutter_app/lib/features/home/presentation/screens/novo_lote_screen.dart:247-255` | `Quantidade` não é comparada com `galpao.Capacidade`. | Superlotação não detectada (§4.4). | Validar no backend (422) e no form. | P |
| REQ-011 | PO | Média | `flutter_app/lib/features/lote_detail/presentation/screens/tabs/lote_agua_tab.dart` | Só lista litros. | §4.5 aba 5: sem mL/ave, relação, alertas e gráfico. Sem leitura de hidrômetro (§4.8). | Exibir os indicadores do backend. Campo de leitura com cálculo de delta. | M |
| REQ-012 | PO | Média | `flutter_app/lib/features/lote_detail/presentation/screens/tabs/lote_pesagens_tab.dart:291-376` | O card mostra data, qtd e PM. | Faltam idade, padrão, desvio % e CV (§4.5 aba 2). | Backend devolve idade, padrão e desvio por pesagem. Exibir no card. | P |
| REQ-013 | PO | Média | `lote_handler.go:358-393`; `lote_card.dart:307-308` | `LoteResponse` sem `peso_padrao_g`/desvio/mortes de ontem. O card exibe o peso sem cor. | Critério 7 não atendido. | Incluir os campos no `LoteResponse` ou um endpoint de resumo da Home. | P |
| REQ-014 | PO | Média | `flutter_app/lib/features/checklist/data/repositories/checklist_repository_impl.dart:27-36`; `scheduler_service.go:119-123` | 10 itens genéricos (a spec lista 12). Sem itens da 1ª semana ou pré-abate. Notificação das 7h inexistente. | §4.9 parcial. | Template de checklist por fase vindo do backend. | P |
| REQ-015 | PO | Média | `flutter_app/lib/features/chat/presentation/screens/chat_screen.dart:284-288,619-626`; rota ausente em `main.go:240-243` | Sem limite de 2 min no áudio. O técnico não cria solicitação nem visita pelo app. Falta `PATCH /mensagens/:mid/responder`. | Critérios 16–18 parciais. | Parar a gravação aos 120 s. Telas do técnico. Endpoint de resposta com status e expiração. | M |
| REQ-016 | PO | Média | `flutter_app/lib/core/utils/whatsapp_utils.dart:17-53`; `whatsapp_handler.go:153-206` | Um único telefone de configuração. Sem modal de destinatários nem pré-visualização. Mensagem sem padrão, diferença, uniformidade, GPD, CA e idade. O Flutter não chama `/enviar_whatsapp`. | §4.12 e critério 19 parciais; sem histórico. | Usar `whatsapp_recipients`. Modelos da spec. Registrar o envio. | M |
| REQ-017 | PO | Média | `flutter_app/lib/features/home/presentation/screens/home_tecnico_screen.dart:72-74` | O filtro de "alerta" usa `mortalidade_total` ("for now"). Sem "Nova Solicitação". | §4.3 parcial. | Filtrar por `/tecnico/alertas`. | P |
| REQ-018 | PO | Média | `lote_handler.go:285-292`; `pesagem_handler.go:163-169` | O evento de finalização grava só data, aves e peso entregues (a spec pede mortalidade, CA e IEP). Não há evento de GTA. Não há QR no Flutter. | §4.19 parcial. | Gravar o snapshot final (DOM-005). Evento GTA. Tela com QR. | P |
| REQ-019 | PO | Média | `flutter_app/lib/features/granja/data/repositories/granja_repository_impl.dart:47-63` vs. `main.go:183-187` | O Flutter chama `PATCH` e `DELETE /granjas/:id`; o backend não tem essas rotas. | Editar e excluir granja falham com 404. | Implementar as rotas (com autorização) ou remover da UI. | P |
| REQ-020 | PO | Média | `web/src/services/api.ts:120-124`; `web/src/pages/Dashboard.tsx:30-57`; `web/src/pages/Lotes.tsx:29-33` | Endpoints `/dashboard/*` inexistentes. `catch → mock` silencioso. IDs numéricos vs. UUID. | O dashboard web (critérios 45–51) exibe dados fictícios como se fossem reais. | Decisão da Fase 2 (manter, fundir ou aposentar). No mínimo remover o fallback de mock. | M |
| REQ-021 | PO | Baixa | `flutter_app/lib/core/widgets/app_shell.dart:310-429` | Sem item "Lotes Finalizados". | §4.2. | Item com `status=finalizado`. | P |
| REQ-022 | PO | Média | `clima_handler.go`; `galpao_wind_sun_view.dart` | Sem slider 24h. Sem alerta vento × orientação × cortinas. Densidade não exibida. | Critérios 67, 69 e 70. | Implementar o alerta no backend com previsão horária + `orientacao_graus` + `lado_cortinas`. | M |
| REQ-023 | PO | Média | `lote_resumo_tab.dart:137-270` | Sem IEA, sem gráfico de CA semanal, sem botão "Orientações IA", sem predição IA. | §4.5 aba 1 parcial. | Completar os cards e gráficos. | P |
| REQ-024 | PO | Baixa | `backend/internal/handler/financeiro_handler.go:310-327` | Custo e margem por ave usam `Quantidade − mortalidade` mesmo depois de finalizado. | Margem por ave diferente da realizada (deveria ser por ave entregue). | Usar `AvesEntregues` quando existir. | P |
| REQ-025 | PO | Média | `backend/cmd/server/main.go:153-321` vs. §7.3 | Ver §4.3: endpoints ausentes ou renomeados (IA, IoT, clima, WhatsApp, responder solicitação). | Contrato diverge da especificação; o checkpoint precisa decidir qual prevalece. | Atualizar a spec ou o código e publicar o OpenAPI. | M |

**Contagem:** 51 achados — Crítica 7 · Alta 14 · Média 25 · Baixa 5.
(DOM: 6 C, 6 A, 11 M, 3 B · REQ: 1 C, 8 A, 14 M, 2 B)

---

## 6. Perguntas que só o usuário pode responder

1. **CA:** a integradora usa CA = ração / peso vivo total (o que a §5.1 e as tabelas sugerem) ou CA "corrigida" pelo ganho (PM − PI), como o código faz? E o IEP é o da spec (com GPD descontando o PI) ou o EPEF clássico (PM/idade)?
2. **Indicadores entre pesagens:** em dias sem pesagem, mostrar GPD, CA e IEP "da última pesagem" (consumo até aquela data) ou estimar o peso de hoje pela curva?
3. **Fechamento:** o CA e o IEP oficiais devem usar peso e aves **entregues** e o consumo descontada a sobra? A sobra deve gerar automaticamente o `remanescente_anterior` no próximo lote do mesmo galpão?
4. **Curvas de referência:** os valores das §5.2/§5.3 foram tirados de qual edição exata dos manuais Cobb/Aviagen? Há permissão para incluir as tabelas **diárias** e **por sexo** (macho/fêmea)? E quais curvas usar para "Hubbard"?
5. **Uniformidade e CV:** o produtor pesa ave por ave (lista de pesos) ou só lotes de aves num balde? Sem o peso individual, CV e uniformidade não podem ser calculados como a §5.1 define.
6. **Unidade da pesagem:** o contrato da API fica em gramas (como o Flutter faz hoje) ou em kg (como a §4.8 diz)?
7. **Causas de mortalidade:** a lista oficial é a da §4.8 (EMBRAPA/UFFS: Indefinida, Ascite, Morte Súbita, Problemas Locomotores, Refugo, Onfalite, Infecciosa, Outra) ou a do Flutter? "Descarte/Refugo" deve contar como mortalidade na viabilidade?
8. **Carência:** ao finalizar um lote ainda em carência, o sistema deve **bloquear** ou só alertar e pedir justificativa?
9. **Fuso:** todas as granjas ficam no fuso de Brasília ou é preciso fuso por granja (ex.: MT/AM)?
10. **Endpoints da §7.3 x código** (IA, IoT, clima por granja vs. por galpão): qual prevalece?
