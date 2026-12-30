# Sync offline-first do Granjex

Este documento descreve o protocolo de sincronização entre o app Flutter e o backend Go (pacote P2-B, decisões D30–D33) e o passo a passo para tornar uma entidade nova sincronizável. Está escrito para quem vai mexer no sync, como o P3-D.

## 1. Visão geral

```
Tela ──► Notifier ──► SyncedRecords ──► LocalStore (Drift)
                                         ├─ local_records   (cópia local, JSON do protocolo)
                                         └─ sync_outbox     (fila: op_id, retry, recusa)
                         SyncService (motor) ──► POST /api/v1/sync/push
                                               ◄── GET  /api/v1/sync/pull?cursor=
```

- **As telas leem e gravam sempre no aparelho.** Gravar é uma transação Drift que escreve o registro e a operação na fila juntos. A resposta "salvo" só sai depois disso, e o envio acontece em segundo plano.
- **O id é o UUID v4 gerado no aparelho** e vale como definitivo no servidor. Não há remapeamento de id, então um lote criado offline já recebe pesagens e mortalidades (SYNC-007).
- **Cada operação tem `op_id` (UUID v4).** O servidor aplica cada `op_id` uma vez só (`sync_ops.op_id` é PK), e o reenvio depois de um timeout responde `duplicate`.
- **O relógio é o do servidor.** `updated_at` é gravado por trigger com `clock_timestamp()` em todo INSERT e UPDATE, e o cliente nunca o define. É a base do cursor do pull e da detecção de conflito.
- **Exclusão vira tombstone.** `deleted_at` é preenchido, a linha some da API REST (por `gorm.DeletedAt` nos models) e o pull a entrega como `deleted: true`.

## 2. Push: `POST /api/v1/sync/push`

Pedido (no máximo 200 operações; acima disso a resposta é `413`):

```json
{
  "device_id": "uuid do aparelho (opcional, vai para o log de conflitos)",
  "ops": [
    {
      "op_id": "uuid v4 novo por operação",
      "entity": "mortalidade",
      "action": "upsert",
      "id": "uuid v4 do registro",
      "base_version": "2026-12-03T10:00:00.123456+00:00",
      "client_ts": "2026-12-03T09:59:58Z",
      "payload": { "lote_id": "…", "data": "2026-12-03", "quantidade": 3, "causa": "Refugo" }
    }
  ]
}
```

- `action`: `upsert`, que cria quando o id não existe e edita quando existe, ou `delete`.
- `base_version`: o `updated_at` do servidor que o aparelho conhecia. Fica ausente na criação.
- `payload`: os campos da entidade com os nomes das colunas do servidor. O pai (`lote_id`, `galpao_id`…) é obrigatório na criação e não pode mudar numa edição (`PAI_IMUTAVEL`).
- `client_ts` serve só para auditoria. Nunca decide conflito.

Resposta `200` com um resultado por operação, na mesma ordem:

```json
{ "data": { "results": [
  { "op_id": "…", "entity": "mortalidade", "id": "…", "status": "applied",
    "conflict": false, "server_version": "2026-12-03T10:00:01.5+00:00",
    "record": { "id": "…", "lote_id": "…", "quantidade": 3, "updated_at": "…", "deleted_at": null, "op_id": "…" } }
], "server_time": "…" } }
```

| status | significado | o que o app faz |
|---|---|---|
| `applied` | aplicada agora. Com `conflict: true`, houve edição concorrente resolvida por LWW e registrada | tira da fila e grava `record` como versão do servidor |
| `duplicate` | `op_id` já aplicado (reenvio), nada foi gravado de novo | igual a `applied` |
| `rejected` | recusa **permanente** (`error.code`: `VALIDATION_ERROR`, `NOT_FOUND`, `FORBIDDEN`, `PAI_IMUTAVEL`, `REGISTRO_EXCLUIDO`, `LOTE_FINALIZADO`, `EXCLUSAO_NAO_PERMITIDA`, `ENTIDADE_SOMENTE_LEITURA`, `ENTIDADE_DESCONHECIDA`, `OP_ID_REUTILIZADO`) | marca o registro com erro, mostra em "Pendências" e só sai com descarte confirmado pelo usuário. `REGISTRO_EXCLUIDO` (e `NOT_FOUND` num `delete`) segue o servidor e apaga a cópia local |
| `error` | falha transitória do servidor | volta para a fila com backoff |

