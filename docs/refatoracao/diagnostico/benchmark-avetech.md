# Benchmark competitivo: Avetech x eGranja

Data da análise: 2026-12-03. Método: leitura de páginas públicas da Avetech e leitura do repositório eGranja (somente leitura). A análise é de funcionalidade e conceito. Nada de texto, marca ou layout da Avetech foi copiado.

## 0. Conclusão em 6 linhas

1. A Avetech **não é concorrente direta**. É um app de gestão para **poedeiras (postura)**, de um desenvolvedor independente, com tíquete baixo (R$ 9,90 a R$ 39,90 por mês). Foco em produção de ovos, financeiro operacional, vendas e controles sanitários simples.
2. Em **frango de corte, zootecnia, IA, IoT, sync offline, chat produtor-técnico, clima e integradora**, o eGranja planejou muito mais do que a Avetech declara.
3. A Avetech tem uma camada **operacional e administrativa** que o eGranja não pensou: caixa geral da propriedade, pagamento de funcionários, tarefas da equipe, notas fiscais (XML e DANFE), modo terminal para tablet, impressão térmica, controle de pragas e cloro/higienização da caixa d'água, e plano comercial com preço por aves, usuários e propriedades.
4. Dessas, **8 lacunas cabem no escopo atual** (corte, produtor e técnico) e entram no pacote P3-D. Vendas, fiado, encomendas e classificação de ovos são específicos de postura e **não** devem ser trazidos.
5. Nada da Avetech depende do módulo Integradora. As lacunas ligadas à Integradora vêm da análise do lado do eGranja (seção 9 da especificação) e estão marcadas na seção 5.
6. Três ideias que nenhum dos dois tem e que valem para o corte: ciclo do galpão com vazio sanitário próprio do produtor, romaneio de apanha e entrega, e registro por voz.

## 1. O que a Avetech oferece (com fontes)

Legenda: **[C]** confirmado em página pública. **[P]** confirmado só parcialmente. **[NC]** não consegui confirmar.

Fontes principais:
- Site: https://avetech.com.br/
- Política de privacidade: https://avetech.com.br/politica-privacidade
- App Store (Brasil): https://apps.apple.com/br/app/avetech/id6757650988
- Google Play: https://play.google.com/store/apps/details?id=com.douglaskuerten.avetechmobile (a página não carregou o conteúdo na coleta; nada foi extraído dela)
- Sistema web (login, não acessado): https://app.avetech.net.br

### 1.1 Público, espécie e segmento

| Item | Achado | Fonte |
|---|---|---|
| Público | Produtores e equipes de aviários de postura, com várias propriedades. **[C]** | https://avetech.com.br/ |
| Espécie | Galinhas poedeiras. Nenhuma menção a corte, matrizes, incubatório ou suínos. **[C]** | https://avetech.com.br/ e App Store |
| Integradora ou frigorífico | Não há módulo nem menção. **[NC]** | https://avetech.com.br/ |
| Técnico de campo como perfil | Não há menção a técnico, chat ou vínculo produtor-técnico. **[NC]** | https://avetech.com.br/ |
| Empresa | Desenvolvedor independente (pessoa física). Equipe de 3 pessoas, com um produtor avícola idealizador. **[C]** | política de privacidade e seção "time" do site |

### 1.2 Módulos e funcionalidades

| Módulo | O que faz (nível conceitual) | Plano | Fonte |
|---|---|---|---|
| Estrutura | Propriedades, galpões (produção, depósito, fábrica de ração, garagem), lotes. Idade em semanas e aves vivas calculadas. Linha do tempo do lote. | Lite | https://avetech.com.br/ |
| Produção diária | Ovos por classificação (configurável por propriedade), conversão de bandejas e caixas em ovos, % de postura, histórico. | Lite | https://avetech.com.br/ |
| Mortalidade | Registro diário por lote, com atualização das aves vivas. | Lite | https://avetech.com.br/ |
| Consumo | Ração e água separadas, com sinalização de consumo fora do padrão. | Lite | https://avetech.com.br/ |
| Financeiro e vendas | Despesas, receitas, encomendas com lembrete, vendas fiado com saldo, recibos, pagamento de funcionários (vales, retiradas, empréstimos), simulação de lucro por lote. | Lite | https://avetech.com.br/ |
| Dashboard | Aves vivas, % de produção, mortalidade e consumo por lote e por propriedade, com navegação histórica. | Lite | https://avetech.com.br/ |
| Controles sanitários | Acesso de veículos (placa) e pessoas, armadilhas de pragas e roedores (atividade e troca de isca), cloro e higienização da caixa d'água. | Pro | https://avetech.com.br/ |
| Outros módulos | Vacinação, eventos do lote, tarefas da equipe, organização de notas fiscais (importação de XML e leitura do código de barras do DANFE). | Pro | https://avetech.com.br/ |
| Modo terminal | Interface simplificada para tablet fixo no galpão, para registros rápidos pela equipe. | não informado | https://avetech.com.br/ |
| Multiusuário | Vários usuários por licença, cobrados à parte. | pago à parte | https://avetech.com.br/ |
| Conta | Gestão de assinatura e exclusão de conta no app. **[P]** | n/a | App Store (histórico de versões) |

### 1.3 Integrações

| Integração | Achado | Fonte |
|---|---|---|
| WhatsApp | Envio de recibos. A página também cita registro de produção pelo WhatsApp, sem detalhe. A App Store cita um "módulo de IA no WhatsApp" no histórico de versões. **[P]** O site, na coleta, não explica o recurso. | site e App Store |
| Impressora térmica Bluetooth | Impressão de recibos. **[C]** | site |
| Pix | Pagamento da assinatura dentro do app. **[C]** | site |
| NF-e | Importação de XML e leitura do código de barras do DANFE (Pro). **[C]** | site |
| IoT, balanças, controladores de ambiência, sensores | **[NC]** Nenhuma menção. | site, App Store |
| ERPs ou API pública | **[NC]** Nenhuma menção. | site |

