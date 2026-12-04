"""Bioacustica do galpao: VAD, features espectrais e indices (F3).

Os indices sao HEURISTICOS (sem classificador treinado; D51):
- indice_respiratorio (0-100): taxa de eventos impulsivos de banda larga e
  curtos (candidatos a tosse/espirro) por minuto de audio util;
- indice_estresse (0-100): taxa de vocalizacao (picos de energia em 2-5 kHz)
  e deslocamento do centroide espectral para o agudo.
O valor absoluto nao se compara entre galpoes: o backend usa a tendencia
contra a linha de base do proprio galpao.

LGPD: os trechos com voz humana (VAD) sao removidos ANTES de qualquer
feature; o servico nao devolve audio.
"""

from __future__ import annotations

import io

import librosa
import numpy as np
import soundfile as sf
from scipy.signal import butter, find_peaks, sosfilt

from . import vad as vadmod
from .imagem import ErroEntrada

SR = 16000
VERSAO = "heuristica-som-v1"
DURACAO_MIN_S = 20.0
DURACAO_MAX_S = 120.0
BANDAS = ((150, 1000), (1000, 2000), (2000, 4000), (4000, 8000))


def carregar(dados: bytes) -> np.ndarray:
    """Le WAV/FLAC/OGG, converte para mono 16 kHz float32."""
    if not dados:
        raise ErroEntrada("arquivo vazio")
    try:
        y, sr = sf.read(io.BytesIO(dados), dtype="float32", always_2d=True)
    except Exception as e:  # noqa: BLE001
        raise ErroEntrada("audio invalido (aceitos: WAV, FLAC, OGG)") from e
    y = y.mean(axis=1)
    if sr != SR:
        y = librosa.resample(y, orig_sr=sr, target_sr=SR)
    return y[: int(DURACAO_MAX_S * SR)].astype(np.float32)


def _remover_trechos(y: np.ndarray, segs: list[tuple[float, float]]) -> np.ndarray:
    manter = np.ones(len(y), dtype=bool)
    for ini, fim in segs:
        manter[int(ini * SR) : int(fim * SR)] = False
    return y[manter]


def features(y: np.ndarray) -> dict:
    """Features espectrais do audio ja sem fala."""
    sos = butter(4, 150, btype="highpass", fs=SR, output="sos")
    y = sosfilt(sos, y).astype(np.float32)
    hop = 256
    S = np.abs(librosa.stft(y, n_fft=1024, hop_length=hop)) + 1e-10
    P = S**2
    freqs = librosa.fft_frequencies(sr=SR, n_fft=1024)
    total = P.sum()
    bandas = {f"energia_{a}_{b}hz": float(P[(freqs >= a) & (freqs < b)].sum() / total) for a, b in BANDAS}
    centroide = librosa.feature.spectral_centroid(S=S, sr=SR)[0]
    planicidade = librosa.feature.spectral_flatness(S=S)[0]
    minutos = len(y) / SR / 60

    # vocalizacoes: picos de energia na banda 2-5 kHz
    voc_db = 10 * np.log10(P[(freqs >= 2000) & (freqs <= 5000)].sum(axis=0))
    picos_voc, _ = find_peaks(voc_db, height=np.median(voc_db) + 6, prominence=6, distance=6)

    # eventos impulsivos de banda larga e curtos (candidatos a tosse/espirro)
    larga_db = 10 * np.log10(P[(freqs >= 500)].sum(axis=0))
    base = np.median(larga_db)
    picos, _ = find_peaks(larga_db, height=base + 10, prominence=8, distance=12)
    eventos = 0
    quadro_s = hop / SR
    for p in picos:
        if planicidade[p] < 0.2:
            continue  # tonal: vocalizacao, nao tosse
        metade = larga_db[p] - 6
        i = j = p
        while i > 0 and larga_db[i - 1] > metade:
            i -= 1
        while j < len(larga_db) - 1 and larga_db[j + 1] > metade:
            j += 1
        if (j - i + 1) * quadro_s <= 0.4:
            eventos += 1

    mel = librosa.feature.melspectrogram(S=P, sr=SR, n_mels=64)
    mfcc = librosa.feature.mfcc(S=librosa.power_to_db(mel), n_mfcc=13)
    return {
        **bandas,
        "centroide_hz": float(centroide.mean()),
        "planicidade": float(planicidade.mean()),
        "rms_db": float(10 * np.log10(np.mean(y**2) + 1e-12)),
        "vocalizacoes_min": float(len(picos_voc) / minutos) if minutos > 0 else 0.0,
        "eventos_tosse_min": float(eventos / minutos) if minutos > 0 else 0.0,
        "mfcc_media": [round(float(v), 3) for v in mfcc.mean(axis=1)],
    }


def indices(f: dict) -> tuple[float, float]:
    respiratorio = 100 * (1 - np.exp(-f["eventos_tosse_min"] / 6))
    comp_voc = np.clip(f["vocalizacoes_min"] / 150, 0, 1)
    comp_cent = np.clip((f["centroide_hz"] - 1500) / 2500, 0, 1)
    estresse = 100 * (0.6 * comp_voc + 0.4 * comp_cent)
    return round(float(respiratorio), 1), round(float(estresse), 1)


def analisar(y: np.ndarray, detector=None) -> dict:
    detector = detector or vadmod.carregar()
    duracao = len(y) / SR
    motivos: list[str] = []
    if duracao < DURACAO_MIN_S:
        motivos.append(f"gravacao curta ({duracao:.0f} s): grave de 30 a 60 s")
    if np.mean(np.abs(y) > 0.99) > 0.01:
        motivos.append("audio saturado: afaste o celular de ventiladores e motores")
    if np.sqrt(np.mean(y**2)) < 1e-4:
        motivos.append("gravacao silenciosa: confira o microfone")

    probs = detector.probabilidades(y)
    segs = vadmod.segmentos_fala(probs)
    fala_s = float(sum(b - a for a, b in segs))
    if duracao > 0 and fala_s / duracao > 0.5:
        motivos.append("voz humana na maior parte da gravacao: grave sem ninguem falando")

    base = {
        "modelo": VERSAO,
        "vad": detector.nome,
        "duracao_s": round(duracao, 2),
        "fala_s": round(fala_s, 2),
        "fala_descartada": bool(segs),
        "segmentos_fala": [list(s) for s in segs],
    }
    if motivos:
        return {**base, "qualidade": {"ok": False, "motivos": motivos}}

    util = _remover_trechos(y, segs)
    f = features(util)
    resp, estresse = indices(f)
    return {
        **base,
        "duracao_util_s": round(len(util) / SR, 2),
        "features": f,
        "indice_respiratorio": resp,
        "indice_estresse": estresse,
        "eventos_tosse_min": round(f["eventos_tosse_min"], 2),
        "vocalizacoes_min": round(f["vocalizacoes_min"], 2),
        "confianca": 0.3,
        "qualidade": {"ok": True, "motivos": []},
    }
