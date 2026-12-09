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

## Contas, técnico com cooperados e cobrança (2026-12-06)

Decisões fixas do usuário: cadastro com perfil, técnico que cria e convida cooperados, organizações, três tipos de pagador, planos por faixa de galpões, patrocínio, Asaas atrás de uma interface, inadimplência que bloqueia só escrita e marca Granjex nos textos novos. As decisões abaixo detalham como isso foi implementado. Código em `backend/internal/contas`, `backend/internal/cobranca`, `backend/internal/authz/cobranca.go` e na migration `001000_contas_cobranca`.

| # | Decisão |
|---|---|
| D80 | **Cadastro público com perfil.** `POST /auth/register` aceita `perfil` = `produtor` (padrão) ou `tecnico`. O técnico se cadastra sozinho e começa sem vínculos. `admin` nunca nasce pelo cadastro (422). Substitui a parte de D10 que dizia que técnicos eram criados só pelo admin; o admin continua podendo criar e vincular técnicos. |
| D81 | **Cooperado convidado.** O técnico cria o produtor (situação `convidado`, senha aleatória descartada), a granja e os galpões. O convite é um token opaco (só o SHA-256 fica no banco), vale 14 dias e só um fica aberto por produtor: reenviar invalida o anterior. Ele vai por e-mail (Mailpit no dev) e por um link `wa.me` com a mensagem pronta. O convidado não entra com senha nem pede redefinição. Ao aceitar (`POST /convites/:token/aceitar`), define a senha, aceita o termo e o aviso e já recebe a sessão. |
| D82 | **Posse e acesso do técnico.** `tecnico_produtores` ganhou `acesso` (`leitura` ou `gestao`) e `origem` (`admin`, `cooperado` ou `organizacao`). No cooperado, o vínculo nasce `gestao`: o técnico escreve e registra (Write e Registro). Enquanto o dono está `convidado`, ele também administra (Manage). Depois do aceite, o produtor é o dono e, em `/conta/tecnicos`, pode baixar o técnico para `leitura` ou revogar o vínculo. Os vínculos antigos ficam como `leitura`, com o comportamento de D11. |
| D83 | **Termo de uso e prova do aceite (LGPD).** Há um termo de uso versionado (`GET /termos/uso`, `privacidade.VersaoTermoUso`), obrigatório no cadastro e no aceite do convite. A tabela `aceites_termos` registra documento, versão, data, IP e navegador, como prova do aceite pelo tempo de vida da conta. O técnico registra `declaracao_autorizacao`, afirmando que o produtor autorizou o cadastro dos dados (base legal do cadastro feito por terceiro), com `referente_a` apontando para o produtor. |
| D84 | **Organizações.** Uma organização (`integradora`, `cooperativa`, `consultoria` ou `outra`) é criada pelo admin já com o primeiro gestor, que precisa ter conta. Os membros têm papel `gestor`, `tecnico` ou `produtor`, coerente com o tipo da conta, e a organização mantém sempre pelo menos um gestor. **Ser membro não dá acesso aos dados das granjas** (minimização): a organização paga por patrocínio e seus técnicos acessam pelos próprios vínculos. Quem não é membro recebe 404; quem é membro sem ser gestor recebe 403 nas ações de gestão. O perfil (`/auth/profile`) lista as organizações do usuário. |
| D85 | **Gateway trocável.** A interface `cobranca.Gateway` cobre cliente, cobrança, consulta para segunda via, cancelamento, NFS-e e verificação e interpretação de webhook. O Asaas é o primeiro adaptador (API v3: PIX, boleto híbrido com PIX, cartão pelo link de pagamento, NFS-e). Com `ASAAS_API_KEY` vazio entra o **gateway fake**: sem rede, com PIX e boleto claramente fictícios e webhook no mesmo formato do Asaas. Fora de `APP_ENV=production`, a URL de produção do Asaas é recusada, então só o sandbox funciona. |
| D86 | **Patrocínio.** Uma organização (pelo gestor) ou um técnico paga o plano de cooperados escolhidos: membros produtores da organização ou produtores vinculados ao técnico. A faixa é a menor que comporta o **total de galpões patrocinados**, e a fatura é consolidada, com um item da faixa e um por cooperado. O patrocinado não tem teto próprio de galpões, porque a faixa acompanha o total. Cada produtor tem no máximo um patrocínio ativo (UNIQUE parcial). Ao encerrar o patrocínio, ou ao remover o produtor da organização, ele mantém os dados e ganha carência (`carencia_patrocinio_dias`, padrão 30) para assinar por conta própria. |
| D87 | **Recorrência feita pelo Granjex.** É uma cobrança avulsa por fatura, não a assinatura do gateway, porque o valor consolidado do patrocínio muda de um ciclo para outro. O job diário `cobranca-ciclo` gera a fatura do período seguinte e tenta de novo as cobranças que falharam no gateway. Uma falha do gateway nunca desfaz a fatura, e a segunda via tenta de novo. Quem assina durante o teste mantém os dias restantes: a primeira fatura vence no dia seguinte ao fim do teste. Upgrade e downgrade valem na hora para o limite. Se a fatura do período ainda está em aberto e não venceu, ela é refeita com o novo valor; se já foi paga, o novo preço vale no ciclo seguinte (sem pró-rata). A fatura refeita fica `cancelada` (a cobrança no gateway também é cancelada) e sai da lista do pagador. O downgrade abaixo dos galpões em uso é recusado (409 `PLANO_INSUFICIENTE`). |
| D88 | **Inadimplência bloqueia só escrita.** O `authz` consulta a cobrança do **dono** só nas ações `Write` e `Registro`, e nunca em GET ou HEAD (rotas antigas que pedem Write num GET continuam livres). Leitura, exportação (CSV, PDF, JSON do titular), pull do sync, chat e gestão de acessos (`Manage`) nunca dependem de pagamento. O bloqueio responde 402 `ESCRITA_BLOQUEADA`, com uma mensagem que sempre lembra que os dados continuam disponíveis para consulta e exportação. A situação é calculada por uma função pura (`cobranca.Avaliar`): teste no prazo; teste vencido ou fatura vencida dentro da carência (`carencia_inadimplencia_dias`, padrão 7) gera só aviso; depois da carência, bloqueia. Cancelada continua liberada até o fim do período pago. O produtor sem linha de assinatura (conta antiga) recebe um teste "virtual" contado da data de cadastro. Sem nenhum plano ativo, a cobrança fica desligada. |
| D89 | **Limite por faixa no backend.** Criar galpão além da faixa do plano próprio responde 402 `LIMITE_GALPOES`, com limite, uso e o plano sugerido (o próximo que comporta), e a mensagem convida ao upgrade com o preço em R$. O técnico que cria um cooperado com mais galpões que o teste padrão comporta já inicia o teste na faixa adequada. |
| D97 | **Sync com bloqueio amigável.** O push ganhou o status `blocked` (código `ESCRITA_BLOQUEADA`). A operação não é aplicada nem registrada (o `op_id` fica livre), e o aparelho a guarda, sem descartar, para reenviar quando a conta for regularizada. `rejected` continua sendo recusa permanente. |
| D98 | **Fiscal.** CPF e CNPJ são validados pelos dígitos verificadores e guardados só com dígitos, no usuário ou na organização. O Asaas exige o documento para criar o cliente; no fake ele é opcional. Com `COBRANCA_NFSE_ATIVA=true`, a NFS-e é agendada no gateway quando o pagamento é confirmado, e o status e o link ficam na fatura. O PDF de `/faturas/:id/pdf` é um demonstrativo que avisa não ser documento fiscal. Valores em centavos (inteiros) e formatação pt-BR (R$ 1.234,56). |
| D99 | **Webhooks idempotentes.** `POST /cobranca/webhooks/:gateway` confere o token no cabecalho `asaas-access-token` (comparação em tempo constante) e responde 401 se ele faltar ou estiver errado. Cada evento é gravado em `gateway_eventos` com UNIQUE (gateway, evento_id); sem id, usa o SHA-256 do corpo. Reenviar o mesmo evento não faz nada de novo. Pago marca a fatura como paga (e agenda a NFS-e); excluído cancela a pendente; estorno marca estornada; vencido não muda estado, porque a inadimplência é derivada do vencimento. Em desenvolvimento, `POST /cobranca/dev/faturas/:id/pagar` simula o pagamento no gateway fake; nesse caso `GET /faturas/:id` devolve `simulavel: true` na fatura pendente e o app mostra o botão "Simular pagamento (desenvolvimento)". |
| D100 | **Planos e parâmetros configuráveis.** Os quatro planos padrão (Até 2, Até 5, Até 15 e Ilimitado, com 14 dias de teste) entram como dado de referência na migration. O admin edita preço, faixa, teste, ordem e ativo em `/admin/planos`, e as carências, o vencimento e o plano do teste em `/admin/cobranca/parametros`. Os termos dos modelos são genéricos (granja, galpão, criação) para atender outros tipos de granja. |