### 1.4 IA e analytics

- IA própria no produto: **[NC]**. O site não declara IA. Há cálculos automáticos e sinalização de consumo fora do padrão. O único indício é o "módulo de IA no WhatsApp" do histórico da App Store **[P]**.
- Curvas de linhagem (como Cobb e Ross) e benchmark zootécnico: **[NC]**. Para postura seria algo como curva de postura da linhagem. Não apareceu.
- Simulação de lucro por lote com dados reais: **[C]**, é a única "analítica preditiva" declarada.

### 1.5 App, web e offline

- Android, iOS e web **[C]**. A App Store lista iPhone, iPad, Mac com chip Apple e Vision (versão 1.2.3, 60,7 MB, nota 5,0 com 1 avaliação) **[C]**.
- Offline: o site não menciona. O histórico da App Store cita "melhorias nos filtros e no comportamento offline" na versão 1.2.2 **[P]**. Profundidade e conflito de sync: **[NC]**.

### 1.6 Relatórios

- PDF individual ou combinado por área (produção, sanitário, acessos, financeiro) **[C]**.
- Recibo de venda em PDF, impresso ou por WhatsApp **[C]**.
- Exportação CSV ou Excel: **[NC]**.

### 1.7 Modelo comercial

| Item | Valor | Fonte |
|---|---|---|
| Lite | a partir de R$ 9,90 por mês, 1.000 aves incluídas | https://avetech.com.br/ |
| Pro | a partir de R$ 39,90 por mês, 2.500 aves incluídas, com todos os módulos sanitários, vacinação, tarefas e NF | idem |
| Usuário extra | R$ 4,90 por mês (1 incluído) | idem |
| Propriedade extra | R$ 9,90 por mês (1 incluída) | idem |
| Acima de 50 mil aves | atendimento comercial por WhatsApp | idem |
| Anual | 10% de desconto | idem |
| Teste | 7 dias grátis, sem cartão, sem fidelidade | idem |
| Pagamento | Pix no app | idem |

Leitura: o preço escala por **aves, usuários e propriedades**. O teto de 50 mil aves mostra que o produto mira o pequeno e o médio produtor de postura, não o galpão de corte de 15 a 30 mil aves por galpão em escala integrada.

### 1.8 Diferenciais declarados

100% digital e sem papel; acesso em celular e computador por toda a equipe; cálculos automáticos (idade, aves vivas, % de postura); simulação de lucro por lote; biosseguridade com registro rastreável pronto para auditoria; classificação de ovos configurável por propriedade. Fonte: https://avetech.com.br/

### 1.9 Privacidade

Coleta cadastro, dados de produção, dados técnicos do aparelho e localização opcional. Não nomeia operadores de nuvem. Fonte: https://avetech.com.br/politica-privacidade . Não há sinal de consentimentos específicos ou de IA de terceiros **[NC]**.

### 1.10 O que não consegui confirmar (resumo)

IA própria; detalhe do WhatsApp com IA; offline real; exportação CSV e Excel; qualquer IoT, balança ou ambiência; perfil de técnico e chat; integradora ou frigorífico; curvas de linhagem; conteúdo da página do Google Play; conteúdo do sistema web (exige login, e a regra proíbe criar conta).

## 2. O que o eGranja já tem ou planejou

Base lida: `especificacao`, `docs/refatoracao/DECISOES.md`, `prompts/execucao-ondas.md`, `prompts/avaliacao-refatoracao.md` e a seção 9 da especificação. Foi verificado no código que existem `financeiro_handler.go`, `sanidade_handler.go`, `checklist_handler.go`, `colaborador_handler.go`, `relatorio_handler.go` e as features Flutter `financeiro`, `sanidade`, `checklist`, `chat`, `iot`, `clima`, `ia`. A qualidade e a completude da implementação **não** foram auditadas aqui.

| Área | Estado no eGranja | Referência |
|---|---|---|
| Zootecnia de corte | GPD, CA, IEP, uniformidade, CV, mortalidade, curvas Cobb e Ross, 10 alertas, carência, fechamento do lote | spec §5, D20–D28, pacote P2-A |
| Registro diário | Pesagem ave a ave ou em grupo, mortalidade, ração, água, ambiência, checklist | spec §4.8, §4.9, D24 |
| Offline-first | Protocolo push/pull com `op_id`, UUID do cliente, tombstones, Drift, fila com retry | D30–D33, P2-B |
| Chat e visita técnica | Chat com foto e áudio, solicitações do técnico, registro de visita | spec §4.7, P2-C, P3-C |
| Sanidade e rastreabilidade | Vacinas, medicamentos (Portaria 798/2023), visitantes (com placa), biosseguridade, GTA, trilha de auditoria com QR | spec §4.14, §4.19, D17, P2-E |
| Financeiro | Custos por lote por categoria, remuneração, resultado líquido, PDF financeiro | spec §4.15 |
| Relatórios | Fechamento de lote em PDF, comparativo, CSV, WhatsApp | spec §4.11, §4.12, P2-A |
| IA | Registro de Provedores de IA com fallback, predição de peso, anomalias, recomendações, assistente, visão de foto no chat | spec §4.16, D40, P2-D, P3-C |
| IA de campo | Cama, peso por foto com ArUco, acústica preditiva, tudo em Beta | D51, P3-B |
| IoT | MQTT e HTTP com API key de gateway, sensores, alertas, WebSocket | spec §4.18, D45, P2-C |
| Clima e mapa | Open-Meteo, alertas, mapa em tempo real com radar de nuvens e vento | D44, D50, P2-C e P3-A |
| WhatsApp | Deep link por padrão, Cloud API oficial desligada com outbox, templates e webhook | D43, P2-D |
| Notificações | Central in-app e push ntfy | D42, P2-C |
| Multi-granja e colaboradores | Várias granjas, colaborador visualizador, técnico vinculado | spec §4.13, D10, D11 |
| LGPD | Consentimentos, exclusão com anonimização, exportação, retenção | D60–D63, P2-E |
| Integradora (fase futura) | Núcleos, programação de alojamento e abate, entrega de ração, score, remuneração por fórmula, contratos (Lei 13.288), broadcast, onboarding, compliance, white-label | spec §9 |
| Clientes | Flutter único (mobile e web), administração incluída | D01 |
| Modelo comercial | **Não definido** na especificação. Nenhum plano, preço ou cobrança. | busca na spec e nas decisões |

