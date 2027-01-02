# Manual do produtor Granjex

Este manual também está dentro do app, em **Ajuda > Manual de uso**, e abre sem internet.
A cópia do app fica em `flutter_app/assets/manual/manual_do_produtor.md` e tem que ser igual a este arquivo (um teste confere).

## Primeiros passos

Para usar o Granjex você precisa de três coisas: a granja, o galpão e o lote. Na primeira vez, a tela de início mostra o cartão **Vamos começar** com esses três passos.

1. Toque no botão verde do cartão (por exemplo, **Cadastrar minha granja**).
2. Responda uma pergunta por vez e toque em **Continuar**.
3. Na última pergunta de cada passo, toque em **Salvar**.
4. O passo pronto ganha um sinal de certo. O app segue para o próximo.

### Sua granja

Só o nome e a cidade. O resto (endereço, integradora, foto) você completa depois, no menu ☰ > **Tarefas do dia** > **Granjas**.

### Seu galpão

O nome (por exemplo, Galpão 1) e quantas aves cabem nele. Se não souber a capacidade, deixe em branco.

### Primeiro lote

O dia em que os pintinhos chegaram e quantos foram alojados. Origem dos pintinhos, GTA e número do lote na integradora você completa depois.

> Cadastrar a granja e o galpão precisa de internet. O lote pode ser criado sem sinal.

> Se o técnico já cadastrou sua granja e seu galpão, esses passos aparecem prontos. Você só coloca o lote.

## Receber ração

Use quando o caminhão de ração chegar.

1. Na tela de início, toque em **Receber ração**.
2. Em **Quantidade recebida**, digite os quilos da nota fiscal.
3. Em **Tipo de ração**, escolha a fase (Pré-inicial, Inicial, Crescimento ou Finalização).
4. Confira a **Data do recebimento**.
5. Toque em **Salvar recebimento**.

> Nota fiscal, fornecedor e ração vinda de outro criador ficam em **Mais detalhes**. Só abra se precisar.

> Tem a nota na mão? Toque em **Preencher com foto** no topo: o app lê a nota e preenche os campos. Veja **Preencher com foto**, em Outros registros.

## Pesagem

Use quando pesar as aves na balança.

1. Na tela de início, toque em **Pesagem**.
2. Em **Como vai pesar?**, deixe **Por lote** (o mais usado).
3. Em **Aves no grupo**, digite quantas aves estão na balança.
4. Em **Peso total do grupo**, digite o peso que a balança mostrou.
5. Para pesar outro grupo, toque em **Adicionar grupo**.
6. Toque em **Salvar pesagem**. O app calcula o peso médio.

- **Ave a ave**: pese uma ave por vez e toque em **Adicionar**. Dá a média e a uniformidade.
- **Balança**: usa as leituras da balança automática do galpão, se tiver.
- A data, a tara da caixa e a idade da ficha ficam em **Data, tara e pesagem da ficha**.
- Anotou as pesagens no papel? Toque em **Preencher com foto** no topo: todas as pesagens da folha entram na lista.

> Se sair no meio, a pesagem fica guardada como rascunho no celular.

## Mortalidade

Use todo dia, depois de recolher as aves mortas.

1. Na tela de início, toque em **Mortalidade**.
2. Toque no **+** uma vez para cada ave. Cada cartão é um tipo: **Natural**, **Problema locomotor**, **Refugo/caquético** e **Eliminado – outros**.
3. Errou? Toque no **−** para tirar.
4. Confira o **Total do dia**.
5. Toque em **Salvar lançamento do dia**.

- Se não morreu nenhuma ave, toque em **Salvar dia sem baixas**. Isso também conta na ficha.
- Para escrever a causa e uma observação, toque em **Registrar com causa e observação**.
- Anotou no papel? Toque em **Preencher com foto** no topo: o app lê a folha e soma as aves nos cartões.

## Outros registros

No lote, toque em **Outros registros** para ver os registros que não são de todo dia.

### Água

1. Toque em **Água**.
2. Escolha **Leitura do hidrômetro** (o número do visor) ou **Litros**.
3. Digite o valor e toque em **Salvar leitura** ou **Salvar consumo**.

### Foto de anotação

Tire foto da folha de papel onde você anotou pesagem, mortalidade ou a nota da ração. O app lê os números para você.

1. Toque em **Foto de anotação**.
2. Toque em **Tirar foto**. Pegue a folha inteira, de frente, com boa luz.
3. Confira os valores que o app leu. Corrija o que estiver errado.
4. Toque em **Confirmar e salvar**.

> A leitura da foto precisa de internet. Sem sinal, toque em **Digitar os valores**.

