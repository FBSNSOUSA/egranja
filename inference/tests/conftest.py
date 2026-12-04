"""Geradores de fotos e audios sinteticos para os testes."""

from __future__ import annotations

import io

import cv2
import numpy as np
import pytest
import soundfile as sf

SR = 16000


def cama_seca(seed: int = 1) -> np.ndarray:
    """Maravalha clara, solta e com muita textura."""
    rng = np.random.default_rng(seed)
    base = np.full((600, 800, 3), (120, 175, 205), np.float32)  # BGR bege
    ruido = rng.normal(0, 45, (600, 800, 1)).astype(np.float32)
    return np.clip(base + ruido, 0, 255).astype(np.uint8)


def cama_umida(seed: int = 2) -> np.ndarray:
    """Cama escura, lisa (emplastada) e com reflexos de umidade."""
    rng = np.random.default_rng(seed)
    base = np.full((600, 800, 3), (30, 45, 60), np.float32)
    img = np.clip(base + rng.normal(0, 4, (600, 800, 1)), 0, 255).astype(np.uint8)
    for _ in range(60):
        x, y = int(rng.integers(10, 790)), int(rng.integers(10, 590))
        cv2.circle(img, (x, y), int(rng.integers(3, 8)), (250, 250, 250), -1)
    return img


def foto_aves(n: int = 6, eixos=(60, 40), com_marcador: bool = True, lado_px: int = 200) -> tuple[np.ndarray, float]:
    """Cama escura com n aves (elipses brancas) separadas e um ArUco de 20 cm.

    Devolve a imagem e a area real de cada ave em cm2."""
    img = np.full((900, 1400, 3), (40, 60, 80), np.uint8)
    if com_marcador:
        dic = cv2.aruco.getPredefinedDictionary(cv2.aruco.DICT_4X4_50)
        m = cv2.aruco.generateImageMarker(dic, 0, lado_px)
        borda = lado_px // 5
        m = cv2.copyMakeBorder(m, borda, borda, borda, borda, cv2.BORDER_CONSTANT, value=255)
        img[40 : 40 + m.shape[0], 40 : 40 + m.shape[1]] = cv2.cvtColor(m, cv2.COLOR_GRAY2BGR)
    posicoes = [(450 + (i % 4) * 220, 200 + (i // 4) * 220) for i in range(n)]
    for x, y in posicoes:
        cv2.ellipse(img, (x, y), eixos, 15, 0, 360, (235, 240, 245), -1)
    cm_por_px = 20.0 / lado_px
    area_cm2 = np.pi * eixos[0] * eixos[1] * cm_por_px**2
    return img, float(area_cm2)


def jpeg(img: np.ndarray) -> bytes:
    ok, buf = cv2.imencode(".jpg", img, [cv2.IMWRITE_JPEG_QUALITY, 95])
    assert ok
    return buf.tobytes()


def galpao(duracao_s: float = 30, tosses: int = 0, chirps_por_s: float = 2.0, seed: int = 3) -> np.ndarray:
    """Ruido de fundo + vocalizacoes tonais (3 kHz) + tosses (rajadas de banda larga)."""
    rng = np.random.default_rng(seed)
    n = int(duracao_s * SR)
    y = rng.normal(0, 0.003, n).astype(np.float32)
    t = np.arange(int(0.08 * SR)) / SR
    chirp = (0.2 * np.sin(2 * np.pi * 3000 * t) * np.hanning(len(t))).astype(np.float32)
    for k in range(int(duracao_s * chirps_por_s)):
        ini = int((k + 0.3) / chirps_por_s * SR)
        if ini + len(chirp) < n:
            y[ini : ini + len(chirp)] += chirp
    burst_len = int(0.1 * SR)
    for k in range(tosses):
        ini = int((k + 0.5) * n / max(tosses, 1)) % (n - burst_len)
        y[ini : ini + burst_len] += (rng.normal(0, 0.3, burst_len) * np.hanning(burst_len)).astype(np.float32)
    return np.clip(y, -0.98, 0.98)


def wav(y: np.ndarray, sr: int = SR) -> bytes:
    buf = io.BytesIO()
    sf.write(buf, y, sr, format="WAV", subtype="PCM_16")
    return buf.getvalue()


class VADFalso:
    """Marca como fala os intervalos informados (s)."""

    nome = "vad-falso"

    def __init__(self, trechos):
        self.trechos = trechos

    def probabilidades(self, y):
        n = len(y) // 512
        p = np.zeros(n, np.float32)
        for a, b in self.trechos:
            p[int(a * SR / 512) : int(b * SR / 512)] = 1
        return p


@pytest.fixture
def sem_fala():
    return VADFalso([])
