"""Escore de cama 0-4 por textura e umidade aparente (F1).

Escala (a validar pelo veterinario, inspirada no Welfare Quality): 0 seca e
solta; 1 seca, pouco solta; 2 marca a pegada; 3 gruda na bota; 4 emplastada.

Sem dataset rotulado, o escore e HEURISTICO: cama umida fica mais escura,
lisa (perde a textura de maravalha solta) e com reflexos especulares. O
escore manual do tecnico (entrada manual e rotulagem) e a verdade de campo
usada para medir a concordancia e, depois, treinar o modelo ONNX.

Ponto de troca: se MODELS_DIR/cama.onnx existir, ele substitui a heuristica
(contrato em MODELS.md).
"""

from __future__ import annotations

from functools import lru_cache

import cv2
import numpy as np

from . import modelos
from .imagem import qualidade, redimensionar

VERSAO_HEURISTICA = "heuristica-cama-v1"
FEATURES = ("brilho", "saturacao", "fracao_escura", "fracao_especular", "textura")


def extrair_features(img: np.ndarray) -> dict:
    img, _ = redimensionar(img, 1024)
    hsv = cv2.cvtColor(img, cv2.COLOR_BGR2HSV)
    s = hsv[..., 1].astype(np.float32) / 255.0
    v = hsv[..., 2].astype(np.float32) / 255.0
    cinza = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY).astype(np.float32)
    media = cv2.blur(cinza, (9, 9))
    desvio = np.sqrt(np.maximum(cv2.blur(cinza * cinza, (9, 9)) - media * media, 0))
    return {
        "brilho": float(v.mean()),
        "saturacao": float(s.mean()),
        "fracao_escura": float((v < 80 / 255).mean()),
        "fracao_especular": float(((v > 235 / 255) & (s < 40 / 255)).mean()),
        "textura": float(np.clip(desvio.mean() / 64.0, 0, 1)),
    }


def escore_heuristico(f: dict) -> float:
    """Indice de umidade aparente (0-1) convertido para a escala 0-4."""
    umidade = (
        0.40 * (1 - f["brilho"])
        + 0.20 * f["fracao_escura"]
        + 0.25 * (1 - f["textura"])
        + 0.15 * min(1.0, f["fracao_especular"] * 20)
    )
    return float(np.clip((umidade - 0.2) / 0.6 * 4, 0, 4))


@lru_cache(maxsize=1)
def _sessao():
    p = modelos.caminho("cama")
    if p is None:
        return None
    import onnxruntime as ort

    return ort.InferenceSession(str(p), providers=["CPUExecutionProvider"])


def _escore_onnx(sess, img: np.ndarray, f: dict) -> float:
    entrada = sess.get_inputs()[0]
    if entrada.name == "imagem":  # [1,3,224,224] RGB normalizado 0-1
        x = cv2.resize(cv2.cvtColor(img, cv2.COLOR_BGR2RGB), (224, 224)).astype(np.float32) / 255.0
        x = np.transpose(x, (2, 0, 1))[None, ...]
    else:  # "features": [1,5] na ordem de FEATURES
        x = np.array([[f[k] for k in FEATURES]], dtype=np.float32)
    y = sess.run(None, {entrada.name: x})[0]
    return float(np.clip(np.asarray(y).reshape(-1)[0], 0, 4))


def analisar(img: np.ndarray, escore_manual: float | None = None) -> dict:
    q = qualidade(img)
    f = extrair_features(img)
    sess = _sessao()
    if sess is not None:
        escore, modelo, confianca = _escore_onnx(sess, img, f), "cama.onnx", 0.6
    else:
        escore, modelo, confianca = escore_heuristico(f), VERSAO_HEURISTICA, 0.35
    if not q["ok"]:
        confianca *= 0.5
    out = {
        "escore": round(escore, 2),
        "classe": int(round(escore)),
        "confianca": round(confianca, 2),
        "modelo": modelo,
        "features": {k: round(v, 4) for k, v in f.items()},
        "qualidade": q,
    }
    if escore_manual is not None:
        out["escore_manual"] = float(escore_manual)
        out["diferenca_manual"] = round(escore - float(escore_manual), 2)
    return out