Uma operação recusada **não** fica registrada em `sync_ops`. Corrigida no aparelho e reenviada com o mesmo `op_id`, ela é avaliada de novo.

### Regras do servidor

- **Transação por operação.** As operações são aplicadas em ordem, e a falha de uma não desfaz as anteriores.
- **Autorização por objeto em cada item (SEC-022).** O service chama `internal/authz` com `Write` no pai *atual* da linha: lote para os registros diários, galpão para o lote. Quem não lê o pai recebe `NOT_FOUND`; quem lê mas não escreve (técnico, visualizador) recebe `FORBIDDEN`. A checagem vem antes de qualquer outra resposta, para não revelar se um registro alheio existe. Um `op_id` de outro usuário responde `OP_ID_REUTILIZADO`, sem dados.
- **Registros diários somam (D31).** Dois aparelhos que registram mortalidade, ração ou água do mesmo dia criam dois registros com ids diferentes, e o total soma.
- **Edição concorrente: "último a escrever vence" pelo relógio do servidor (D31).** Se a linha mudou depois de `base_version`, ou se `base_version` faltou numa edição, a operação é aplicada e a versão sobrescrita vai para `sync_conflicts` (`resolution = 'lww'`), com `overwritten`, `incoming`, `device_id` e as duas versões.
- **Checklist é um por lote e dia** (`UNIQUE (lote_id, data)`). Se outro aparelho já criou o do dia com outro id, os itens do envio vencem, o conflito vai para o log (`merge_mesmo_dia`) e o resultado traz o **id do servidor**. O app troca o id local, inclusive nas operações ainda na fila. A data de um checklist existente não muda.
- **Tombstone é definitivo.** `upsert` sobre registro excluído é recusado com `REGISTRO_EXCLUIDO` e o `record` do tombstone. Excluir de novo é idempotente.
- **Lote:** o sync cria o lote (com `usuario_id` igual ao do dono da granja, mesmo quando um editor cria) e edita os dados básicos enquanto ele está `ativo`. A finalização continua na rota REST, e o lote não é excluído pelo sync. Na criação vale o vazio sanitário (I1): se o ciclo do galpão foi iniciado e o vazio não terminou na data de alojamento, a operação é recusada com `VAZIO_SANITARIO_EM_ANDAMENTO`, a menos que o payload traga `vazio_justificativa` (mínimo de 10 caracteres), que fica registrada no ciclo.
- **Regras de domínio do P2-A valem no push** (as mesmas da rota REST, pelo `IndicadoresService`): lote ativo (`LOTE_FINALIZADO`, inclusive no `delete`), data entre o alojamento e hoje no fuso da granja (`DATA_FORA_DO_LOTE`), baixas que não passam das aves vivas, com lock no lote (`MORTALIDADE_EXCEDE_AVES_VIVAS`), causa da lista única (`CAUSA_MORTALIDADE_INVALIDA`) e `sobra_final` só pelo fechamento. Todas viram `rejected` com o código e os `details` da REST.
- **Pesagem em gramas (D24):** o payload é o do `POST /lotes/:id/pesagens`: `pesos_g` (ave a ave, inteiros) **ou** `items` com `quantidade` e `peso_g` (em grupo), mais `metodo` opcional. O servidor calcula totais, `metodo`, `cv_pct` e `uniformidade_pct` (`PESAGEM_INVALIDA` para peso fora de 20–6000 g por ave). O `record` traz `peso_total_g`, `peso_medio_g` e itens com `peso_g`/`peso_medio_g`.
- **Fotos do checklist:** cada item guarda `midia_id` (mídia ativa do contexto `checklist` do mesmo lote), nunca a URL pré-assinada, que expira.
- **Restrições do banco** (CHECK, FK, UNIQUE, tipo) viram `rejected / VALIDATION_ERROR` com o nome da constraint. Reenviar não resolveria.
- **Rastreabilidade:** a criação de lote, pesagem e mortalidade registra o mesmo evento que a rota REST registra, depois do commit.

