# Credenciais de teste (somente desenvolvimento)

> **Atenção:** estas contas e senhas são públicas e servem **apenas** para desenvolvimento local e testes automatizados (E2E). Elas não existem nas migrations: são criadas pelo comando `cmd/seed`, que se recusa a rodar sem `APP_ENV=development` (D14). Nunca rode o seed em homologação ou produção.

## Endereços do ambiente (`make up PROFILES=inference`)

| Serviço | URL | Observação |
|---|---|---|
| App (Flutter web) | http://localhost:18000 | build com `E2E=true` (semântica ligada) |
| API | http://localhost:18080 | `/health`, `/ready`, `/api/v1` (também em `:18000/api/v1`, pelo nginx) |
| Mailpit (e-mails de dev) | http://127.0.0.1:18025 | esqueci/redefinir senha, notificações por e-mail |
| MinIO console | http://localhost:19001 | login `MINIO_ROOT_USER` / `MINIO_ROOT_PASSWORD` do `.env` |
| ntfy (push) | http://localhost:18090 | tópicos protegidos (usuário/senha do `.env`) |
| inference (IA de campo) | http://localhost:18086 | `/health`; perfil `inference` |
| PostgreSQL | localhost:15432 | db/usuário/senha do `.env` |

## Como criar

Com o banco migrado (`go run ./cmd/migrate up` ou o serviço `migrate` do compose):

```sh
cd backend
APP_ENV=development DATABASE_URL=postgres://... go run ./cmd/seed
# no compose (imagem do backend): /app/egranja-seed   (make seed-dev)
```

O seed é idempotente: se a conta admin já existir, ele não faz nada.

## Contas

O login é o e-mail (sem diferenciar maiúsculas e minúsculas).

| Papel | Nome | Login (e-mail) | Senha | O que pode fazer |
|---|---|---|---|---|
| Admin da plataforma | Administradora Granjex | `admin@granjex.dev` | `Admin@Dev2026` | `/api/v1/admin/*`: cadastrar, editar e desativar técnicos e vinculá-los a produtores. Não vê dados das granjas. |
| Produtor A | João Produtor | `joao.produtor@granjex.dev` | `Produtor1@Dev2026` | Dono da Granja Boa Vista (Chapecó-SC): tudo na granja, galpões e lotes. |
| Produtor B | Maria Produtora | `maria.produtora@granjex.dev` | `Produtor2@Dev2026` | Dona da Granja Santa Rita (Concórdia-SC). Não vê nada do produtor A (usada nos testes de acesso indevido). |
| Técnico vinculado | Carlos Técnico | `carlos.tecnico@granjex.dev` | `Tecnico@Dev2026` | Vinculado ao produtor A: lê tudo da Granja Boa Vista, conversa no chat e usa a IA. Não registra dados. |
| Colaboradora visualizadora | Ana Visualizadora | `ana.visualizadora@granjex.dev` | `Visual@Dev2026` | Visualizadora da Granja Boa Vista: só lê. Qualquer escrita retorna 403. |
| Operador | Pedro Operador | `pedro.operador@granjex.dev` | `Operador@Dev2026` | Papel `operador` na Granja Boa Vista: registra o dia a dia, sem custos nem configuração. **PIN do terminal: `2468`**. |
| Técnica veterinária | Dra. Vera Veterinária | `vera.veterinaria@granjex.dev` | `Vet@Dev2026` | Técnica vinculada ao produtor A, com habilitação de veterinário (`usuarios.habilitacao = 'veterinario'`): rotula capturas da IA de campo como veterinária. |

### Contas, cooperados e cobrança (Granjex, D80–D89, D97–D100)

Criadas por `seed.RunContas`, que roda sempre no fim do `cmd/seed` e é idempotente: não faz nada se a conta da técnica já existir.

| Papel | Nome | Login (e-mail) | Senha | Situação |
|---|---|---|---|---|
| Técnica com cooperados | Tânia Técnica | `tania.tecnica@granjex.dev` | `Tecnica@Dev2026` | Cadastrou dois cooperados (Rui e Lia), com acesso de gestão. É membro técnica da Cooperativa Vale Verde. |
| Cooperado ativo | Rui Cooperado | `rui.cooperado@granjex.dev` | `Cooperado@Dev2026` | Dono da Granja Recanto do Sol (Seara-SC, 3 galpões). Aceitou o convite e é patrocinado pela cooperativa. |
| Cooperada com convite pendente | Lia Convidada | `lia.convidada@granjex.dev` | (sem senha: entra pelo convite) | Sítio Água Boa (Xavantina-SC, 2 galpões). Em teste no plano Até 5. Convite: `http://localhost:18000/#/convite/dev-convite-lia-granjex-0001` |
| Gestora de organização | Olga Gestora | `olga.gestora@granjex.dev` | `Gestora@Dev2026` | Gestora da Cooperativa Vale Verde (CNPJ 11.222.333/0001-81). A assinatura da cooperativa está ativa no plano Até 5 (boleto), com uma fatura pendente. |
| Produtor inadimplente | Beto Inadimplente | `beto.inadimplente@granjex.dev` | `Produtor3@Dev2026` | Granja Morro Alto (Videira-SC, 1 galpão). Fatura vencida há 20 dias: a escrita está bloqueada (402 `ESCRITA_BLOQUEADA`), mas leitura e exportação funcionam. |

