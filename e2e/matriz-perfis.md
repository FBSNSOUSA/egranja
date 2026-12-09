# Matriz perfil x tela

Gerada por `e2e/tests/10-matriz-perfis.spec.ts`. Esperado conforme `internal/authz`: dono/editor escrevem; operador so registra o dia a dia (sem gestao); visualizador, tecnico e admin nao escrevem; admin nao ve dados de granja; `/produtores` so tecnico; `/admin/ia` e terminais so admin.

**210 pares (navegacao + URL direta + itens do menu): 210 ok, 0 com problema.**

| Perfil | Pares | Ok | Problemas |
|---|---|---|---|
| produtorB | 105 | 105 | 0 |
| visualizadora | 105 | 105 | 0 |

## produtorB (maria.produtora@granjex.dev)

| Rota | Modo | Esperado | Obtido | OK | Detalhe |
|---|---|---|---|---|---|
| `/login` | nav | bloqueado | redireciona | sim |  ->  |
| `/register` | nav | bloqueado | redireciona | sim |  ->  |
| `/forgot-password` | nav | bloqueado | redireciona | sim |  ->  |
| `/terminal` | nav | bloqueado | redireciona | sim |  ->  |
| `/` | nav | abre | abre+escrita | sim |  ->  |
| `/lotes/novo` | nav | abre | abre+escrita | sim |  |
| `/lotes/:lote` | nav | abre | abre+escrita | sim |  |
| `/lotes/:lote/pesagem` | nav | abre | abre | sim |  |
| `/lotes/:lote/mortalidade` | nav | abre | abre+escrita | sim |  |
| `/lotes/:lote/recebimento` | nav | abre | abre+escrita | sim |  |
| `/lotes/:lote/consumo` | nav | abre | abre+escrita | sim |  |
| `/lotes/:lote/agua` | nav | abre | abre+escrita | sim |  |
| `/lotes/:lote/finalizar` | nav | abre | abre+escrita | sim |  |
| `/chat` | nav | abre | abre | sim |  |
| `/chat/:lote` | nav | abre | abre | sim |  |
| `/checklist` | nav | abre | abre | sim |  |
| `/sanidade/vacinacoes` | nav | abre | abre+escrita | sim |  |
| `/sanidade/vacinacoes/nova?loteId=:lote` | nav | abre | abre+escrita | sim |  |
| `/sanidade/medicamentos` | nav | abre | abre+escrita | sim |  |
| `/sanidade/medicamentos/novo?loteId=:lote` | nav | abre | abre+escrita | sim |  |
| `/sanidade/visitantes` | nav | abre | abre | sim |  |
| `/sanidade/visitantes/novo?granjaId=:granja` | nav | abre | abre+escrita | sim |  |
| `/sanidade/gta` | nav | abre | abre+escrita | sim |  |
| `/sanidade/vacinas-programadas` | nav | abre | abre | sim |  |
| `/sanidade/biosseguridade` | nav | abre | abre+escrita | sim |  |
| `/sanidade/trilha` | nav | abre | abre | sim |  |
| `/financeiro` | nav | abre | abre | sim |  |
| `/financeiro/custos` | nav | abre | abre | sim |  |
| `/financeiro/custos/novo?loteId=:lote` | nav | abre | abre+escrita | sim |  |
| `/financeiro/remuneracao?loteId=:lote` | nav | abre | abre | sim |  |
| `/relatorios` | nav | abre | abre | sim |  |
| `/relatorios/comparativo` | nav | abre | abre | sim |  |
| `/relatorios/pesagens?loteId=:lote` | nav | abre | abre | sim |  |
| `/relatorios/mortalidade?loteId=:lote` | nav | abre | abre | sim |  |
| `/relatorios/conversao?loteId=:lote` | nav | abre | abre | sim |  |
| `/relatorios/consumo?loteId=:lote` | nav | abre | abre | sim |  |
| `/ia/assistente` | nav | abre | abre | sim |  |
| `/ia/analise` | nav | abre | abre | sim |  |
| `/admin/ia` | nav | bloqueado | redireciona | sim |  ->  |
| `/lotes/:lote/whatsapp` | nav | abre | abre+escrita | sim |  |
| `/lotes/:lote/ia-campo` | nav | abre | abre | sim |  |
| `/lotes/:lote/ia-campo/foto` | nav | abre | abre | sim |  |
| `/lotes/:lote/ia-campo/audio` | nav | abre | abre | sim |  |
| `/lotes/:lote/ia-campo/rotulagem` | nav | abre | abre | sim |  |
| `/granjas/:granja/ia-campo` | nav | abre | abre | sim |  |
| `/iot` | nav | abre | abre | sim |  |
| `/iot/historico` | nav | abre | abre | sim |  |
| `/iot/config` | nav | abre | abre+escrita | sim |  |
| `/clima` | nav | abre | abre | sim |  |
| `/clima/mapa` | nav | abre | abre | sim |  |
| `/painel` | nav | abre | abre | sim |  |
| `/galpoes` | nav | abre | abre | sim |  |
| `/galpoes/:galpao` | nav | abre | abre | sim |  |
| `/granjas` | nav | abre | abre+escrita | sim |  |
| `/granjas/nova` | nav | abre | abre+escrita | sim |  |
| `/granjas/:granja` | nav | abre | abre+escrita | sim |  |
| `/granjas/:granja/galpoes/novo` | nav | abre | abre+escrita | sim |  |
| `/granjas/:granja/editar` | nav | abre | abre+escrita | sim |  |
| `/produtores` | nav | bloqueado | redireciona | sim |  ->  |
| `/configuracoes` | nav | abre | abre+escrita | sim |  |
| `/configuracoes/perfil` | nav | abre | abre+escrita | sim |  |
| `/privacidade` | nav | abre | abre | sim |  |
| `/privacidade/dados` | nav | abre | abre+escrita | sim |  |
| `/notificacoes` | nav | abre | abre | sim |  |
| `/notificacoes/preferencias` | nav | abre | abre | sim |  |
| `/operacional/agua` | nav | abre | abre+escrita | sim |  |
| `/operacional/pragas` | nav | abre | abre+escrita | sim |  |
| `/operacional/tarefas` | nav | abre | abre+escrita | sim |  |
| `/operacional/simulador` | nav | abre | abre | sim |  |
| `/operacional/linha-do-tempo` | nav | abre | abre | sim |  |
| `/operacional/caixa` | nav | abre | abre | sim |  |
| `/operacional/notas` | nav | abre | abre+escrita | sim |  |
| `/operacional/romaneio` | nav | abre | abre+escrita | sim |  |
| `/operacional/equipe` | nav | abre | abre+escrita | sim |  |
| `/operacional/ciclo` | nav | abre | abre | sim |  |
| `/operacional/auditoria` | nav | abre | abre+escrita | sim |  |
| `/operacional/terminais` | nav | abre | abre+escrita | sim |  |
| `/operacional/voz` | nav | abre | abre | sim |  |
| `/financeiro` | url | abre | abre | sim |  |
| `/produtores` | url | bloqueado | redireciona | sim |  ->  |
| `/lotes/:lote` | url | abre | abre+escrita | sim |  |
| `/lotes/:lote/pesagem` | url | abre | abre | sim |  |
| `/operacional/caixa` | url | abre | abre | sim |  |
| `/admin/ia` | url | bloqueado | redireciona | sim |  ->  |
| `menu: Dispensar` | nav | abre | abre+escrita | sim |  |
| `menu: Início` | nav | abre | abre+escrita | sim |  |
| `menu: Tarefas` | nav | abre | abre+escrita | sim | #/operacional/tarefas |
| `menu: Cloro e caixa d'água` | nav | abre | abre+escrita | sim | #/operacional/agua |
| `menu: Pragas e roedores` | nav | abre | abre+escrita | sim | #/operacional/pragas |
| `menu: Linha do tempo do lote` | nav | abre | abre | sim | #/operacional/linha-do-tempo |
| `menu: Romaneio de entrega` | nav | abre | abre+escrita | sim | #/operacional/romaneio |
| `menu: Simulador do lote` | nav | abre | abre | sim | #/operacional/simulador |
| `menu: Caixa da propriedade` | nav | abre | abre | sim | #/operacional/caixa |
| `menu: Notas fiscais` | nav | abre | abre+escrita | sim | #/operacional/notas |
| `menu: Ciclo do galpão` | nav | abre | abre | sim | #/operacional/ciclo |
| `menu: Registro por voz` | nav | abre | abre | sim | #/operacional/voz |
| `menu: Auditoria sanitária (PDF)` | nav | abre | abre+escrita | sim | #/operacional/auditoria |
| `menu: Equipe` | nav | abre | abre+escrita | sim | #/operacional/equipe |
| `menu: Tablets e PIN` | nav | abre | abre+escrita | sim | #/operacional/terminais |
| `menu: Painel e comparativo` | nav | abre | abre | sim | #/painel |
| `menu: Relatórios` | nav | abre | abre | sim | #/relatorios |
| `menu: Assistente de IA` | nav | abre | abre | sim | #/ia/assistente |
| `menu: Financeiro` | nav | abre | abre | sim | #/financeiro |
| `menu: Configurações` | nav | abre | abre+escrita | sim | #/configuracoes |
| `menu: Privacidade` | nav | abre | abre | sim | #/privacidade |