## 3. Pull: `GET /api/v1/sync/pull?cursor=&limit=`

```json
{ "data": {
  "changes": [
    { "entity": "lote", "id": "…", "deleted": false, "updated_at": "…", "record": { … } },
    { "entity": "consumo_agua", "id": "…", "deleted": true, "updated_at": "…" }
  ],
  "cursor": "opaco", "has_more": false,
  "granjas": ["uuid", "…"], "server_time": "…"
} }
```

- **Sem `cursor`:** carga completa, sem tombstones. **Com `cursor`:** delta desde ele, com tombstones.
- O cursor é `(updated_at, entity, id)` da última mudança entregue, uma ordem total que permite paginar (`limit`: padrão 500, máximo 1000; `has_more` indica outra página). Um cursor ilegível responde `400 CURSOR_INVALIDO`, e o app refaz a carga completa.
- **Escopo:** só as linhas das granjas que o usuário lê (dono, colaborador ativo ou técnico ativo vinculado ao dono, com a mesma regra de `internal/authz`). O admin não recebe dados de granjas (D10).
- `granjas` lista as granjas visíveis. O app apaga do aparelho o que pertence a granjas que saíram da lista (vínculo removido), exceto registros com envio pendente.
- **Janela de assentamento:** o pull só entrega linhas com `updated_at` mais antigo que `now() - SyncPullSettle` (2 s). Uma transação que ainda não confirmou pode ter `updated_at` menor que outra já confirmada, e o cursor não pode passar por cima dela. Isso cobre transações mais curtas que a janela; as do sync e da API REST são curtas.
- O formato de `record` é `to_jsonb` da linha, com as colunas do servidor, mais campos derivados por entidade: `items` na pesagem, `galpao_nome` no lote, `tipo_racao_nome` no recebimento e `porcentagem_conclusao` no checklist. É o mesmo formato do `record` no push.

## 4. Entidades sincronizáveis

| entity | tabela | pai | push | delete |
|---|---|---|---|---|
| `granja` | granjas | (raiz) | não, só pull | não |
| `galpao` | galpaos | granja (`granja_id`) | não, só pull | não |
| `lote` | lotes | galpão (`galpao_id`) | sim | não |
| `pesagem` | pesagens (+ itens) | lote | sim (substitui os itens) | sim |
| `mortalidade` | mortalidades | lote | sim (`tipo_baixa` natural ou eliminado, D110) | sim |
| `recebimento_racao` | feed_receipts | lote | sim (movimento de ração, D112: `movimento`, `tipo_racao_id` ou `tipo_racao_nome`, NF, contraparte) | sim |
| `consumo_racao` | feed_consumptions | lote | sim (`tipo_racao_id` opcional) | sim |
| `consumo_agua` | water_consumptions | lote | sim (litros ou `leitura_hidrometro_m3` + `lido_em`; consumo derivado e recalculado no servidor, D118) | sim (recalcula a leitura seguinte) |
| `ambiencia` | registros_ambientais | lote | sim (registro de campo: operador também, D123) | sim |
| `checklist` | checklists | lote | sim (um por dia) | não |
| `medicao_cloro` | medicoes_cloro | galpão | sim (`ph` e `acao_corretiva`, D120; avalia o alerta de cloro e pH) | sim |
| `higienizacao_caixa` | higienizacoes_caixa | galpão | sim | sim |
| `ponto_praga` | pontos_controle_pragas | galpão | sim | sim |
| `inspecao_praga` | inspecoes_pragas | galpão (`ponto_id` no payload) | sim | sim |
| `tarefa` | tarefas | granja | sim (operador só conclui) | sim |
| `romaneio` | romaneios | lote | sim | sim |
| `lote_origem` | lote_origens | lote | sim (ação Write, D103) | sim |
| `lote_recebimento` | lote_recebimentos | lote | sim (ação Write, D108) | sim |
| `vacinacao` | vacinacoes | lote | sim (ação Write, D105) | sim |
| `gta` | gtas | lote | sim (ação Write, D106) | sim |
| `retirada_aves` | retiradas_aves | lote | sim (consumo próprio, D113) | sim |
| `medicamento` | medicamentos | lote | sim (registro de campo: operador também; campos da ficha, D121) | sim (sai da carência) |
| `produto_quimico` | produtos_quimicos | lote | sim (registro de campo, D122) | sim |
| `acao_ambiente` | acoes_ambiente | lote | sim (registro de campo; X da grade dia × equipamento, D124) | sim |
| `visita_tecnica` | visitas_tecnicas (+ `visita_avaliacoes`, `visita_midias`) | lote | sim (ação **Visita**: técnico vinculado mesmo com acesso "leitura", D129; `avaliacoes` e `midia_ids` substituem a lista; idade gravada no servidor; `visto` + `visto_em`; a criação grava o card no chat, D128) | sim (só sem visto) |
| `orientacao_tecnica` | orientacoes_tecnicas | lote | sim (autoriza a leitura e confere o papel: quem registra visita cria e edita, com `gerar_tarefa` uma vez; dono e editor só mandam `ciente`, D130) | sim (só quem registra visita) |

