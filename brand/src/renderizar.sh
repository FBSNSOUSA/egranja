#!/bin/sh
# Renderiza os PNGs e o favicon.ico da marca Granjex.
# Roda num container Alpine descartável (librsvg + ImageMagick), sem instalar nada no host:
#
#   docker run --rm -v <repo>/brand:/brand -v <pasta_fontes>:/fonts alpine:3.22 sh /brand/src/renderizar.sh
#
# <pasta_fontes> é a pasta preenchida por extrair_glifos.py (Barlow e Inter, SIL OFL 1.1).
set -eu
apk add --no-cache -q rsvg-convert imagemagick fontconfig >/dev/null
mkdir -p /usr/share/fonts/granjex
cp /fonts/*.ttf /usr/share/fonts/granjex/
fc-cache -f >/dev/null

B=/brand
A=$B/src/aplicacoes
P=$B/png
mkdir -p $P/icone $P/android $P/favicon $P/redes $P/logo $P/modulos

r() { rsvg-convert -w "$2" -h "$3" "$1" -o "$4"; }
rw() { rsvg-convert -w "$2" "$1" -o "$3"; }

# Ícone do app
r $A/icone-app.svg 1024 1024 $P/icone/icone-1024.png
r $A/icone-app.svg 512 512 $P/icone/icone-512.png
r $A/icone-maskable.svg 512 512 $P/icone/icone-maskable-512.png
r $A/icone-maskable.svg 192 192 $P/icone/icone-maskable-192.png
r $A/icone-app.svg 192 192 $P/icone/icone-192.png

# Android adaptativo (108 dp = 432 px; zona segura de 66%)
r $A/android-foreground.svg 432 432 $P/android/ic_launcher_foreground.png
r $A/android-background.svg 432 432 $P/android/ic_launcher_background.png
r $A/android-monochrome.svg 432 432 $P/android/ic_launcher_monochrome.png

# Favicon (versão de traço reforçado) e apple-touch-icon
for s in 16 32 48; do r $A/favicon-grade16.svg $s $s $P/favicon/favicon-$s.png; done
magick $P/favicon/favicon-16.png $P/favicon/favicon-32.png $P/favicon/favicon-48.png $P/favicon/favicon.ico
r $A/icone-app.svg 180 180 $P/favicon/apple-touch-icon-180.png

# Redes e lojas
r $A/google-play-destaque.svg 1024 500 $P/redes/google-play-destaque-1024x500.png
r $A/avatar.svg 1080 1080 $P/redes/avatar-1080.png
r $A/youtube-capa.svg 2560 1440 $P/redes/youtube-capa-2560x1440.png
r $A/linkedin-capa.svg 1584 396 $P/redes/linkedin-capa-1584x396.png
r $A/instagram-card.svg 1080 1350 $P/redes/instagram-card-1080x1350.png

# Logos (fundo transparente)
for f in $B/logo/*.svg; do
  n=$(basename "$f" .svg)
  case "$n" in
    *simbolo*) rw "$f" 512 "$P/logo/$n.png" ;;
    *) rw "$f" 1200 "$P/logo/$n.png" ;;
  esac
done
for f in $B/logo/modulos/*.svg; do rw "$f" 1200 "$P/modulos/$(basename "$f" .svg).png"; done

# Exploração de conceitos: uma prancha por conceito (cor, uma cor, ícone e ícone a 16 px ampliado)
if [ -d $B/exploracao ]; then
  for f in $B/exploracao/*-icone.svg; do
    c=$(basename "$f" -icone.svg)
    E=$B/exploracao
    rw $E/$c.svg 240 /tmp/c1.png
    rw $E/$c-mono.svg 240 /tmp/c2.png
    r $E/$c-icone.svg 240 240 /tmp/c3.png
    r $E/$c-icone.svg 16 16 /tmp/c16.png
    magick /tmp/c16.png -filter point -resize 240x240 /tmp/c4.png
    magick -background white /tmp/c1.png /tmp/c2.png /tmp/c3.png /tmp/c4.png -bordercolor white -border 20 +append $E/$c-prancha.png
  done
fi

# Prancha de revisão visual (não vai para o kit): tamanhos pequenos ampliados sem suavização
if [ -n "${REVISAO:-}" ]; then
  mkdir -p /revisao
  for s in 16 32 48; do magick $P/favicon/favicon-$s.png -filter point -resize 192x192 /revisao/fav-$s.png; done
  rw $B/logo/granjex-horizontal.svg 120 /tmp/h120.png
  rw $B/logo/granjex-simbolo.svg 24 /tmp/s24.png
  magick /tmp/s24.png -filter point -resize 192x192 /revisao/simbolo-24.png
  magick -background '#F6F7F3' /revisao/fav-16.png /revisao/fav-32.png /revisao/fav-48.png /revisao/simbolo-24.png +append /revisao/pequenos.png
  magick $P/redes/avatar-1080.png \( +clone -alpha extract -fill black -colorize 100 -fill white -draw "circle 540,540 540,0" \) -alpha off -compose copy_opacity -composite -resize 360x360 /revisao/avatar-circulo.png
  magick $P/icone/icone-1024.png -resize 360x360 \( +clone -alpha extract -fill black -colorize 100 -fill white -draw "roundrectangle 0,0 359,359 80,80" \) -alpha off -compose copy_opacity -composite /revisao/icone-ios.png
  magick $P/android/ic_launcher_background.png $P/android/ic_launcher_foreground.png -composite \( -size 432x432 xc:black -fill white -draw "circle 216,216 216,0" \) -alpha off -compose copy_opacity -composite -fill none -stroke red -draw "circle 216,216 216,73" /revisao/android-circulo.png
  magick $P/logo/granjex-horizontal.png -background white -flatten -resize 600x /revisao/horizontal.png
  magick $P/logo/granjex-horizontal-negativo.png -background '#0E3B21' -flatten -resize 600x /revisao/horizontal-neg.png
  magick $P/logo/granjex-empilhado.png -background white -flatten -resize 300x /revisao/empilhado.png
  magick -background white /revisao/horizontal.png /revisao/horizontal-neg.png /tmp/h120.png -gravity west -append /revisao/logos.png
  magick $P/icone/icone-1024.png -colorspace Gray -resize 240x /revisao/icone-cinza.png
  for f in $B/manual/img/*.svg; do rw "$f" 900 /revisao/manual-$(basename "$f" .svg).png; done
  magick -background white /revisao/icone-ios.png /revisao/avatar-circulo.png /revisao/android-circulo.png -gravity center +append /revisao/apps.png
fi
echo "PNGs gerados em brand/png"
