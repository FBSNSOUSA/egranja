from fastapi.testclient import TestClient

from app.main import app

from .conftest import cama_umida, foto_aves, galpao, jpeg, wav

cliente = TestClient(app)


def test_health_lista_modelos():
    r = cliente.get("/health")
    assert r.status_code == 200
    tarefas = {m["tarefa"] for m in r.json()["modelos"]}
    assert tarefas == {"vad", "cama", "peso_seg"}


def test_cama_endpoint():
    r = cliente.post("/v1/cama", files={"arquivo": ("c.jpg", jpeg(cama_umida()), "image/jpeg")}, data={"escore_manual": "3"})
    assert r.status_code == 200, r.text
    assert r.json()["escore_manual"] == 3


def test_cama_escore_manual_fora_da_faixa():
    r = cliente.post("/v1/cama", files={"arquivo": ("c.jpg", jpeg(cama_umida()), "image/jpeg")}, data={"escore_manual": "7"})
    assert r.status_code == 422


def test_peso_endpoint():
    img, _ = foto_aves()
    r = cliente.post("/v1/peso", files={"arquivo": ("p.jpg", jpeg(img), "image/jpeg")}, data={"lado_marcador_cm": "20"})
    assert r.status_code == 200, r.text
    assert r.json()["contagem"] == 6


def test_som_endpoint():
    r = cliente.post("/v1/som", files={"arquivo": ("s.wav", wav(galpao(25)), "audio/wav")})
    assert r.status_code == 200, r.text
    corpo = r.json()
    assert "indice_respiratorio" in corpo or not corpo["qualidade"]["ok"]


def test_imagem_invalida_422():
    r = cliente.post("/v1/cama", files={"arquivo": ("c.jpg", b"xx", "image/jpeg")})
    assert r.status_code == 422


def test_marcador_png():
    r = cliente.get("/v1/peso/marcador.png")
    assert r.status_code == 200
    assert r.headers["content-type"] == "image/png"


def test_token_obrigatorio_quando_configurado(monkeypatch):
    monkeypatch.setenv("INFERENCE_TOKEN", "segredo-teste")
    r = cliente.post("/v1/som", files={"arquivo": ("s.wav", wav(galpao(1)), "audio/wav")})
    assert r.status_code == 401
    r = cliente.get("/v1/modelos", headers={"X-Inference-Token": "segredo-teste"})
    assert r.status_code == 200
