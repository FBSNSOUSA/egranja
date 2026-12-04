"""Baixa no build da imagem os modelos listados em modelos.json e confere o
sha256. Modelos sem URL (ainda nao treinados) ficam de fora: o servico usa a
heuristica correspondente (veja MODELS.md)."""

import hashlib
import json
import pathlib
import sys
import urllib.request


def main(manifest: str, destino: str) -> int:
    dados = json.loads(pathlib.Path(manifest).read_text(encoding="utf-8"))
    pasta = pathlib.Path(destino)
    pasta.mkdir(parents=True, exist_ok=True)
    for nome, m in dados.items():
        if not m.get("url"):
            print(f"[modelos] {nome}: sem peso aberto publicado; usa {m['fallback']}")
            continue
        with urllib.request.urlopen(m["url"], timeout=120) as r:  # noqa: S310 (URL fixa do manifest)
            conteudo = r.read()
        soma = hashlib.sha256(conteudo).hexdigest()
        if soma != m["sha256"]:
            print(f"[modelos] {nome}: sha256 divergente ({soma})", file=sys.stderr)
            return 1
        (pasta / m["arquivo"]).write_bytes(conteudo)
        print(f"[modelos] {nome}: {m['arquivo']} {m['versao']} ({m['licenca']}) ok")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2]))