## visualizadora (ana.visualizadora@granjex.dev)

| Rota | Modo | Esperado | Obtido | OK | Detalhe |
|---|---|---|---|---|---|
| `/login` | nav | bloqueado | redireciona | sim |  ->  |
| `/register` | nav | bloqueado | redireciona | sim |  ->  |
| `/forgot-password` | nav | bloqueado | redireciona | sim |  ->  |
| `/terminal` | nav | bloqueado | redireciona | sim |  ->  |
| `/` | nav | abre | abre+escrita | sim |  ->  |
| `/lotes/novo` | nav | abre | abre+escrita | sim |  |
| `/lotes/:lote` | nav | abre | abre | sim |  |
| `/lotes/:lote/pesagem` | nav | leitura | sem-acesso | sim |  |
| `/lotes/:lote/mortalidade` | nav | leitura | sem-acesso | sim |  |
| `/lotes/:lote/recebimento` | nav | leitura | sem-acesso | sim |  |
| `/lotes/:lote/consumo` | nav | leitura | sem-acesso | sim |  |
| `/lotes/:lote/agua` | nav | leitura | sem-acesso | sim |  |
| `/lotes/:lote/finalizar` | nav | leitura | sem-acesso | sim |  |
| `/chat` | nav | abre | abre | sim |  |
| `/chat/:lote` | nav | abre | abre | sim |  |
| `/checklist` | nav | abre | abre | sim |  |
| `/sanidade/vacinacoes` | nav | abre | abre | sim |  |
| `/sanidade/vacinacoes/nova?loteId=:lote` | nav | leitura | sem-acesso | sim |  |
| `/sanidade/medicamentos` | nav | abre | abre+escrita | sim |  |
| `/sanidade/medicamentos/novo?loteId=:lote` | nav | leitura | sem-acesso | sim |  |
| `/sanidade/visitantes` | nav | abre | abre | sim |  |
| `/sanidade/visitantes/novo?granjaId=:granja` | nav | leitura | sem-acesso | sim |  |
| `/sanidade/gta` | nav | abre | abre+escrita | sim |  |
| `/sanidade/vacinas-programadas` | nav | abre | abre | sim |  |
| `/sanidade/biosseguridade` | nav | abre | abre+escrita | sim |  |
| `/sanidade/trilha` | nav | abre | abre | sim |  |
| `/financeiro` | nav | abre | abre | sim |  |
| `/financeiro/custos` | nav | abre | abre | sim |  |
| `/financeiro/custos/novo?loteId=:lote` | nav | leitura | sem-acesso | sim |  |
| `/financeiro/remuneracao?loteId=:lote` | nav | leitura | sem-acesso | sim |  |
| `/relatorios` | nav | abre | abre | sim |  |
| `/relatorios/comparativo` | nav | abre | abre | sim |  |
| `/relatorios/pesagens?loteId=:lote` | nav | abre | abre | sim |  |
| `/relatorios/mortalidade?loteId=:lote` | nav | abre | abre | sim |  |
| `/relatorios/conversao?loteId=:lote` | nav | abre | abre | sim |  |
| `/relatorios/consumo?loteId=:lote` | nav | abre | abre | sim |  |
| `/ia/assistente` | nav | abre | abre | sim |  |
| `/ia/analise` | nav | abre | abre | sim |  |
| `/admin/ia` | nav | bloqueado | redireciona | sim |  ->  |
| `/lotes/:lote/whatsapp` | nav | leitura | sem-acesso | sim |  |
| `/lotes/:lote/ia-campo` | nav | abre | abre | sim |  |
| `/lotes/:lote/ia-campo/foto` | nav | leitura | sem-acesso | sim |  |
| `/lotes/:lote/ia-campo/audio` | nav | leitura | sem-acesso | sim |  |
| `/lotes/:lote/ia-campo/rotulagem` | nav | leitura | sem-acesso | sim |  |
| `/granjas/:granja/ia-campo` | nav | abre | abre | sim |  |
| `/iot` | nav | abre | abre | sim |  |
| `/iot/historico` | nav | abre | abre | sim |  |
| `/iot/config` | nav | abre | abre+escrita | sim |  |
| `/clima` | nav | abre | abre | sim |  |
| `/clima/mapa` | nav | abre | abre | sim |  |
| `/painel` | nav | abre | abre | sim |  |
| `/galpoes` | nav | abre | abre | sim |  |
| `/galpoes/:galpao` | nav | abre | abre | sim |  |
| `/granjas` | nav | abre | abre+escrita | sim |  |
| `/granjas/nova` | nav | abre | abre+escrita | sim |  |
| `/granjas/:granja` | nav | abre | abre+escrita | sim |  |
| `/granjas/:granja/galpoes/novo` | nav | leitura | sem-acesso | sim |  |
| `/granjas/:granja/editar` | nav | leitura | sem-acesso | sim |  |
| `/produtores` | nav | bloqueado | redireciona | sim |  ->  |
| `/configuracoes` | nav | abre | abre+escrita | sim |  |
| `/configuracoes/perfil` | nav | abre | abre+escrita | sim |  |
| `/privacidade` | nav | abre | abre | sim |  |
| `/privacidade/dados` | nav | abre | abre+escrita | sim |  |
| `/notificacoes` | nav | abre | abre | sim |  |
| `/notificacoes/preferencias` | nav | abre | abre | sim |  |
| `/operacional/agua` | nav | leitura | abre | sim |  |
| `/operacional/pragas` | nav | leitura | abre | sim |  |
| `/operacional/tarefas` | nav | leitura | abre | sim |  |
| `/operacional/simulador` | nav | abre | abre | sim |  |
| `/operacional/linha-do-tempo` | nav | abre | abre | sim |  |
| `/operacional/caixa` | nav | abre | abre | sim |  |
| `/operacional/notas` | nav | abre | abre | sim |  |
| `/operacional/romaneio` | nav | leitura | abre | sim |  |
| `/operacional/equipe` | nav | leitura | sem-acesso | sim |  |
| `/operacional/ciclo` | nav | abre | abre | sim |  |
| `/operacional/auditoria` | nav | abre | abre+escrita | sim |  |
| `/operacional/terminais` | nav | leitura | sem-acesso | sim |  |
| `/operacional/voz` | nav | leitura | abre | sim |  |
| `/financeiro` | url | abre | abre | sim |  |
| `/produtores` | url | bloqueado | redireciona | sim |  ->  |
| `/lotes/:lote` | url | abre | abre | sim |  |
| `/lotes/:lote/pesagem` | url | leitura | sem-acesso | sim |  |
| `/operacional/caixa` | url | abre | abre | sim |  |
| `/admin/ia` | url | bloqueado | redireciona | sim |  ->  |
| `menu: Dispensar` | nav | abre | abre+escrita | sim |  |
| `menu: Início` | nav | abre | abre+escrita | sim |  |
| `menu: Tarefas` | nav | abre | abre | sim | #/operacional/tarefas |
| `menu: Cloro e caixa d'água` | nav | abre | abre | sim | #/operacional/agua |
| `menu: Pragas e roedores` | nav | abre | abre | sim | #/operacional/pragas |
| `menu: Linha do tempo do lote` | nav | abre | abre | sim | #/operacional/linha-do-tempo |
| `menu: Romaneio de entrega` | nav | abre | abre | sim | #/operacional/romaneio |
| `menu: Simulador do lote` | nav | abre | abre | sim | #/operacional/simulador |
| `menu: Caixa da propriedade` | nav | abre | abre | sim | #/operacional/caixa |
| `menu: Notas fiscais` | nav | abre | abre | sim | #/operacional/notas |
| `menu: Ciclo do galpão` | nav | abre | abre | sim | #/operacional/ciclo |
| `menu: Registro por voz` | nav | abre | abre | sim | #/operacional/voz |
| `menu: Auditoria sanitária (PDF)` | nav | abre | abre+escrita | sim | #/operacional/auditoria |
| `menu: Equipe` | nav | abre | sem-acesso | sim | #/operacional/equipe |
| `menu: Tablets e PIN` | nav | abre | sem-acesso | sim | #/operacional/terminais |
| `menu: Painel e comparativo` | nav | abre | abre | sim | #/painel |
| `menu: Relatórios` | nav | abre | abre | sim | #/relatorios |
| `menu: Assistente de IA` | nav | abre | abre | sim | #/ia/assistente |
| `menu: Financeiro` | nav | abre | abre | sim | #/financeiro |
| `menu: Configurações` | nav | abre | abre+escrita | sim | #/configuracoes |
| `menu: Privacidade` | nav | abre | abre | sim | #/privacidade |