Pontos que a especificação **não** cobre (confirmado por busca): despesas e receitas gerais fora do lote, pagamento de funcionários, tarefas atribuíveis à equipe, notas fiscais (XML e DANFE), modo terminal, impressão térmica, controle de pragas, cloro e higienização da caixa d'água, simulação de lucro "e se".

## 3. Comparação funcionalidade x Avetech x eGranja

Avetech: Tem / Não tem (no segmento da plataforma) / NC. eGranja: Tem (especificado, fora da lista de lacunas) / Planejado (em pacote de execução) / Não tem.

| # | Funcionalidade | Avetech | eGranja |
|---|---|---|---|
| 1 | Frango de corte | Não tem | Tem |
| 2 | Poedeiras e produção de ovos | Tem | Não tem (fora de escopo) |
| 3 | Matrizes e incubatório | NC | Não tem (extensão futura, spec §10) |
| 4 | Índices zootécnicos (GPD, CA, IEP, uniformidade) | NC | Planejado (P2-A) |
| 5 | Curvas de linhagem e comparação | NC | Planejado (P2-A) |
| 6 | Alertas automáticos de desvio | Tem (consumo) | Planejado (10 regras, P2-A) |
| 7 | Registro diário de mortalidade, ração, água | Tem | Tem |
| 8 | Pesagem ave a ave | NC | Planejado |
| 9 | Checklist diário | NC | Tem |
| 10 | Chat produtor-técnico | Não tem | Tem |
| 11 | Perfil técnico com vários produtores | Não tem | Tem |
| 12 | Multipropriedade | Tem | Tem |
| 13 | Multiusuário/colaboradores | Tem | Tem (visualizador, D11) |
| 14 | Sync offline-first com conflito | P (offline citado) | Planejado (P2-B) |
| 15 | App Android, iOS e web | Tem | Tem (Flutter) |
| 16 | Modo terminal (tablet fixo no galpão) | Tem | **Não tem** |
| 17 | Custos por lote | NC | Tem |
| 18 | Despesas e receitas gerais da propriedade | Tem | **Não tem** |
| 19 | Simulação de lucro por lote ("e se") | Tem | **Não tem** (só resultado realizado) |
| 20 | Pagamento de funcionários (vales, empréstimos) | Tem | **Não tem** |
| 21 | Vendas, fiado, encomendas | Tem | Não tem (específico de postura) |
| 22 | Recibos em PDF e WhatsApp | Tem | Não tem |
| 23 | Impressora térmica Bluetooth | Tem | **Não tem** |
| 24 | Notas fiscais: XML e leitura de DANFE | Tem (Pro) | **Não tem** |
| 25 | Tarefas da equipe | Tem (Pro) | **Não tem** (só checklist) |
| 26 | Linha do tempo e eventos do lote | Tem (Pro) | Parcial (histórico por lote; sem linha do tempo unificada) |
| 27 | Vacinação com calendário | Tem (Pro) | Tem |
| 28 | Medicamentos e carência | NC | Planejado (D26) |
| 29 | Acesso de veículos e pessoas | Tem (Pro) | Tem (visitantes com placa, LGPD D62) |
| 30 | Armadilhas de pragas e roedores | Tem (Pro) | **Não tem** |
| 31 | Cloro e higienização da caixa d'água | Tem (Pro) | **Não tem** |
| 32 | Biosseguridade com checklist e score | Tem (declarado) | Tem |
| 33 | GTA digital | NC | Tem |
| 34 | Trilha de auditoria e QR de lote | NC | Planejado (D17) |
| 35 | Relatórios PDF combinados por área | Tem | Parcial (fechamento e financeiro; sem pacote sanitário por período) |
| 36 | Exportação CSV | NC | Tem |
| 37 | WhatsApp: envio de relatório | Tem (recibo) | Planejado (deep link e Cloud API) |
| 38 | WhatsApp bidirecional (registrar por mensagem, IA) | P ("módulo de IA") | Não tem (avaliado e deixado de fora) |
| 39 | Pix para assinatura e plano comercial | Tem | **Não tem** (sem modelo comercial) |
| 40 | IA: predição, anomalias, assistente | NC | Planejado (P2-D, P3-C) |
| 41 | Registro de provedores de IA | Não tem | Planejado (D40) |
| 42 | Visão computacional (peso, cama) | NC | Planejado (P3-B) |
| 43 | Acústica preditiva | NC | Planejado (P3-B) |
| 44 | IoT e sensores | NC | Planejado (P2-C) |
| 45 | Balanças e controladores de ambiência | NC | Parcial (gateway genérico por MQTT e HTTP; sem perfis de fabricantes) |
| 46 | Clima e mapa de tempo | NC | Planejado (P2-C, P3-A) |
| 47 | Notificações push | NC | Planejado (ntfy, D42) |
| 48 | LGPD (consentimentos, exclusão, exportação) | P (exclusão de conta) | Planejado (P2-E) |
| 49 | Módulo Integradora | Não tem | Fase futura (spec §9) |
| 50 | Contratos e remuneração por fórmula | Não tem | Fase futura (spec §9) |
| 51 | Comparativo entre granjas e dashboard | Tem (por propriedade) | Planejado (P3-C, REQ-005) |
| 52 | API pública e integração com ERP | NC | Fase futura (spec §10) |