As entidades do P3-D (`internal/operacional/sync.go`) se registram com `SyncService.Register` e usam `Registro: true`, de modo que o papel `operador` também grava. Financeiro (caixa, NF-e, simulações) não entra no sync.

A ação exigida no lote pai é `Registro` por padrão; `SyncEntity.ComAcaoLote(acao)` troca (a visita técnica pede `authz.Visita`; a orientação pede `authz.Read` e confere o papel no `Upsert`). `ApplyCtx.DepoisDoCommit(f)` agenda um efeito para depois da gravação (o card da visita ao vivo no chat; o aviso "envie a ficha neste caminhão" no primeiro `romaneio`, D132).

O estado da ficha e a ciência do fechamento (`/lotes/:id/fechamento/...`, D132, D133) não entram no sync: precisam de sinal.

## 5. O app (Flutter)

- `lib/core/database/app_database.dart`: tabelas `local_records` (PK `usuario_id, entity, id`), `sync_outbox` e `sync_meta`, com schema v2. O banco é separado por usuário, e o logout apaga os dados do usuário (SYNC-011).
- `lib/core/database/local_store.dart`: `saveLocal`/`deleteLocal` (registro + fila na mesma transação; uma edição ainda não enviada reaproveita a operação e o `op_id`), `applyServerRecord` (a versão do servidor não sobrescreve uma edição local pendente), `applyTombstone`, `rejectOp`, `discardOp`, `purgeOutsideGranjas`.
- `lib/core/sync/sync_service.dart`: o motor.
  - **Ordem causal.** Pai antes de filho; uma operação presa (em backoff ou recusada) bloqueia as seguintes do mesmo registro e as dos filhos.
  - **Backoff.** 5 s, 10 s, 20 s… até 15 min, com ±20% de variação.
  - **Erros.** `401` para e espera o novo login, sem perder nada. Um `4xx` no envio inteiro é recusa.
  - **Ciclo.** Push primeiro, pull depois.
  - **Concorrência.** Chamadas simultâneas compartilham o mesmo ciclo.
- `lib/core/sync/sync_state.dart`: `syncProvider` dispara o sync quando a rede volta, quando o app volta ao primeiro plano, num timer de 30 s com pendências (ou 5 min sem), depois de cada gravação (com debounce) e no "Forçar sincronização". Expõe `pendingCount`, `rejectedCount`, `lastSync` e `syncError` para o banner, as configurações e o logout.
- `lib/core/sync/synced_records.dart`: fachada das features. Os mapas trazem `sync_status` (`synced`, `pending` ou `error`).
- `lib/core/sync/pendencias_sheet.dart`: lista da fila com "Enviar agora" e "Descartar" (com confirmação).
- `lib/core/sync/logout_flow.dart` (D32): com pendências, o app tenta enviar; se sobrar algo, a saída exige marcar "Entendo que esses registros serão perdidos" e tocar em "Descartar e sair".
- **Web (D33):** o mesmo código roda sobre o Drift web (`sqlite3.wasm` + `drift_worker.js`). O offline é "melhor esforço": depende do armazenamento do navegador.

