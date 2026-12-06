# Marca Granjex: kit inicial

Identidade da plataforma **Granjex** (hoje “eGranja” no código): gestão de granja no celular, até sem internet. O primeiro módulo é o **Granjex Corte**, para frango de corte. Comece pelo manual: [`manual/index.html`](manual/index.html) (abra no navegador; as imagens são relativas).

**Slogan:** Granjex — Funciona onde o sinal não chega.
**Frase de apoio:** Sua granja sob controle.
**Cores:** verde campo `#1B6E3A` (primária), âmbar campânula `#F2A51A` (destaque), verde mata `#0E3B21`, tinta `#17201B`, papel `#F6F7F3`.
**Fontes:** Barlow (títulos e logotipo) e Inter (texto), ambas SIL OFL 1.1.

## Índice

| Caminho | O que é |
|---|---|
| `manual/index.html` | Manual da marca: conceito, construção, área de proteção, versões, usos incorretos, paleta, tipografia, tom de voz, aplicações e arquitetura de módulos |
| `manual/img/` | Diagramas de construção e de área de proteção |
| `logo/granjex-simbolo*.svg` | Símbolo: cor, `-mono` (tinta), `-negativo` (branco e âmbar para fundo escuro), `-mono-branco` |
| `logo/granjex-simbolo-pequeno*.svg` | Símbolo de traço reforçado para 24 a 48 px |
| `logo/granjex-horizontal*.svg` | Logotipo horizontal nas mesmas quatro versões |
| `logo/granjex-empilhado*.svg` | Logotipo empilhado nas mesmas quatro versões |
| `logo/modulos/granjex-*.svg` | Selos de módulo (só **Corte** existe hoje; os outros são reserva) |
| `png/icone/` | Ícone do app 1024, 512 e 192; maskable da web 512 e 192 |
| `png/android/` | Ícone adaptativo do Android: foreground, background e monochrome, 432 × 432 |
| `png/favicon/` | favicon 16, 32, 48, `favicon.ico` e apple-touch-icon 180 |
| `png/redes/` | Destaque da Google Play 1024 × 500, avatar 1080, capa do YouTube 2560 × 1440, capa do LinkedIn 1584 × 396, card do Instagram 1080 × 1350 |
| `png/logo/`, `png/modulos/` | PNGs transparentes dos logotipos e selos |
| `exploracao/` | Os 4 conceitos de símbolo, as pranchas, as notas e o motivo de cada descarte (`exploracao/README.md`) |
| `textos/pagina-de-vendas.md` | Texto da página de vendas |
| `textos/google-play.md` | Ficha da Google Play, com contagem de caracteres, e legendas de 8 screenshots |
| `textos/redes-sociais.md` | Usuários, bios por rede, pilares, formatos, CTAs, hashtags e 10 ideias de posts |
| `textos/calendario-editorial.md` | As 4 primeiras semanas de conteúdo |
| `tokens.json` | Cores, pares de contraste, fontes, raios, espaçamento e alvos de toque |
| `flutter_theme_sugestao.dart` | `ColorScheme` e `ThemeData` (claro e escuro) para o app, passa no `flutter analyze` |
| `REVISAO_PERSONAS.md` | O que cada persona especialista apontou e o que mudou |
| `src/` | Scripts que geram tudo (abaixo) |

## Como regenerar

Nada é instalado no sistema: os passos com dependência rodam em containers descartáveis, um por vez.

```sh
# 1. (só se mudar o texto do logotipo) baixa as fontes e extrai os contornos para src/glifos.json
docker run --rm -v "$PWD/brand/src:/src" -v "<pasta_fontes>:/fonts" python:3.12-slim \
  sh -c "pip install -q fonttools && python /src/extrair_glifos.py /fonts /src/glifos.json"

# 2. gera os SVGs (Node local, sem dependências)
node brand/src/gerar_svgs.mjs
node brand/src/exploracao.mjs

# 3. renderiza PNGs e favicon.ico (librsvg + ImageMagick no Alpine)
docker run --rm -v "$PWD/brand:/brand" -v "<pasta_fontes>:/fonts" alpine:3.22 sh /brand/src/renderizar.sh

# 4. confere contraste e limites de caracteres
node brand/src/contraste.mjs
node brand/src/contar_play.mjs
```

`<pasta_fontes>` é qualquer pasta local; o passo 1 a preenche com Barlow, Inter e os textos da OFL. As fontes não ficam versionadas aqui.

## Licenças e autoria

- **Desenhos:** símbolo, logotipo, selos, ícones, padrões de fundo, capas, card e diagramas foram **desenhados para o projeto Granjex**, em geometria escrita à mão (`src/gerar_svgs.mjs`). Nenhuma imagem de banco, ícone de terceiros ou ilustração externa foi usada.
- **Logotipo:** as letras de “GRANJEX” e dos selos vêm da **Barlow** (Jeremy Tribby), convertidas em curvas. A SIL OFL 1.1 permite usar a fonte em logotipo e distribuir o desenho resultante.
- **Fontes:** [Barlow](https://fonts.google.com/specimen/Barlow) e [Inter](https://fonts.google.com/specimen/Inter) (Rasmus Andersson), ambas **SIL Open Font License 1.1**, baixadas do repositório `google/fonts`. Ao empacotar no app, inclua o `OFL.txt` de cada família.
- **Ferramentas (todas OSS):** Node.js (MIT), Python e fontTools (MIT), librsvg / `rsvg-convert` (LGPL-2.1+), ImageMagick (licença ImageMagick, tipo Apache 2.0), Alpine Linux, Docker Engine (Apache 2.0). Revisão do manual com Chrome headless (só leitura).
- **Pendências antes de usar comercialmente:** busca de anterioridade da marca no INPI, conferência da disponibilidade de `@granjex` nas redes e da identidade visual dos concorrentes nas lojas.