## 4. Lacunas: o que a Avetech tem e o eGranja não pensou

Esforço: P (até 3 dias), M (4 a 10 dias), G (mais de 10 dias), por um agente. Todos os itens abaixo ficam dentro do escopo corte, produtor e técnico, salvo indicação.

### L1. Caixa geral da propriedade (despesas e receitas fora do lote)
- **Descrição:** lançar despesas e receitas avulsas da propriedade (energia da granja, manutenção, venda de esterco ou cama, compra de insumos) com categoria, data, anexo (foto do comprovante) e rateio opcional por lote ou galpão.
- **Valor:** hoje só existem custos por lote. O produtor independente precisa ver o mês inteiro. Alimenta o custo por lote com o rateio.
- **Esforço:** M.
- **Dependências:** financeiro existente na spec; P2-B (sync), P1-A (authz), P2-C (storage S3 para o anexo).
- **Escopo:** atual.
- **Recomendação: trazer agora.**

### L2. Simulador de resultado do lote ("e se")
- **Descrição:** antes e durante o lote, o produtor altera premissas (CA final, peso, mortalidade, preço por kg ou ponto de IEP, custo de ração) e vê o resultado projetado. Usa a projeção de peso e a fórmula de remuneração do próprio produtor.
- **Valor:** decisão de data de abate e de manejo com base em dinheiro. A Avetech destaca isso como diferencial.
- **Esforço:** P a M.
- **Dependências:** P2-A (indicadores e projeção), financeiro. A fórmula de remuneração do produtor independente é um parâmetro simples. A versão da integradora (spec §9.4, "Simulação") é fase futura.
- **Escopo:** atual.
- **Recomendação: trazer agora.**

### L3. Tarefas da equipe e linha do tempo do lote
- **Descrição:** o dono ou técnico cria tarefas atribuíveis a colaboradores, com prazo, recorrência e foto de comprovação. Os eventos relevantes (alojamento, vacina, tarefa feita, visita, alerta, pesagem) aparecem numa linha do tempo única do lote.
- **Valor:** o checklist de hoje é fixo e individual. A tarefa atribuível dá rotina para equipe e mostra quem fez o quê. A linha do tempo ajuda o técnico a revisar o lote em minutos.
- **Esforço:** M.
- **Dependências:** P2-B (sync), D11 (papéis; hoje o colaborador é só visualizador, então é preciso o papel "operador"), P2-C (notificações), P2-E (trilha).
- **Escopo:** atual.
- **Recomendação: trazer agora.**

### L4. Controle de pragas e roedores
- **Descrição:** cadastro de pontos de isca e armadilha por galpão, com inspeção periódica (atividade, troca de isca, foto), lembretes e histórico.
- **Valor:** evidência para auditoria de selo, integradora e defesa sanitária. Registro simples, alto valor documental.
- **Esforço:** P.
- **Dependências:** módulo de sanidade (P2-E), checklist, lembretes (P2-C).
- **Escopo:** atual.
- **Recomendação: trazer agora.**

### L5. Água: cloro e higienização da caixa d'água
- **Descrição:** registro de medição de cloro residual (ppm) por ponto (caixa e ponta de linha) e de limpeza da caixa, com faixa-alvo, alerta fora da faixa e lembrete de próxima limpeza.
- **Valor:** o assistente já sugere "verificar cloro" em exemplos da spec, mas não há registro. Ligado à queda de consumo de água e à sanidade. Entra no relatório de auditoria.
- **Esforço:** P.
- **Dependências:** sanidade (P2-E), alertas (P2-A), lembretes (P2-C). A faixa-alvo de cloro deve ser validada pelo veterinário (persona 16-C).
- **Escopo:** atual.
- **Recomendação: trazer agora.**

### L6. Importação de NF-e (XML) e leitura de DANFE
- **Descrição:** o produtor importa o XML da nota (ou lê o código de barras do DANFE com a câmera) e o sistema pré-preenche um recebimento de ração (peso, tipo, fornecedor, data, lote da ração) ou uma despesa da L1.
- **Valor:** elimina digitação e erro no recebimento de ração, ponto central do CA oficial (D22). Também documenta o custo.
- **Esforço:** M.
- **Dependências:** P2-A (recebimento e estoque de ração), L1 (despesas), P2-C (storage). O XML se lê com a biblioteca padrão do Go. A leitura da chave de 44 dígitos pela câmera pede um leitor de código de barras OSS no Flutter (ver riscos). Consulta à SEFAZ fica de fora (exige certificado).
- **Escopo:** atual. Na fase Integradora a entrega de ração da fábrica (spec §9.4) pode preencher o mesmo recebimento.
- **Recomendação: trazer agora.**

### L7. Modo terminal (quiosque) para tablet fixo no galpão
- **Descrição:** tela simplificada com poucos botões grandes (mortalidade, ração, água, pesagem, checklist), sessão de longa duração presa a um galpão, identificação do operador por PIN, retorno automático ao início e funcionamento offline.
- **Valor:** a equipe de galpão não usa o celular do dono. O registro rápido no próprio local aumenta a aderência. Atende o princípio dos 3 toques e a persona sem familiaridade com tecnologia.
- **Esforço:** M.
- **Dependências:** P1-B (fundação Flutter), P2-B (offline e fila), D11 (papel operador, como em L3), P3-C (revisão de UX).
- **Escopo:** atual.
- **Recomendação: trazer agora.**

### L8. Pagamento de funcionários (vales, adiantamentos, empréstimos)
- **Descrição:** lançamentos por colaborador, com saldo e recibo.
- **Valor:** moderado. Alimenta o custo de mão de obra do lote. Mexe com dados pessoais e trabalhistas, o que traz risco de LGPD e de percepção de "folha de pagamento", que foge do foco.
- **Esforço:** M.
- **Dependências:** L1, D11, P2-E.
- **Escopo:** atual, mas de baixa prioridade.
- **Recomendação: não trazer agora.** Cobrir só com a categoria "mão de obra" da L1.

