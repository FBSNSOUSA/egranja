# Credenciais de teste (somente desenvolvimento)

> **Atenção:** estas contas e senhas são públicas e servem **apenas** para desenvolvimento local e testes automatizados (E2E). Elas não existem nas migrations: são criadas pelo comando `cmd/seed`, que se recusa a rodar sem `APP_ENV=development` (D14). Nunca rode o seed em homologação ou produção.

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
| Admin da plataforma | Administradora eGranja | `admin@egranja.dev` | `Admin@Dev2026` | `/api/v1/admin/*`: cadastrar, editar e desativar técnicos e vinculá-los a produtores. Não vê dados das granjas. |
| Produtor A | João Produtor | `joao.produtor@egranja.dev` | `Produtor1@Dev2026` | Dono da Granja Boa Vista (Chapecó-SC): tudo na granja, galpões e lotes. |
| Produtor B | Maria Produtora | `maria.produtora@egranja.dev` | `Produtor2@Dev2026` | Dona da Granja Santa Rita (Concórdia-SC). Não vê nada do produtor A (usada nos testes de acesso indevido). |
| Técnico vinculado | Carlos Técnico | `carlos.tecnico@egranja.dev` | `Tecnico@Dev2026` | Vinculado ao produtor A: lê tudo da Granja Boa Vista, conversa no chat e usa a IA. Não registra dados. |
| Colaboradora visualizadora | Ana Visualizadora | `ana.visualizadora@egranja.dev` | `Visual@Dev2026` | Visualizadora da Granja Boa Vista: só lê. Qualquer escrita retorna 403. |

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
