"""Decodificacao e checagem de qualidade de fotos (comum a cama e peso)."""

from __future__ import annotations

import cv2
import numpy as np


class ErroEntrada(ValueError):
    """Arquivo invalido (vira HTTP 422)."""


def decodificar(dados: bytes) -> np.ndarray:
    """Decodifica JPEG/PNG/WebP em BGR. Metadados (EXIF/GPS) sao descartados."""
    if not dados:
        raise ErroEntrada("arquivo vazio")
    arr = np.frombuffer(dados, dtype=np.uint8)
    img = cv2.imdecode(arr, cv2.IMREAD_COLOR)
    if img is None:
        raise ErroEntrada("imagem invalida (aceitos: JPEG, PNG, WebP)")
    return img


def redimensionar(img: np.ndarray, max_lado: int = 1600) -> tuple[np.ndarray, float]:
    """Reduz a imagem para max_lado. Devolve a imagem e o fator aplicado."""
    h, w = img.shape[:2]
    maior = max(h, w)
    if maior <= max_lado:
        return img, 1.0
    f = max_lado / maior
    return cv2.resize(img, (int(w * f), int(h * f)), interpolation=cv2.INTER_AREA), f


def qualidade(img: np.ndarray) -> dict:
    """Brilho medio (0-255) e nitidez (variancia do Laplaciano)."""
    cinza = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
    brilho = float(cinza.mean())
    nitidez = float(cv2.Laplacian(cinza, cv2.CV_64F).var())
    motivos = []
    if brilho < 35:
        motivos.append("foto escura demais: acenda a luz de manejo ou aproxime")
    elif brilho > 235:
        motivos.append("foto estourada: evite sol direto e flash")
    if nitidez < 15:
        motivos.append("foto desfocada: segure firme e toque para focar")
    return {"ok": not motivos, "brilho": round(brilho, 1), "nitidez": round(nitidez, 1), "motivos": motivos}
