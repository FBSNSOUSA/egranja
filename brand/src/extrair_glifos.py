"""Baixa as fontes OFL (Google Fonts) e extrai o contorno das letras do logotipo.

Roda dentro de um container, sem instalar nada no sistema:
  docker run --rm -v <brand/src>:/src -v <pasta_fontes>:/fonts python:3.12-slim \
    sh -c "pip install -q fonttools && python /src/extrair_glifos.py /fonts /src/glifos.json"

O JSON gerado fica versionado, então o gerador de SVG não precisa de rede.
"""
import json
import os
import sys
import urllib.request

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont

BASE = "https://raw.githubusercontent.com/google/fonts/main/ofl/"
FONTES = {
    "Barlow-Bold.ttf": "barlow/Barlow-Bold.ttf",
    "Barlow-SemiBold.ttf": "barlow/Barlow-SemiBold.ttf",
    "Barlow-Medium.ttf": "barlow/Barlow-Medium.ttf",
    "Barlow-Regular.ttf": "barlow/Barlow-Regular.ttf",
    "Inter.ttf": "inter/Inter%5Bopsz,wght%5D.ttf",
    "OFL-Barlow.txt": "barlow/OFL.txt",
    "OFL-Inter.txt": "inter/OFL.txt",
}

pasta, saida = sys.argv[1], sys.argv[2]
os.makedirs(pasta, exist_ok=True)
for nome, caminho in FONTES.items():
    destino = os.path.join(pasta, nome)
    if not os.path.exists(destino):
        urllib.request.urlretrieve(BASE + caminho, destino)


def glifos(arquivo, texto):
    f = TTFont(os.path.join(pasta, arquivo))
    cmap, gs = f.getBestCmap(), f.getGlyphSet()
    out = {}
    for ch in sorted(set(texto)):
        nome = cmap[ord(ch)]
        pen = SVGPathPen(gs)
        # inverte o eixo Y: na fonte ele cresce para cima, no SVG para baixo
        gs[nome].draw(TransformPen(pen, (1, 0, 0, -1, 0, 0)))
        out[ch] = {"d": pen.getCommands(), "adv": gs[nome].width}
    return {
        "upm": f["head"].unitsPerEm,
        "capHeight": f["OS/2"].sCapHeight,
        "xHeight": f["OS/2"].sxHeight,
        "glifos": out,
    }


LETRAS = "GRANJEXgranjexCORTEPOSTURASUÍNOSLEITEPISCICULTURAMATRIZES "
json.dump(
    {
        "fonte": "Barlow (SIL OFL 1.1), contornos extraídos com fontTools",
        "bold": glifos("Barlow-Bold.ttf", LETRAS),
        "semibold": glifos("Barlow-SemiBold.ttf", LETRAS),
    },
    open(saida, "w", encoding="utf-8"),
    ensure_ascii=False,
)
print("glifos extraídos")
