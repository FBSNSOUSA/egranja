import numpy as np
import pytest

from app import som, vad
from app.imagem import ErroEntrada

from .conftest import SR, VADFalso, galpao, wav


def test_carrega_wav_e_reamostra():
    t = np.arange(5 * 44100) / 44100
    estereo = np.stack([0.1 * np.sin(2 * np.pi * 440 * t)] * 2, axis=1).astype(np.float32)
    y = som.carregar(wav(estereo, sr=44100))
    assert y.ndim == 1
    assert abs(len(y) / SR - 5) < 0.01


def test_audio_invalido():
    with pytest.raises(ErroEntrada):
        som.carregar(b"isto nao e audio")


def test_features_e_indices(sem_fala):
    r = som.analisar(galpao(30, tosses=0), sem_fala)
    assert r["qualidade"]["ok"], r
    assert r["vocalizacoes_min"] > 60  # 2 vocalizacoes por segundo
    assert 0 <= r["indice_respiratorio"] <= 100
    assert 0 <= r["indice_estresse"] <= 100
    assert set(r["features"]) >= {"centroide_hz", "planicidade", "energia_2000_4000hz"}


def test_tosses_aumentam_indice_respiratorio(sem_fala):
    calmo = som.analisar(galpao(30, tosses=0), sem_fala)
    tosse = som.analisar(galpao(30, tosses=15), sem_fala)
    assert tosse["eventos_tosse_min"] > calmo["eventos_tosse_min"]
    assert tosse["indice_respiratorio"] > calmo["indice_respiratorio"]


def test_trechos_de_fala_sao_descartados():
    r = som.analisar(galpao(40), VADFalso([(10, 15)]))
    assert r["fala_descartada"]
    assert r["fala_s"] == pytest.approx(5.6, abs=0.3)  # 5 s + margem de 0,3 s
    assert r["duracao_util_s"] == pytest.approx(40 - r["fala_s"], abs=0.1)


def test_muita_fala_rejeita():
    r = som.analisar(galpao(30), VADFalso([(0, 25)]))
    assert not r["qualidade"]["ok"]
    assert any("voz humana" in m for m in r["qualidade"]["motivos"])
    assert "features" not in r


def test_gravacao_curta_rejeita(sem_fala):
    r = som.analisar(galpao(8), sem_fala)
    assert not r["qualidade"]["ok"]


def test_segmentos_fala_com_margem():
    p = np.zeros(100, np.float32)
    p[20:40] = 1
    segs = vad.segmentos_fala(p)
    assert len(segs) == 1
    ini, fim = segs[0]
    assert ini == pytest.approx(20 * 0.032 - 0.3, abs=0.01)
    assert fim == pytest.approx(40 * 0.032 + 0.3, abs=0.01)


def test_vad_carregado_roda_no_ruido():
    detector = vad.carregar()
    p = detector.probabilidades(galpao(3))
    assert len(p) == int(3 * SR) // 512
    assert np.all((p >= 0) & (p <= 1))


def test_vad_heuristico_detecta_voz_sintetica():
    # vogal sintetica: F0 de 140 Hz com harmonicos ate 3 kHz (banda de voz)
    t = np.arange(int(2 * SR)) / SR
    voz = sum(np.sin(2 * np.pi * 140 * k * t) / k for k in range(1, 20)).astype(np.float32) * 0.1
    y = np.concatenate([np.random.default_rng(0).normal(0, 0.002, 2 * SR).astype(np.float32), voz])
    p = vad.EnergiaVAD().probabilidades(y)
    meio = len(p) // 2
    assert p[meio + 5 :].mean() > 0.8
    assert p[: meio - 5].mean() < 0.1
