# Revisão por personas especialistas

Cada entregável passou por uma rodada de crítica com as personas abaixo, em duas passadas: uma sobre a primeira versão do kit e uma revisão final depois dos ajustes. As personas são papéis de revisão assumidos durante o trabalho (não houve consulta a pessoas reais); os pontos que dependem de gente de verdade estão marcados como **pendente**.

| Persona | Foco |
|---|---|
| **Designer sênior de identidade visual** (branding de produtos digitais e agro) | exploração de conceitos, construção, espessura, kerning, versões pequenas |
| **UX/UI e acessibilidade** (mobile no campo) | legibilidade pequena, contraste ao sol, daltonismo, toque, tipografia, tema Flutter |
| **Social media e marketing digital para o agro** | usuários, bios, formatos, calendário, pilares, CTAs, hashtags, conversão |
| **Avicultura de corte:** zootecnista ou veterinário avícola, técnico de campo de integradora e produtor integrado (Sul e Centro-Oeste) | vocabulário, realismo, biosseguridade e bem-estar, dores, objeções, posts compartilháveis |
| **Generalista em produção animal** | se a marca soa natural para suinocultor, produtor de leite, postura e piscicultura |

---

## 1. Símbolo e logotipo

**Designer de identidade visual**
- Apontou: a primeira versão (telhado a 39°, sem beiral) lia como ícone de imobiliária. Pediu exploração de caminhos diferentes antes de fechar.
- Mudou: 4 conceitos desenhados e pontuados em `exploracao/` (G-galpão 28/30, X de grãos 22, monograma GX 21, sulcos 18). No G-galpão, o caimento caiu para 24°, entrou o beiral à esquerda, as pontas do telhado passaram a ser cortadas na vertical, o traço subiu de 14 para 16 unidades para casar com a haste da Barlow Bold, a barra âmbar deixou de atravessar a parede, o logotipo ganhou ajustes de par (RA, AN, JE, EX) e regra de construção (linha de base no piso, versais até o beiral).

**UX/UI e acessibilidade**
- Apontou: o símbolo comum fica fino abaixo de 32 px; a 16 px a barra e a ponta do telhado viram mancha.
- Mudou: versão `simbolo-pequeno` (traço 22) para 24 a 48 px e favicon desenhado na grade de 16 px, com cada traço em pixel inteiro. Conferido ampliado sem suavização: telhado, G e barra continuam visíveis.
- Apontou: verde e âmbar precisam diferir em claro e escuro, não só em matiz.
- Mudou: diferença de luminância de 3,05:1 conferida pelo script; o ícone em tons de cinza mantém a barra visível.

**Avicultura de corte**
- Apontou: nada de galinha, pintinho ou ovo, que infantiliza; o galpão é reconhecível para quem vive dele. O caimento baixo e o beiral lembram galpão de verdade, não casa.
- Mudou: nenhum ajuste além do que o designer já tinha feito; aprovado.

**Generalista em produção animal**
- Apontou: galpão existe na suinocultura, nas matrizes, na postura e no compost barn do leite. Na piscicultura e no leite a pasto, não há galpão, mas o símbolo é lido como a estrutura da propriedade e não incomoda.
- Mudou: regra no manual (“Arquitetura de marca e expansão”): o símbolo é único para todos os módulos e não ganha variação por espécie.

## 2. Cores e contraste