### L9. Recibos em PDF e impressão térmica Bluetooth
- **Descrição:** recibo ou romaneio impresso em impressora térmica de 58 mm ou 80 mm por Bluetooth, e compartilhado por PDF ou WhatsApp.
- **Valor:** no corte, a venda direta é rara (o produtor entrega à integradora). Faz sentido para o **romaneio de apanha e entrega** (ideia I2) e para recibos de venda de cama. Fica para depois.
- **Esforço:** M (impressão Bluetooth varia por aparelho e não funciona na web).
- **Dependências:** I2, P2-A (PDF).
- **Escopo:** atual, depois.
- **Recomendação: depois.**

### L10. Plano comercial, limites por uso e cobrança (Pix)
- **Descrição:** planos por número de aves, usuários e propriedades, teste gratuito e cobrança recorrente (Pix ou cartão), com bloqueio suave por limite.
- **Valor:** o eGranja ainda não tem modelo comercial na especificação. A Avetech mostra uma referência de preço do segmento (R$ 9,90 a R$ 39,90 por mês para postura em pequena escala). Para corte, o valor de mercado é maior pela IA e pelo vínculo com o técnico.
- **Esforço:** G (cobrança, notas, inadimplência).
- **Dependências:** decisão de negócio, P1-A (admin), P2-E (LGPD).
- **Escopo:** atual, mas **é decisão de produto, não de engenharia**. Em D70, o eGranja não tem usuários nem ambiente, então não há urgência.
- **Recomendação: não incluir no P3-D.** Abrir uma decisão de produto (D71) e, se aprovada, criar um pacote próprio. No P3-D só entra o campo técnico de "limites do plano" nos modelos, se a decisão vier antes.

### L11. WhatsApp bidirecional com IA (registrar e consultar por mensagem)
- **Descrição:** o produtor manda áudio ou texto ("morreram 12 hoje no galpão 2") e o sistema registra, após confirmação. Responde consultas do assistente.
- **Valor:** alto para a persona que prefere falar a digitar. A Avetech indica um módulo assim **[P]**.
- **Esforço:** G.
- **Dependências:** P2-D (Cloud API oficial, hoje desligada, e Registro de IA com capacidade de áudio), opt-in e LGPD (D60), custo por mensagem, P2-B (idempotência).
- **Escopo:** atual, mas depende da WABA aprovada.
- **Recomendação: depois do P3-D.** Dar o primeiro passo com o **registro por voz dentro do app** (ideia I3), que usa o mesmo parser e dispensa a Meta.

### L12. Relatório sanitário e de auditoria por período (PDF combinado)
- **Descrição:** um PDF por período e galpão que junta visitantes, vacinas, medicamentos e carência, biosseguridade, pragas (L4), cloro e limpeza da caixa (L5), tarefas (L3) e trilha de auditoria.
- **Valor:** é o "pronto para auditoria" que a Avetech declara. Serve a auditoria de selo, defesa sanitária e integradora.
- **Esforço:** P a M (reaproveita a biblioteca de PDF do P2-A).
- **Dependências:** P2-A (PDF), P2-E (sanidade), L4, L5.
- **Escopo:** atual.
- **Recomendação: trazer agora, como último item do pacote.**

### Lacunas que NÃO se aplicam
- Produção de ovos, bandejas, caixas, % de postura, classificação de ovos e vendas de ovos com fiado: específicas de postura, fora do escopo (corte). Se um dia houver segmento postura, é um módulo novo.
- Encomendas com lembrete e fiado: só reaproveitável numa venda direta (cama, esterco), coberto pela L1.

### Lacunas ligadas ao módulo Integradora (fase futura)
Nenhuma lacuna **da Avetech** depende da Integradora, porque a Avetech não a tem. As lacunas abaixo vêm da leitura da seção 9 contra o escopo atual e devem ficar anotadas:
- **J1. Simulação de remuneração por fórmula da integradora** (spec §9.4): a L2 deve nascer com um motor de fórmula simples (por kg, por IEP, por ave) que o módulo Integradora depois reaproveita.
- **J2. Entrega de ração da fábrica com NF e reconciliação** (spec §9.4): a L6 cria o recebimento com NF. A fábrica preencheria o mesmo registro.
- **J3. Compliance consolidado e exportação ao MAPA** (spec §9.4): o relatório da L12 é a versão do produtor. A visão por núcleo é Integradora.
- **J4. Broadcast e tarefas em massa** (spec §9.4): a L3 usa o mesmo modelo de tarefa, com destino único. O destino "grupo de produtores" é Integradora.
- **J5. Planejamento de alojamento e vazio sanitário por núcleo**: a ideia I1 cobre o ciclo do galpão para o produtor. A programação pela integradora é fase futura.
- **Multi-tenant e papéis hierárquicos:** D70 permite reescrever o schema. Os papéis novos (operador, L3 e L7) devem ser projetados já com `organizacao_id` opcional, sem implementar a integradora (alinhado com spec §9.1).

## 5. Ideias que nenhum dos dois tem