### Preencher com foto

Em **Receber ração**, **Pesagem** e **Mortalidade** tem o botão **Preencher com foto**, no topo. Ele lê o papel e já preenche o formulário.

1. Toque em **Preencher com foto**.
2. Toque em **Tirar foto** ou em **Escolher da galeria**.
3. Espere o aviso **Lendo a anotação…** sumir.
4. Confira os números. O que veio da foto fica marcado de verde. O que ficou em **laranja** a IA leu com dúvida: olhe com atenção.
5. Corrija ou apague o que estiver errado e toque em **Salvar**, como sempre.

- Na **Pesagem**, todas as pesagens da folha entram na lista (cada caixa ou cada ave). A tara e as aves por caixa continuam as suas, a não ser que estejam escritas na folha.
- Se a folha tiver mais dias ou mais notas, o app preenche o do dia e avisa. Toque em **Ver tudo da foto** para conferir o resto.
- Nada é salvo sem você tocar em **Salvar**.

> Precisa de internet. Sem sinal, ou se a foto não der para ler, o formulário continua igual: é só digitar.

### Visita técnica

O técnico (ou o dono da granja) registra a visita com os itens avaliados e as orientações. Ao final, toca em **Dar visto e salvar**.

## Trabalhar sem internet

O Granjex foi feito para o galpão, onde o sinal é fraco.

- Tudo o que você registra fica salvo no celular na hora. Aparece a mensagem "salvo no aparelho. O envio ao servidor é automático."
- Sem internet, aparece no alto a faixa **Sem conexão com a internet**.
- Quando a internet volta, o app envia sozinho.
- Na tela de início, a faixa "registros para enviar quando houver sinal" mostra o que ainda não foi. Toque nela e depois em **Enviar agora**.

> Não saia da conta (**Sair**) com registros sem enviar. Eles seriam apagados do celular. Espere a internet voltar.

> Precisam de internet: cadastrar granja e galpão, ler a foto de anotação e gerar o PDF da ficha.

## Fechar o lote e a ficha para a integradora

### A ficha

1. Abra o lote e toque na aba **Ficha**.
2. O cartão **Ficha para a integradora** mostra o que falta lançar.
3. Toque em **Ficha para a integradora** para gerar o PDF e mandar pelo WhatsApp ou e-mail.

> A ficha volta para a integradora no primeiro caminhão. Confira antes do abate.

### Finalizar o lote

1. No lote, na aba **Resumo**, toque em **Finalizar lote**.
2. Preencha **Aves entregues** e **Peso total entregue** (do romaneio).
3. Se sobrou ração, preencha **Sobra de ração**.
4. Toque em **Finalizar lote** e depois em **Confirmar**.
5. No final, toque em **Compartilhar PDF** para mandar o relatório.

> Depois de finalizado, o lote não aceita novos registros.

## Convites e técnico

### Se o técnico cadastrou você

1. Você recebe um link por e-mail ou WhatsApp.
2. Abra o link. Aparecem sua granja e seus galpões.
3. Crie uma senha, marque que aceita o Termo de Uso e toque em **Aceitar convite e entrar**.
4. Entre com seu e-mail e a senha nova.

### Falar com o técnico

- Menu ☰ > **Mensagens**: converse com o técnico dentro do app.
- Menu ☰ > **Ajuda** > **Falar com o técnico no WhatsApp**. Para isso, cadastre antes o número em **Configurações**, no campo **WhatsApp Integrador**.

### Pessoas que ajudam na granja

No menu ☰ > **Operacional** > **Equipe**, você adiciona quem trabalha com você. O papel **Operador** registra o dia a dia, sem ver o financeiro.

## Dúvidas comuns

### Não aparece galpão para escolher no lote

Falta cadastrar o galpão. Na tela do lote, toque em **Cadastrar galpão** (ou **Cadastrar granja**, se ainda não tiver granja).

### Registrei errado. E agora?

Se ainda não foi enviado, toque na faixa de registros para enviar, procure o registro errado e toque em **Descartar**. Depois registre de novo. Se já foi enviado, fale com o técnico.

### A letra está muito grande ou pequena

O app usa o tamanho de letra do celular. Mude em Configurações do Android > Tela > Tamanho da fonte.

### Quero ver o tour de novo

Menu ☰ > **Ajuda** > **Rever o tour**. As dicas dos formulários também voltam.

### O app diz que a fatura está em aberto

Enquanto a fatura não for paga, novos registros ficam guardados no celular. Veja em menu ☰ > **Conta e cobrança** > **Meu plano e faturas**.