Situação das contas antigas: João está com assinatura ativa no plano Até 5 e faturas pagas. Maria está em teste no plano Até 2, com 9 dias restantes.

**Cobrança no desenvolvimento:**

- Com `ASAAS_API_KEY` vazio, o gateway fake fica ativo e não acessa a rede.
- O token do webhook fake é `dev-webhook-token-granjex`, enviado no cabeçalho `asaas-access-token` em `POST /api/v1/cobranca/webhooks/fake`.
- Para simular o pagamento de uma fatura (só em desenvolvimento), chame `POST /api/v1/cobranca/dev/faturas/{id}/pagar` com um usuário que possa ver a fatura (o pagador, o gestor da organização ou o admin).
- Para usar o sandbox do Asaas, preencha `ASAAS_API_KEY` com a chave do sandbox e `ASAAS_WEBHOOK_TOKEN`. A URL de produção é recusada fora de `APP_ENV=production`.

### Terminal (tablet do galpão)

| Item | Valor |
|---|---|
| Tablet cadastrado | `Tablet Aviário 1` (Aviário 1 da Granja Boa Vista) |
| Chave do dispositivo (campo "Chave do dispositivo" em `/#/terminal`) | `dev-terminal-key-aviario1-0001` |
| Operador e PIN | Pedro Operador, PIN `2468` (5 erros seguidos bloqueiam por 15 min) |

### Provedor de IA

O provedor `Mock (desenvolvimento)` nasce ativo em `APP_ENV=development` (primeiro em todas as capacidades), então o assistente, a análise e o registro por voz respondem sem chave externa. Cadastre outros em Administração > Provedores de IA (conta admin).

Com `GEMINI_API_KEY` no `.env`, o primeiro boot também cria o provedor `Gemini (migrado do .env)`, em segundo lugar. A suíte E2E espera o mock em primeiro (respostas simuladas). Para usar o Gemini à mão depois do `seed-dev` e da E2E, rode `sh scripts/dev.sh ia-gemini-primeiro`: ele põe o Gemini em primeiro e o mock em seguida em `text`, `vision`, `audio` e `embeddings` (a chave nunca é impressa).

## Como rodar os testes de uso humano (E2E)

```sh
sh scripts/dev.sh seed-dev            # só se o banco ainda não tiver o seed
sh scripts/dev.sh e2e                 # sobe/rebuilda o web com E2E=true e roda a suíte inteira
E2E_ARGS="tests/01-auth.spec.ts -g logout" sh scripts/dev.sh e2e   # só um arquivo/teste
E2E_WORKERS=1 sh scripts/dev.sh e2e   # sem paralelismo
```

A suíte (`e2e/`, Playwright, Apache-2.0) roda num container `mcr.microsoft.com/playwright` que compartilha a rede do `flutter-web`. Relatório HTML com screenshots por passo: `e2e/playwright-report/index.html` (abra com `npx playwright show-report e2e/playwright-report`). Os testes criam as próprias contas quando precisam alterar dados (cadastro, exclusão de conta, lote novo) e só leem o seed nas telas de indicadores.

## Dados de exemplo

| Item | Detalhe |
|---|---|
| Granja Boa Vista (produtor A) | Aviário 1 (túnel) e Aviário 2 (dark house), ambos com GPS, orientação e dimensões |
| Granja Santa Rita (produtor B) | Aviário Principal (convencional), com GPS |
| Lote ativo de A (Aviário 1) | Cobb 500, misto, 25.000 aves, alojado há 24 dias. Registros diários de mortalidade (com causa), ração, água, ambiência e checklist. Pesagens **ave a ave** (50 aves) nos dias 7, 14, 21 e 24. Três entregas de ração, vacinação, custo, destinatário de WhatsApp, visitante, conversa produtor–técnico e evento de alojamento na trilha de auditoria. |
| Lote finalizado de A (Aviário 2) | Ross 308, machos, 26.000 aves, 42 dias de registros, finalizado com aves e peso entregues |
| Lote ativo de B | Ross 308, fêmeas, 20.000 aves, 10 dias de registros |

## Sessão (D12)

- `POST /api/v1/auth/login` devolve `access_token` (JWT, 30 min) e `refresh_token` (opaco, 30 dias).
- `POST /api/v1/auth/refresh` troca o refresh por um novo par. O anterior deixa de valer; reapresentá-lo revoga a sessão inteira.
- `POST /api/v1/auth/logout` (com Bearer) revoga a sessão do `refresh_token` informado, ou todas com `"todas": true`.
- WebSocket: `POST /api/v1/ws/ticket` (com Bearer) devolve um ticket de uso único válido por 30 s; conecte em `/ws/lotes/{id}?ticket=...`.
- Cinco senhas erradas seguidas bloqueiam o login da conta por 15 minutos (`429 ACCOUNT_LOCKED`).