| # | Ideia | Valor | Esforço | Dependências | Escopo |
|---|---|---|---|---|---|
| I1 | **Ciclo do galpão e vazio sanitário do produtor**: calendário por galpão com limpeza, desinfecção, vazio, checklist de pré-alojamento (cama, aquecimento, ração inicial), previsão do próximo alojamento e bloqueio suave de alojamento antes do vazio mínimo. | Alto. A spec só trata o vazio sanitário na programação da integradora (§9.4) e na regra de 48 h de visitantes. | M | P2-A, P2-E, P2-C | Atual (o cálculo de sugestão pela integradora é fase futura) |
| I2 | **Romaneio de apanha e entrega**: registro dos dados de carregamento e do frigorífico (aves entregues, peso bruto e líquido, mortas na chegada, condenações, horário) para alimentar o fechamento D22 e conferir a remuneração. | Alto no corte. A diferença entre o peso do produtor e o do frigorífico é uma disputa comum. | M | P2-A (fechamento) | Atual (dados digitados pelo produtor). A integração com o frigorífico é fase futura. |
| I3 | **Registro por voz no app**: ditado ("mortalidade 12, galpão 2") com confirmação antes de salvar. Usa a capacidade de áudio do Registro de IA ou um modelo local de transcrição OSS. | Alto. A persona José prefere falar a digitar (spec §2). | M | P2-D (Registro de IA, capacidade de áudio), P2-B | Atual |
| I4 | **Energia, gás e lenha por lote**: leituras de medidor e compras de combustível, com custo de aquecimento por dia de vida. | Médio. As categorias existem no financeiro, mas sem consumo físico. | P | L1, financeiro | Atual |
| I5 | **Manutenção de equipamentos**: cadastro de ventiladores, comedouros, bebedouros e gerador, com revisão periódica e falhas. | Médio | P a M | L3 (tarefas recorrentes) | Atual |
| I6 | **Estoque de insumos** (cama, gás, vacinas e medicamentos) com alerta de reposição, além da ração. | Médio | M | L6, P2-E | Atual |
| I7 | **Perfis de dispositivos** para os principais controladores de ambiência e balanças do mercado, com mapeamento de tópicos pronto. | Alto para adoção de IoT. Não deu para confirmar na Avetech. O gateway genérico exige trabalho do instalador. | G | P2-C (IoT), parceria com fabricantes | Atual, depende de acordo |
| I8 | **Benchmark anonimizado entre produtores** ("seu CA está no quartil 2 da sua região"). | Alto, mas exige base mínima de dados e anonimização. | G | P3-C (REQ-005), P2-E (LGPD) | Depois, com massa crítica de usuários |

## 6. Recomendação: o que trazer agora

Ordem de prioridade (valor sobre esforço):

1. L5 Cloro e caixa d'água (P).
2. L4 Pragas e roedores (P).
3. L2 Simulador de resultado (P a M).
4. L3 Tarefas e linha do tempo (M).
5. L7 Modo terminal (M).
6. L1 Caixa geral da propriedade (M).
7. L6 NF-e XML e DANFE (M).
8. L12 Relatório sanitário e de auditoria (P a M).
9. I1 Ciclo do galpão e vazio sanitário (M).
10. I2 Romaneio de apanha e entrega (M).
11. I3 Registro por voz (M), em fatia final, só se o Registro de IA (P2-D) estiver integrado.

Ficam fora do P3-D: L8 (funcionários), L9 (recibos e impressão), L10 (planos e cobrança, decisão de produto), L11 (WhatsApp bidirecional), I4 a I8.

Risco de duplicar escopo: o P3-C (UX) e o P2-E (sanidade) mexem em telas vizinhas. O P3-D deve criar arquivos novos e tocar os existentes só nos pontos de registro (rotas, menu).

## 7. Pacote proposto: P3-D, Lacunas do benchmark

Entra em `prompts/execucao-ondas.md` na seção 3 (tabela de migrations e portas) e na seção 4 (Fase 3). **Este relatório não altera esse arquivo.**

### 7.1 Linha para a tabela da seção 3

| Pacote | Migrations | Postgres de teste (nome) |
|---|---|---|
| P3-D Lacunas do benchmark | 000900–000999 | pg-p3d |

### 7.2 Texto do pacote (formato da seção 4)

**P3-D, Lacunas do benchmark.** Possui os arquivos novos de: `backend/internal/{service,handler,repository,model}/{caixa,tarefa,pragas,agua_qualidade,simulador,nfe,ciclo_galpao,romaneio}*`, `backend/internal/pdf/auditoria*` (se o P2-A criar o pacote de PDF, estender sem reformatar), `flutter_app/lib/features/{caixa,tarefas,sanidade_operacional,simulador,terminal,ciclo_galpao,romaneio}/**` e as migrations 000900–000999. Depende do fim da Fase 2 (P1-A, P2-A, P2-B, P2-C, P2-E). Roda em paralelo com P3-A, P3-B e P3-C. Cada tela já nasce com `Semantics` e `Key` para o E2E do P4.

Regras específicas:
- Toda tabela nova tem UUID gerado no cliente, `op_id`, `deleted_at` e entra no contrato de sync do P2-B conforme o padrão dele. **Confirmar no código do P2-B antes de começar como se registra uma nova entidade.**
- Toda rota usa `internal/authz` (cadeia filho → lote ou galpão → granja → dono, técnico vinculado ou colaborador). Escritas de operador respeitam o papel novo `operador` (ver item 2).
- Dinheiro em `numeric(14,2)`, pesos em gramas inteiras, datas em UTC (seção 2).
- Textos de cloro, pragas e vazio sanitário vêm de configuração versionada e passam por validação veterinária. O app não faz diagnóstico.

**Itens**

1. **Caixa geral da propriedade (L1).**
   - Tabelas `caixa_lancamentos` (granja, tipo despesa ou receita, categoria, valor, data, descrição, anexo, rateio opcional) e `caixa_rateios` (lançamento, lote ou galpão, percentual).
   - Categorias reaproveitam as do custo por lote, mais "venda de cama ou esterco", "insumos" e "outros".
   - O rateio gera ou atualiza `custos_lote` pelo service existente. Nunca duplicar o valor.
   - Endpoints: `GET/POST /granjas/{id}/caixa`, `PATCH/DELETE /caixa/{id}`, `GET /granjas/{id}/caixa/resumo?mes=`, `POST /caixa/{id}/anexo` (URL pré-assinada, P2-C).
   - Telas: lista mensal com filtro, formulário com foto do comprovante, resumo do mês com gráfico por categoria.

