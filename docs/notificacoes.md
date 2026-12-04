# Notificacoes do eGranja (D42)

Toda notificacao a um usuario passa por um unico service, `internal/notificacao`.
Nenhum pacote fala direto com ntfy, SMTP ou WebSocket para avisar alguem.

## O que acontece numa notificacao

1. **Central in-app (sempre):** grava uma linha em `notificacoes`.
2. **Tempo real:** se o usuario estiver com o app aberto, recebe pelo WebSocket
   `/ws/usuario` o frame `{"type":"notificacao","data":{...}}`.
3. **Push (ntfy) e e-mail (SMTP):** conforme as preferencias do usuario para o
   tipo (tabela `notificacao_preferencias`; sem linha = padrao do tipo). A entrega
   e assincrona; o resultado fica em `push_status` e `email_status`
   (`desligado`, `pendente`, `enviado`, `falha`).

## Como usar (backend)

O service esta em `Server.Notificacoes` (`*notificacao.Service`). Nos services,
dependa da interface `service.Notificador` (`internal/service/notificacao_service.go`).

```go
import "github.com/FBSNSOUSA/egranja/backend/internal/notificacao"

// Um usuario:
_, err := notif.Enviar(ctx, usuarioID, notificacao.TipoSanidade,
    "Vacina amanha", "Lote 12: Gumboro (D14) programada para amanha.",
    map[string]interface{}{"lote_id": loteID.String(), "rota": "/lotes/" + loteID.String()})

// Todos que acompanham uma granja (dono, colaboradores e tecnicos vinculados):
err = notif.EnviarParaGranja(ctx, granjaID, notificacao.Mensagem{
    Tipo: notificacao.TipoAlertaZootecnico, Titulo: "Mortalidade acima do esperado",
    Corpo: "Galpao 2: 0,9% em 24 h.", Dados: map[string]interface{}{"lote_id": id.String()},
})

// Todos do lote, menos quem originou o evento:
err = notif.EnviarParaLote(ctx, loteID, remetenteID, msg)
```

Regras:

- `Dados` vai no JSON da notificacao e no push. **Sem dado pessoal** (LGPD):
  use IDs e a chave `rota` (caminho do app aberto ao tocar, ex.: `/chat/<lote>`).
- `Prioridade` e opcional (`baixa`, `normal`, `alta`, `critica`); vazio usa o padrao do tipo.
- Um tipo novo entra em `internal/notificacao/tipos.go` (`Padroes` e
  `TiposOrdenados`), com rotulo pt-BR e canais padrao. Tipo desconhecido usa o
  padrao de `sistema`.
- Erros de push ou e-mail nao voltam para quem chamou (so a gravacao in-app).

| Tipo | Padrao | Prioridade |
|---|---|---|
| `alerta_iot` | push | critica |
| `alerta_zootecnico`, `alerta_clima`, `sensor_offline` | push | alta |
| `sanidade`, `chat_solicitacao` | push + e-mail | alta |
| `chat_mensagem` | push | normal |
| `conta` | e-mail | normal |
| `ia`, `whatsapp`, `sistema` | so in-app | baixa/normal |

## API para o app

| Rota | Uso |
|---|---|
| `GET /api/v1/notificacoes?nao_lidas=true&page=&page_size=` | Central (paginada) |
| `GET /api/v1/notificacoes/nao-lidas` | `{"nao_lidas": n}` para o badge |
| `PATCH /api/v1/notificacoes/:id/lida` | Marca uma (so do proprio usuario; outra = 404) |
| `POST /api/v1/notificacoes/lidas` | Marca todas |
| `GET/PUT /api/v1/notificacoes/preferencias` | `{"preferencias":[{"tipo","push","email"}]}` + `push_disponivel`, `email_disponivel` |
| `POST /api/v1/notificacoes/push/assinatura` | Emite `{servidor_url, topico, token, expira_em}` |
| `DELETE /api/v1/notificacoes/push/assinatura` | Revoga (logout do aparelho) |
| `POST /api/v1/ws/ticket` + `GET /ws/usuario?ticket=` | Notificacoes ao vivo |

## Push com ntfy em deny-all

O ntfy sobe com `NTFY_AUTH_DEFAULT_ACCESS=deny-all`. So o usuario publicador do
backend (`NTFY_USER`, papel admin) publica. Para cada usuario do eGranja o backend:

1. cria um topico impossivel de adivinhar (`egr-<22 caracteres>`), estavel;
2. cria um usuario ntfy `egr-u-<id>` com permissao **so-leitura** nesse topico;
3. emite um token desse usuario (90 dias) e o devolve ao app. O token nao e guardado.

Chamar a assinatura de novo recria o usuario ntfy: o token antigo deixa de valer.
O app assina `wss://<servidor>/<topico>/ws?auth=<base64url("Bearer <token>")>`
(ou `GET /<topico>/json` com `Authorization: Bearer`). Ninguem mais le o topico.

- **Web:** o app mantem a assinatura aberta e mostra a notificacao do navegador
  (Notification API) quando a aba esta em segundo plano.
- **Android:** com o app aberto, a assinatura funciona igual. Para receber com o
  app fechado sem FCM, o produtor instala o app ntfy (F-Droid/Play) e assina o
  mesmo topico com o token (a tela de preferencias mostra servidor, topico e token).
  UnifiedPush embutido no app fica como evolucao.
- **iOS:** push em segundo plano exige APNs (D42/D04), documentado para o futuro.

## E-mail

SMTP generico (`SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASS`, `SMTP_FROM`),
com STARTTLS quando o servidor oferece. No compose de dev o backend usa o
**Mailpit** (`mailpit:1025`); os e-mails aparecem em http://127.0.0.1:18025.
O e-mail de redefinicao de senha tambem passa por aqui.

## Escala (D46)

O hub do WebSocket e o debounce dos alertas IoT vivem em memoria: o backend roda
com 1 replica. Para mais replicas, troque o fan-out do hub por PG `LISTEN/NOTIFY`
(canais `ws_usuario_<id>`, `ws_lote_<id>`, `ws_galpao_<id>`) ou Redis Pub/Sub;
o scheduler ja usa lock de lider (`pg_try_advisory_lock`).
