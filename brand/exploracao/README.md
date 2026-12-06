# Exploração do símbolo

Quatro caminhos desenhados antes de fechar o símbolo, com o mesmo verde e âmbar para a comparação ser justa. Cada um tem a versão em cor, em uma cor, o ícone e uma prancha (`*-prancha.png`: cor, uma cor, ícone e ícone renderizado a 16 px e ampliado sem suavização). `visao-geral.png` junta as quatro pranchas. Gerados por `src/exploracao.mjs` e `src/renderizar.sh`.

![Os quatro conceitos](visao-geral.png)

## Referência de mercado (só para diferenciar, nada copiado)

Uma busca na web (dezembro de 2026) levantou softwares de gestão do agro e da avicultura presentes no Brasil: Agriness (S4 para suínos, P4 para frango de corte e Presence para assistência técnica), Aegro (agricultura), Farmbrite (fazenda em geral), Avetech (poedeiras) e 123POULTRY. A busca confirmou os produtos, mas não trouxe os logos. A leitura visual abaixo é a percepção geral do setor e **deve ser conferida nas lojas antes do registro da marca**: muito verde com folha, broto ou faixas de lavoura nas marcas de agricultura, e ave, ovo ou silhueta de animal nas de pecuária e avicultura. Por isso evitamos as duas coisas: folha e faixa de lavoura parecem "mais um do agro", e o animal prende a marca a uma espécie.

Também não foi feita busca de anterioridade no INPI: ela é necessária antes de registrar o nome e o símbolo.

## Notas (1 a 5)

| Critério | A. G-galpão | B. Monograma GX | C. Sulcos | D. X de grãos |
|---|:-:|:-:|:-:|:-:|
| Simplicidade e memorabilidade | 5 | 3 | 3 | 4 |
| Legibilidade em 16 px e no ícone | 4* | 3 | 2 | 3 |
| Funciona em uma cor | 5 | 4 | 3 | 5 |
| Independe de espécie animal | 5 | 5 | 5 | 4 |
| Diferencia dos concorrentes | 4 | 3 | 2 | 3 |
| Escala para os módulos futuros | 5 | 3 | 3 | 3 |
| **Total (30)** | **28** | **21** | **18** | **22** |

\* Com a versão de traço reforçado e o favicon desenhado na grade de 16 px, chega a 5 (veja `png/favicon/`).

## Por que o A venceu

- **Conta a história do produto num traço só:** o G de Granjex é o oitão de um galpão, o lugar onde o app é usado. A barra âmbar é a luz da campânula e o "ponto" do slogan.
- **Serve para qualquer criação:** galpão existe na avicultura, na suinocultura, no compost barn do leite e nas matrizes. Não tem ave, pena, ovo ou crista.
- **Fica de pé pequeno:** formas retas, ângulos firmes e uma única peça de destaque. Em 16 px, a versão em grade de pixel mantém o telhado, o G e a barra.
- **Não parece concorrente:** nada de folha, broto ou silhueta de animal.
- **Aceita os módulos:** o símbolo não muda; o módulo entra como selo ao lado do logotipo (`logo/modulos/`).

## Descartados e o motivo

- **B. Monograma GX:** a ideia de juntar o G e o X é boa no papel, mas o X dentro do G vira ruído em 16 px (a prancha mostra a mancha) e o conjunto lembra um logotipo de construtora ou de empresa de TI. Não diz nada sobre o campo.
- **C. Sulcos de plantio:** o caminho mais comum do agro (faixas diagonais num círculo). Some no meio dos concorrentes, vira listras indistintas em 16 px e remete a lavoura, não a criação.
- **D. X de grãos:** memorável e bonito em cor, mas lido como flor, trevo ou hélice. Em uma cor perde a ideia de grão, e o âmbar num só grão parece um defeito. Ficou como inspiração para o "X sutil de grão": a barra âmbar do G cumpre esse papel.

## Refinamentos aplicados ao A

1. **De casa a galpão:** a primeira versão (telhado a 39°, sem beiral) parecia ícone de imobiliária. O caimento baixou para 24°, o telhado ganhou beiral à esquerda e o símbolo ficou mais largo que alto (100 × 82), como o oitão de um galpão.
2. **Pontas retas na vertical:** as pontas do telhado foram cortadas na vertical em vez de perpendiculares ao traço, o que limpa a silhueta e casa com as letras retas da Barlow.
3. **Espessura:** o traço passou de 14 para 16 unidades na grade de 120 (13,3% da largura final), próximo da haste da Barlow Bold na altura usada no logotipo, para o símbolo e as letras pesarem igual.
4. **Barra âmbar:** uma peça separada que encosta por dentro na parede direita, com a mesma espessura do traço, em vez de atravessar a parede (o que criava um degrau de cor na quina).
5. **Versões pequenas:** traço de 22 unidades para 24 a 48 px, e o favicon redesenhado na grade de 16 px com cada traço em pixel inteiro.
6. **Centro óptico:** nos ícones, o símbolo anda 1,5% para a direita, porque o beiral pesa à esquerda.