2. **Tarefas da equipe e linha do tempo (L3).**
   - Papel novo `operador` em D11: escreve registros diários e conclui tarefas, sem acesso a financeiro, IA ou configuração.
   - Tabelas `tarefas` (granja, galpão e lote opcionais, título, responsável, prazo, recorrência RRULE simples, status, evidência) e `tarefa_execucoes`.
   - `lote_eventos`: visão materializada ou consulta unificada de alojamento, vacina, medicação, tarefa, visita, alerta e pesagem por lote.
   - Endpoints: `GET/POST /granjas/{id}/tarefas`, `PATCH /tarefas/{id}`, `POST /tarefas/{id}/concluir`, `GET /lotes/{id}/linha-do-tempo?page=`.
   - Telas: "Tarefas" (minhas e da equipe, com atraso destacado), criação com recorrência, aba "Linha do tempo" no detalhe do lote.
   - Notificação de tarefa atrasada pelo P2-C. Alerta de tarefa crítica vencida ao técnico.

3. **Pragas e roedores (L4).**
   - Tabelas `pontos_controle_pragas` (galpão, tipo isca ou armadilha, código, posição opcional, periodicidade) e `inspecoes_pragas` (ponto, data, atividade sim ou não, isca trocada, foto, responsável).
   - Lembrete por periodicidade (job do scheduler do P2-C).
   - Endpoints: `GET/POST /galpoes/{id}/pragas/pontos`, `POST /pragas/pontos/{id}/inspecoes`, `GET /galpoes/{id}/pragas/resumo`.
   - Telas: lista de pontos com situação (em dia, atrasado), inspeção em 2 toques, histórico por ponto.

4. **Água: cloro e higienização (L5).**
   - Tabelas `medicoes_cloro` (galpão, ponto caixa ou ponta de linha, ppm, data e hora, origem manual ou IoT) e `higienizacoes_caixa` (galpão, data, produto, responsável, foto, próxima prevista).
   - Faixa-alvo configurável por granja, com padrão do veterinário. Alerta fora da faixa grava no sistema de alertas do P2-A. Lembrete de próxima limpeza.
   - Endpoints: `GET/POST /galpoes/{id}/agua/cloro`, `GET/POST /galpoes/{id}/agua/higienizacoes`, `GET /galpoes/{id}/agua/resumo`.
   - Telas: registro rápido de ppm com semáforo, histórico em gráfico, agenda de limpeza.

5. **NF-e: XML e DANFE (L6).**
   - Parser de XML NF-e 4.00 com `encoding/xml` do Go (sem dependência nova): emitente, número, chave, data, itens, quantidade e peso, valor.
   - Tabela `documentos_fiscais` (granja, chave única, XML bruto no storage, dados extraídos, vínculo com recebimento de ração ou lançamento do caixa).
   - Fluxo: importar XML (arquivo) ou ler o código de barras do DANFE (chave de 44 dígitos, preenche o rascunho sem consultar a SEFAZ) → revisar → confirmar. A chave duplicada é rejeitada com `{"error": {"code": "NF_DUPLICADA", ...}}`.
   - Endpoints: `POST /granjas/{id}/notas/importar-xml`, `POST /granjas/{id}/notas/por-chave`, `GET /granjas/{id}/notas`, `POST /notas/{id}/confirmar`.
   - Telas: importação, revisão com campos editáveis e vínculo, lista de notas. Leitor de código de barras com o pacote OSS escolhido (registrar licença e compatibilidade com Flutter 3.38).
   - O XML tem dado pessoal e fiscal. Retenção de 5 anos configurável (D63).

6. **Simulador de resultado do lote (L2).**
   - Service puro `simulador` que recebe premissas (peso final, CA, mortalidade, preço por kg ou ponto de IEP, preço da ração, custos fixos) e devolve receita, custo, resultado, margem por kg e por ave. Parte da projeção do P2-A e do custo já lançado.
   - Motor de remuneração com tipos `por_kg`, `por_ave`, `por_iep` e `fixa`, em módulo reutilizável (previsão para a Integradora, J1). Testes com valores calculados à mão.
   - Endpoints: `POST /lotes/{id}/simulacao` (não grava) e `POST /lotes/{id}/simulacoes` (salva cenários nomeados), `GET /lotes/{id}/simulacoes`.
   - Telas: simulador com controles deslizantes, comparação de cenários lado a lado, atalho "e se eu abater daqui a N dias?".
   - Rótulo "simulação, não é garantia".

7. **Modo terminal (L7).**
   - Rota `/terminal` do Flutter com tema de alto contraste, botões ≥ 72 dp, sessão presa a um galpão, troca de operador por PIN de 4 a 6 dígitos (hash no servidor, bloqueio após tentativas), retorno ao início após inatividade e banner de sync grande.
   - Tabela `terminal_dispositivos` (galpão, nome, token de longa duração revogável, último uso) e `operador_pins`.
   - Endpoints: `POST /galpoes/{id}/terminais`, `DELETE /terminais/{id}` (revoga), `POST /terminal/operador/entrar` (PIN, devolve token curto com papel `operador`).
   - Telas: configuração do terminal (técnico ou dono), tela de operação (mortalidade, ração, água, pesagem, checklist, tarefas do dia).
   - O token do terminal só pode escrever no galpão dele e nunca lê financeiro ou IA. Teste BOLA obrigatório.

8. **Ciclo do galpão e vazio sanitário (I1).**
   - Tabela `ciclos_galpao` (galpão, etapas limpeza, desinfecção, vazio, pré-alojamento, datas planejadas e feitas) e `ciclo_checklist_itens`.
   - Bloqueio suave: alojar lote antes do vazio mínimo configurado (padrão em dias, validado pelo veterinário) exige justificativa registrada.
   - Endpoints: `GET/POST /galpoes/{id}/ciclos`, `PATCH /ciclos/{id}/etapas/{etapa}`, `GET /granjas/{id}/ciclos/calendario`.
   - Telas: calendário por galpão, checklist de pré-alojamento, aviso na criação do lote.