## Foto de anotação (2026-12-08)

| # | Decisão |
|---|---|
| D101 | **Foto de anotação lida pela IA.** `POST /lotes/:id/foto-anotacao/propostas` (multipart `imagem` + `data` opcional; ação `Registro`, então o operador usa e a cobrança bloqueia com 402) segue o registro por voz (I3): **só propõe, nada é gravado**. Ela exige os consentimentos `audio_imagem` e `ia_externa` (428 `CONSENTIMENTO_NECESSARIO`, como na voz). A imagem tem até 5 MB e só pode ser JPEG ou PNG, com o tipo conferido pelo conteúdo; o app reduz a foto para 2.000 px. WebP fica de fora porque a biblioteca padrão do Go não o decodifica e não adicionamos dependência. **Sem metadados:** antes de a foto ir à IA ou ao storage, o servidor lê as dimensões pelo cabeçalho e recusa acima de 4.000 × 4.000 px (422; isso também barra bombas de descompressão). Depois decodifica e reencoda os pixels: JPEG sai JPEG com qualidade 85, e PNG sai PNG (vira JPEG se passar de 5 MB). Assim EXIF, GPS e textos do PNG não saem do servidor nem ficam guardados. A chamada usa a capacidade `vision` do Registro de Provedores (D40) e entra no log de chamadas e no limite diário por usuário, com `finalidade=registro_foto` e `prompt=foto_anotacao v1`. O provedor recebe só a imagem e um prompt fixo, sem nenhum dado do lote ou do usuário. O servidor normaliza a resposta: datas (`DD/MM`, "hoje", "ontem"), pesos em gramas (valores abaixo de 20 viram kg × 1000; "kg" com valor de 20 ou mais é tratado como gramas; nos dois casos o peso fica para conferir) e causa pela lista única (D25). A fase de ração usa exatamente os nomes de `tipos_racao` (Pre-Inicial, Inicial, Crescimento, Finalizacao), porque o sync recusa qualquer outro. Final, terminação, abate e retirada viram Finalizacao, e o formulário de recebimento usa a mesma lista; um teste confere cada saída contra o seed. O servidor marca `confira` nos campos duvidosos da IA ou implausíveis: data futura ou antes do alojamento, peso fora de 20 a 8.000 g, soma das mortes acima das aves alojadas, e nota de ração com menos de 50 kg (ex.: "5.000" lido como 5). Os tipos são mapeados para entidades que já existem: pesagem → `pesagem` (`pesos_g` e grupos), mortalidade → `mortalidade` (uma linha por dia e causa), nota fiscal, romaneio ou recibo de ração → `recebimento_racao` (origem `compra`). O romaneio de apanha (I2) e a NF-e com XML ou chave (L6) ficam fora: têm telas próprias. O app mostra a foto ao lado dos campos editáveis, deixa trocar o tipo e tirar itens, e calcula média e uniformidade com `ResumoPesagem`. As datas não podem ser anteriores ao alojamento. Se a folha tem mais de um tipo (ex.: pesagem e mortalidade), depois de salvar um o app fica na tela, passa para o outro e avisa; o usuário salva ou descarta o restante. Ele grava pelos mesmos providers dos formulários (sync offline, mesmas validações). **Evidência:** a foto vira mídia `documento` do lote (migration `001001`), primeiro **pendente**. Ao salvar (uma vez só por foto), o app chama `POST /midias/:id/confirmar` e ela passa a valer como comprovante, com a retenção da mídia do chat (D63). Se o usuário desistir, o job `midias-pendentes` apaga a foto. Não há coluna `midia_id` em pesagem e recebimento, então o vínculo é com o lote e a data, não com cada registro. Mídia `documento` só nasce por essa rota: `/upload` e `/presign` recusam esse contexto, para que nenhuma foto escape da limpeza de metadados. O mock responde em JSON, de forma determinística, pela largura da imagem (11 px mortalidade, 12 px ração, 13 px ilegível, outra largura pesagem), já que o reencode descarta bytes extras. |