## 6. Passo a passo: tornar uma entidade sincronizável

Exemplo: `pragas` (P3-D, L4), filha de galpão.

### Backend

1. **Migration** na faixa do seu pacote. A tabela precisa de:
   - `id UUID PRIMARY KEY`, sem depender do default: o id vem do aparelho;
   - a coluna do pai, com FK;
   - `updated_at TIMESTAMPTZ NOT NULL DEFAULT now()`, `deleted_at TIMESTAMPTZ` e `op_id UUID UNIQUE`;
   - `CREATE INDEX idx_<tabela>_sync ON <tabela> (updated_at, id)`;
   - `CREATE TRIGGER tr_<tabela>_sync_touch BEFORE INSERT OR UPDATE ON <tabela> FOR EACH ROW EXECUTE FUNCTION sync_touch()`. A função vem da migration 000200. Não use `update_updated_at_column` numa tabela sincronizável.
2. **Model:** se a API REST também lê a tabela, adicione `DeletedAt gorm.DeletedAt \`gorm:"column:deleted_at" json:"-"\`` para que ela não liste tombstones.
3. **Registro:** em `backend/internal/service/sync_entities.go`, dentro de `DefaultSyncRegistry`:
   ```go
   r.Register(SyncEntity{
       Name: "praga", Table: "pragas", Parent: SyncParentGalpao, ParentColumn: "galpao_id",
       Deletable: true, Upsert: upsertPraga,
       // RecordSQL opcional: to_jsonb(x) || jsonb_build_object(...)
   })
   ```
   `upsertPraga(a *ApplyCtx) error`:
   - decodifica e valida com `a.Decode(&payload)`, usando tags `validate`;
   - quando `a.Exists` é falso, faz `INSERT` com `a.ID`, `a.ParentID` e `op_id = a.OpID`;
   - quando é verdadeiro, faz `UPDATE ... SET ..., op_id = a.OpID WHERE id = a.ID`;
   - usa `a.Reject(code, msg)` para recusas de regra de negócio e `a.Event(...)` para a rastreabilidade.

   O pai já chega autorizado (`a.Galpao` ou `a.Lote`): **não** chame authz de novo. Se o pai for um tipo novo (ex.: filha de granja), use `SyncParentGranja`.
4. **Testes:** acrescente casos em `backend/internal/server/sync_test.go`: criação, edição com `base_version`, delete com tombstone no pull e BOLA (produtor B, técnico, visualizador).

### App

5. Em `flutter_app/lib/core/sync/sync_entities.dart`, acrescente o nome em `SyncEntity` e a coluna do pai em `kSyncParentField`. Se a entidade for filha de lote, ela entra sozinha na purga por escopo. Se tiver outro pai, revise `purgeOutsideGranjas`.
6. **Não é preciso criar tabela no Drift.** Na feature, use `ref.watch(syncedRecordsProvider)`:
   - lista: `repo.watch('praga', parentId: galpaoId)` ou `repo.list(...)`, convertendo com o `fromJson` da entidade;
   - gravação: `repo.save(entity: 'praga', id: repo.newId(), record: {...registro completo para a tela}, payload: {...campos do servidor, com o pai})`;
   - exclusão: `repo.delete('praga', id)`;
   - mensagem: `msgSalvoNoAparelho('Registro salvo')`. Nunca diga "sucesso" antes do envio.
7. Acrescente o rótulo em `rotuloEntidade` (`pendencias_sheet.dart`).
8. **Testes:** teste do notifier com `memoryDb()` e `testRepo()` (`test/helpers/offline_test_helpers.dart`), conferindo o payload na fila.

## 7. Limites conhecidos

- **Arquivos (fotos, áudio)** não passam pela fila JSON: o upload é do P2-C (IA-007/IA-017). O registro sincroniza só o `midia_id` depois do upload; a URL sai de `GET /midias/{id}` na hora de exibir.
- `sync_ops` e `sync_conflicts` crescem sem limite. A retenção (ex.: 90 dias) fica para o job de expurgo (P2-E/P2-C).
- Revogar acesso não apaga do aparelho os registros com envio pendente daquela granja, e esses envios serão recusados com `NOT_FOUND`.
