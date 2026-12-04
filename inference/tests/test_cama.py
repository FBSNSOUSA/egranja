from app import cama
from app.imagem import qualidade

from .conftest import cama_seca, cama_umida


def test_cama_seca_tem_escore_baixo():
    r = cama.analisar(cama_seca())
    assert r["escore"] <= 1.5, r
    assert r["modelo"] == cama.VERSAO_HEURISTICA
    assert r["qualidade"]["ok"]


def test_cama_umida_tem_escore_alto():
    r = cama.analisar(cama_umida())
    assert r["escore"] >= 2.5, r


def test_umida_maior_que_seca_e_escala_0_4():
    seca, umida = cama.analisar(cama_seca()), cama.analisar(cama_umida())
    assert 0 <= seca["escore"] < umida["escore"] <= 4
    assert umida["classe"] in range(5)


def test_escore_manual_volta_com_diferenca():
    r = cama.analisar(cama_umida(), escore_manual=3)
    assert r["escore_manual"] == 3
    assert r["diferenca_manual"] == round(r["escore"] - 3, 2)


def test_qualidade_recusa_foto_escura():
    import numpy as np

    q = qualidade(np.zeros((200, 200, 3), np.uint8))
    assert not q["ok"]
    assert any("escura" in m for m in q["motivos"])