**UX/UI e acessibilidade**
- Apontou: a cinza de borda (#8A948E) dava 2,9:1 sobre o papel, abaixo dos 3:1 exigidos para componente.
- Mudou: cinza-borda escurecida para #7A847E (3,6:1). A cor “linha” ficou só como divisória decorativa.
- Apontou: âmbar sobre branco dá 2,1:1; vai sumir no sol.
- Mudou: âmbar sobre branco e branco sobre âmbar entraram como **proibidos**; criado o âmbar queimado (#8F4A00, 6,2:1) para texto de alerta.
- Apontou: estados com cor só (semáforo verde, âmbar, vermelho) falham para daltônicos.
- Mudou: `GranjexEstado` no tema Flutter amarra cada estado a um ícone de forma diferente e a um rótulo em texto; o manual mostra o padrão.

**Generalista em produção animal**
- Apontou: as cores de módulo precisam ser distintas entre si e da marca-mãe, sem estereótipo forçado.
- Mudou: paleta de módulos (âmbar, terracota, ameixa, rosado, azul, turquesa), todas com texto do selo aprovado em AA, usadas só no selo.

## 3. Tipografia e tema Flutter

**UX/UI e acessibilidade**
- Apontou: o pacote `google_fonts` baixa a fonte em tempo de execução e falha sem internet, justo no galpão.
- Mudou: o `flutter_theme_sugestao.dart` orienta empacotar Barlow e Inter como asset, com os OFL.txt.
- Apontou: celular Android simples e sol forte pedem corpo mínimo de 16 px, nada de densidade compacta e alvos grandes.
- Mudou: `bodyMedium` 16, `bodyLarge` 18, `VisualDensity.standard`, `MaterialTapTargetSize.padded`, botões com 52 dp de altura, `NavigationBar` de 72 dp com rótulo sempre visível, campos com borda de 3,6:1 e foco de 2 px. Terminal de galpão: alvo de 64 dp (em `tokens.json`).
- Apontou: o ícone da loja e o da tela inicial devem ser o mesmo desenho.
- Mudou: todos os ícones saem do mesmo SVG (fundo verde cheio, símbolo branco, barra âmbar); adaptativo do Android com o símbolo no círculo seguro de 66% e ícone temático monocromático (Android 13+).
- Verificado: o arquivo passa no `flutter analyze` (Flutter 3.38.5) sem avisos.

## 4. Aplicações (capas, card, destaque da Google Play)

**Designer de identidade visual**
- Apontou: no destaque da Play e no LinkedIn, o padrão de fundo parecia uma fileira de casinhas; o lado direito da Play ficava vazio; no card do Instagram, o texto do selo vazava da pílula.
- Mudou: oitões redesenhados largos, de parede baixa e pouco caimento; símbolo grande em verde tom sobre tom à direita da Play, afastado do X do logotipo; pílula alargada; linhas de texto do card reequilibradas.

**UX/UI e acessibilidade**
- Apontou: o padrão de chevrons do YouTube competia com o logotipo.
- Mudou: opacidade de 0,55 para 0,35 e a área segura central ficou lisa.

**Avicultura de corte**
- Apontou: “CA = ração ÷ peso vivo” no card está incompleto; o app calcula sobre o peso vivo total.
- Mudou: “ração consumida ÷ peso vivo total”, com “quanto menor, melhor (menos ração por quilo de frango)”, e “mesma data” no lugar de “mesmo dia”, que é como o app calcula (data da última pesagem).
- Apontou: nenhuma imagem de ave; ótimo para biosseguridade e bem-estar. Se usarem foto depois, ninguém no galpão sem paramentação.
- Mudou: regras de imagem no manual e no fim de `redes-sociais.md`.

## 5. Textos (página de vendas, Google Play, redes)

**Avicultura de corte**
- Apontou: o lote do integrado termina na **apanha**; o abate é no frigorífico. A alternativa de slogan “Do alojamento ao abate” soa como de quem não está no galpão.
- Mudou: o manual registra a variante recomendada “Do alojamento à apanha, tudo na mão.” (a decisão final é do cliente) e os textos usam “apanha”. (Superado: o cliente trocou o slogan por “Funciona onde o sinal não chega.”)
- Apontou: “o app lembra o prazo de carência” promete um lembrete que não está documentado.
- Mudou: “cada medicamento fica registrado com o período de carência, para conferir antes da apanha”.
- Apontou: as dores certas são sem sinal no galpão, caderno e planilha, fechamento de lote corrido, cobrança da integradora e visita do técnico sem histórico.
- Mudou: a seção “O problema” foi escrita nessa ordem e com essas palavras.
- Apontou: a objeção nº 1 do integrado é “a integradora já me dá um sistema”.
- Mudou: nova pergunta no FAQ, deixando claro que o Granjex não substitui o sistema da integradora e que não há integração pronta.
- Apontou: post que o produtor compartilha é checklist útil (recepção do lote, vazio sanitário, água no verão), não propaganda.
- Mudou: a ideia nº 3 virou “Recepção do lote: checklist do alojamento”; o calendário tem os dois checklists na semana 4, revisados por veterinário.

**Social media e marketing digital**
- Apontou: CTA só no topo e no fim perde quem decide no meio da página.
- Mudou: “Criar conta grátis” repetido depois da solução, de “Funciona sem internet” e no fim; “Falar com a equipe” para integradoras.
- Apontou: nomes de usuário genéricos e plano B.
- Mudou: `@granjex` em todas as redes, com plano B (`@granjexapp`, `@granjex.app`, `@granjexbr`); a disponibilidade **não foi verificada (pendente)**.
- Apontou: formatos que funcionam com produtor: vídeo vertical curto com legenda queimada, áudio curto no WhatsApp, tutorial no YouTube, live à noite com veterinário.
- Mudou: seção de formatos, pilares com peso, CTAs a usar e a evitar, hashtags do setor (sem hashtag de outra espécie), e `textos/calendario-editorial.md` com as 4 primeiras semanas e métricas sem meta inventada.
- Apontou: “offline” é anglicismo e contradiz o tom de voz.
- Mudou: “sem sinal” / “sem internet” nos textos e no manual; a resposta rápida do WhatsApp virou `/semsinal`.

**UX/UI e acessibilidade**
- Apontou: não prometer iOS nem push no iOS (APNs ainda é limitação conhecida).
- Mudou: o selo da página de vendas diz “Android e navegador” e deixa iOS como pendência comercial.

**Generalista em produção animal**
- Apontou: “granja” é natural para aves e suínos e aceito no leite do Sul (“granja leiteira”); na piscicultura soa estranho. “Lote” funciona em todas (lote de terminação, lote de vacas, lote de alevinos).
- Mudou: o slogan principal fica para a marca toda; no manual, regra de usar “propriedade” quando “granja” não couber. Os textos de lançamento apresentam o Corte como o primeiro módulo e não prometem os outros; o FAQ responde “hoje só corte, sem data para outros”.

## 6. Revisão final (depois dos ajustes)

- **UX/UI:** aprovado. Pendente: testar o ícone em aparelho real (Android de entrada) ao sol e com o modo de alto contraste.
- **Social media:** aprovado. Pendente: conferir disponibilidade dos usuários e gravar o vídeo de 1 minuto citado na página de vendas.
- **Avicultura:** aprovado. Pendente: revisão por veterinário real dos checklists antes de publicar e confirmação de que nenhuma tela usada em screenshot mostra dado de granja real.
- **Generalista:** aprovado para a marca-mãe; o vocabulário de cada módulo futuro deve ser revisto por especialista da espécie quando o módulo existir.
- **Designer:** aprovado. Pendente: busca de anterioridade no INPI para o nome e o símbolo, e conferência visual dos concorrentes nas lojas.
