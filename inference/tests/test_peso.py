import numpy as np
import pytest

from app import peso

from .conftest import foto_aves


def test_detecta_marcador_e_escala():
    img, _ = foto_aves()
    r = peso.detectar_marcador(img)
    assert r is not None
    cm_por_px, cantos = r
    assert cm_por_px == pytest.approx(0.1, rel=0.03)
    assert cantos.shape == (4, 2)


def test_conta_aves_e_mede_area():
    img, area_real = foto_aves(n=6)
    r = peso.analisar(img)
    assert r["qualidade"]["ok"], r
    assert r["contagem"] == 6
    assert r["area_media_cm2"] == pytest.approx(area_real, rel=0.06)


def test_peso_segue_alometria():
    img, _ = foto_aves(n=6)
    r = peso.analisar(img, coef_a=0.5, coef_b=1.5)
    esperado = 0.5 * r["area_media_cm2"] ** 1.5
    assert r["peso_medio_g"] == pytest.approx(esperado, rel=0.02)
    assert r["intervalo_inf_g"] <= r["peso_medio_g"] <= r["intervalo_sup_g"]
    assert r["uniformidade_pct"] == 100.0  # aves identicas


def test_ave_maior_pesa_mais():
    pequenas = peso.analisar(foto_aves(eixos=(40, 28))[0])
    grandes = peso.analisar(foto_aves(eixos=(70, 48))[0])
    assert grandes["peso_medio_g"] > pequenas["peso_medio_g"]


def test_sem_marcador_recusa():
    img, _ = foto_aves(com_marcador=False)
    r = peso.analisar(img)
    assert not r["qualidade"]["ok"]
    assert any("ArUco" in m for m in r["qualidade"]["motivos"])


def test_poucas_aves_recusa():
    img, _ = foto_aves(n=2)
    r = peso.analisar(img)
    assert not r["qualidade"]["ok"]


def test_estatisticas_cv_uniformidade():
    s = peso.estatisticas(np.array([900.0, 1000.0, 1100.0, 1500.0]))
    assert s["peso_medio_g"] == 1125.0
    assert s["uniformidade_pct"] == 25.0  # so 1100 fica a +-10% de 1125
    assert s["cv_pct"] > 0


def test_gera_marcador_png():
    png = peso.gerar_marcador(200)
    assert png[:8] == b"\x89PNG\r\n\x1a\n"
