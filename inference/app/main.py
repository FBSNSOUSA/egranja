"""API HTTP do servico de inferencia (rede interna; token de servico)."""

from __future__ import annotations

import hmac
import os

from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, Response, UploadFile

from . import cama, modelos, peso, som
from .imagem import ErroEntrada, decodificar

VERSAO_SERVICO = "1.0.0"
MAX_BYTES = int(os.environ.get("INFERENCE_MAX_BYTES", str(10 << 20)))

app = FastAPI(title="eGranja inference", version=VERSAO_SERVICO, docs_url=None, redoc_url=None)


def autenticar(x_inference_token: str | None = Header(default=None)) -> None:
    esperado = os.environ.get("INFERENCE_TOKEN", "")
    if esperado and not hmac.compare_digest(x_inference_token or "", esperado):
        raise HTTPException(status_code=401, detail={"code": "TOKEN_INVALIDO", "message": "Token de servico invalido."})


async def ler(arquivo: UploadFile) -> bytes:
    dados = await arquivo.read(MAX_BYTES + 1)
    if len(dados) > MAX_BYTES:
        raise HTTPException(status_code=413, detail={"code": "ARQUIVO_GRANDE", "message": "Arquivo maior que o permitido."})
    return dados


def invalido(e: ErroEntrada) -> HTTPException:
    return HTTPException(status_code=422, detail={"code": "ENTRADA_INVALIDA", "message": str(e)})


@app.get("/health")
def health() -> dict:
    return {"status": "ok", "versao": VERSAO_SERVICO, "modelos": modelos.listar()}


@app.get("/v1/modelos", dependencies=[Depends(autenticar)])
def listar_modelos() -> list[dict]:
    return modelos.listar()


@app.post("/v1/cama", dependencies=[Depends(autenticar)])
async def analisar_cama(arquivo: UploadFile = File(...), escore_manual: float | None = Form(default=None)) -> dict:
    if escore_manual is not None and not 0 <= escore_manual <= 4:
        raise HTTPException(status_code=422, detail={"code": "ENTRADA_INVALIDA", "message": "escore_manual deve ser de 0 a 4."})
    try:
        img = decodificar(await ler(arquivo))
    except ErroEntrada as e:
        raise invalido(e) from e
    return cama.analisar(img, escore_manual)


@app.post("/v1/peso", dependencies=[Depends(autenticar)])
async def analisar_peso(
    arquivo: UploadFile = File(...),
    lado_marcador_cm: float = Form(default=peso.LADO_MARCADOR_CM),
    coef_a: float = Form(default=peso.COEF_A),
    coef_b: float = Form(default=peso.COEF_B),
) -> dict:
    if not 5 <= lado_marcador_cm <= 100 or coef_a <= 0 or not 0.5 <= coef_b <= 3:
        raise HTTPException(status_code=422, detail={"code": "ENTRADA_INVALIDA", "message": "Parametros de peso invalidos."})
    try:
        img = decodificar(await ler(arquivo))
    except ErroEntrada as e:
        raise invalido(e) from e
    return peso.analisar(img, lado_marcador_cm, coef_a, coef_b)


@app.get("/v1/peso/marcador.png")
def marcador() -> Response:
    """Marcador ArUco (DICT_4X4_50, id 0) para imprimir com 20 cm de lado."""
    return Response(content=peso.gerar_marcador(), media_type="image/png")


@app.post("/v1/som", dependencies=[Depends(autenticar)])
async def analisar_som(arquivo: UploadFile = File(...)) -> dict:
    try:
        y = som.carregar(await ler(arquivo))
    except ErroEntrada as e:
        raise invalido(e) from e
    return som.analisar(y)