9. **Romaneio de apanha e entrega (I2).**
   - Tabelas `romaneios` (lote, data, veículo, aves carregadas, peso bruto e líquido do frigorífico, mortas na chegada, condenadas, observações, anexo) e `romaneio_cargas`.
   - O fechamento (D22) pode usar os totais dos romaneios como "aves e peso entregues". O service de fechamento do P2-A consome a consulta do P3-D, sem reescrever a regra.
   - Endpoints: `GET/POST /lotes/{id}/romaneios`, `PATCH /romaneios/{id}`, `GET /lotes/{id}/romaneios/resumo`.
   - Telas: lançamento por carga, conferência (diferença produtor × frigorífico), resumo.

10. **Relatório sanitário e de auditoria (L12).**
    - PDF por período e galpão com visitantes (mascarados, D62), vacinas, medicamentos e carência, biosseguridade, pragas, cloro e limpeza, tarefas concluídas e atrasadas, e o resultado da verificação da trilha de auditoria (D17).
    - Endpoints: `POST /granjas/{id}/relatorios/auditoria` (gera, devolve URL pré-assinada), `GET /granjas/{id}/relatorios/auditoria/{id}`.
    - Tela: "Relatório de auditoria" com período, galpões e compartilhamento por `share_plus`.

11. **Registro por voz (I3), fatia opcional.** Só se P2-D estiver integrado.
    - Ditado no registro diário com confirmação antes de salvar, usando a capacidade de áudio do Registro de IA (provedor externo exige consentimento D60) ou transcrição local OSS. O áudio não é guardado depois de transcrito, salvo opção do usuário.
    - Parser determinístico de frases comuns (mortalidade, ração, água) com campos editáveis. O modelo de IA só transcreve, nunca grava sem confirmação.
    - Endpoint: `POST /registro-por-voz/interpretar` (devolve rascunho, não grava).
    - Tela: botão de microfone nos formulários de registro diário.

**Alertas novos (gravados no sistema do P2-A):** cloro fora da faixa, limpeza de caixa vencida, inspeção de praga atrasada, tarefa crítica atrasada, alojamento antes do vazio mínimo. Cada um com o texto de recomendação validado e a nota "consulte o técnico".

**Testes obrigatórios:** BOLA em todas as rotas novas (produtor A × B, técnico não vinculado, visualizador, operador, token de terminal em galpão alheio); parser de NF-e com XML reais anonimizados (NF-e 4.00); simulador e motor de remuneração com casos à mão; rateio do caixa não duplicando custo; sync de cada entidade nova (reenvio, dois aparelhos); PDF de auditoria gerado com dados do seed; widget tests do modo terminal (PIN, inatividade).

**Dados do seed (cmd/seed):** acrescentar ao lote ativo: 3 pontos de isca com inspeções, 10 medições de cloro, 1 limpeza de caixa, 5 tarefas (1 atrasada), 1 NF-e de ração, 6 lançamentos de caixa e 1 ciclo de galpão com vazio concluído.

**Dependências novas:** nenhuma obrigatória no backend. No Flutter, um leitor de código de barras OSS, compatível com Flutter 3.38 (por exemplo `mobile_scanner`, BSD-3, a conferir no `pub.dev`) e, para voz local, a avaliação de um pacote de captura de áudio já presente no projeto. Registrar nome, versão e licença no relatório.

**Modelo sugerido:** Sonnet para os itens 1, 3, 4, 5, 9 e 10 (CRUD, parser e PDF). Opus para os itens 2 (papéis e linha do tempo), 7 (terminal e segurança) e 6 (motor de fórmula reutilizável). Um agente por fatia, na ordem 4, 3, 6, 2, 7, 1, 5, 8, 9, 10, 11.

**Fora do pacote (decisões a levar ao usuário):** L10 (plano comercial, cobrança por aves, usuários e propriedades, Pix), L8 (pagamento de funcionários), L9 (impressão térmica), L11 (WhatsApp bidirecional) e I7 (perfis de dispositivos de fabricantes).

### 7.3 Estimativa de volume por faixa de migration

| Faixa | Conteúdo |
|---|---|
| 000900–000909 | `caixa_*` |
| 000910–000919 | `tarefas`, `tarefa_execucoes`, `lote_eventos`, papel `operador` |
| 000920–000929 | pragas |
| 000930–000939 | cloro e higienização |
| 000940–000949 | `documentos_fiscais` |
| 000950–000959 | simulações e fórmulas |
| 000960–000969 | terminais e PINs |
| 000970–000979 | ciclos do galpão |
| 000980–000989 | romaneios |
| 000990–000999 | reserva (índices, ajustes, seed de configuração) |

## 8. Riscos e ressalvas

- **Fontes limitadas:** o site da Avetech é uma página de marketing única, sem documentação técnica. Parte do que é "tem" vem só do site e do histórico da App Store. Nada foi testado no produto.
- **Comparação desigual:** postura e corte têm métricas e rotinas diferentes. A Avetech cobre o que o produtor de postura precisa. As lacunas aqui são de **camada operacional e administrativa**, não de zootecnia.
- **Escopo de D70:** o eGranja não tem usuários nem ambiente, então o P3-D pode redesenhar o papel `operador` e o financeiro sem retrocompatibilidade.
- **Risco de dispersão:** o eGranja já tem 9 pacotes. O P3-D soma 10 itens. Se for preciso cortar, os itens 4, 3 e 6 entregam mais valor por esforço, e o 11 é o primeiro a sair.
- **Validação veterinária:** faixa de cloro, periodicidade de inspeção de pragas e vazio sanitário mínimo precisam do aval do veterinário (persona 16-C) antes de ir para a configuração padrão.
- **Perfil de preço:** os preços da Avetech são de um produto de postura de baixa escala. Não servem de âncora direta para o eGranja.
