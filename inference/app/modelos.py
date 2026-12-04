"""Registro dos modelos e ponto de troca heuristica -> ONNX.

Cada tarefa tem um arquivo ONNX opcional em MODELS_DIR (lista em
modelos.json). Se o arquivo existe, o servico usa o modelo; senao, a
heuristica documentada em MODELS.md. Trocar o modelo = colocar o arquivo
com o contrato de entrada e saida descrito em MODELS.md e reiniciar.
"""

from __future__ import annotations

import json
import os
import pathlib
from functools import lru_cache

RAIZ = pathlib.Path(__file__).resolve().parent.parent


def models_dir() -> pathlib.Path:
    return pathlib.Path(os.environ.get("MODELS_DIR", str(RAIZ / "models")))


@lru_cache(maxsize=1)
def manifest() -> dict:
    return json.loads((RAIZ / "modelos.json").read_text(encoding="utf-8"))


def caminho(tarefa: str) -> pathlib.Path | None:
    """Caminho do ONNX da tarefa, ou None se nao instalado."""
    m = manifest().get(tarefa)
    if not m:
        return None
    p = models_dir() / m["arquivo"]
    return p if p.is_file() else None


def listar() -> list[dict]:
    out = []
    for tarefa, m in manifest().items():
        instalado = caminho(tarefa) is not None
        out.append(
            {
                "tarefa": tarefa,
                "ativo": m["arquivo"] if instalado else m["fallback"],
                "tipo": "onnx" if instalado else "heuristica",
                "versao": m["versao"] if instalado else "1",
                "licenca": m["licenca"] if instalado else "codigo proprio",
                "origem": m["origem"],
            }
        )
    return out
