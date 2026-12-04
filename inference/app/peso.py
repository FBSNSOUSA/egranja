"""Peso medio por camera: contagem/segmentacao, escala por ArUco e alometria (F2).

Pipeline:
1. marcador ArUco (DICT_4X4_50, qualquer id, lado padrao 20 cm) da a escala
   em cm/px. Sem marcador a estimativa e recusada (qualidade.ok = false);
2. segmentacao das aves: frango de corte e mais claro que a cama. Limiar de
   Otsu no canal L (Lab), abertura morfologica e watershed na transformada
   de distancia para separar aves encostadas. Descarta as que tocam a borda,
   a regiao do marcador e as de area atipica (sobrepostas ou partes);
3. peso por ave = a * area_cm2 ** b (alometria; padrao a=0.41, b=1.5). O
   backend recalibra o fator do lote com as pesagens reais (MAPE exibido).

Ponto de troca: se MODELS_DIR/peso_seg.onnx existir, a mascara vem do modelo
(contrato em MODELS.md) e o resto do pipeline continua igual.
"""

from __future__ import annotations

from functools import lru_cache

import cv2
import numpy as np

from . import modelos
from .imagem import qualidade, redimensionar

VERSAO_HEURISTICA = "heuristica-peso-v1"
COEF_A = 0.41
COEF_B = 1.5
LADO_MARCADOR_CM = 20.0


def detectar_marcador(img: np.ndarray, lado_cm: float = LADO_MARCADOR_CM):
    """Devolve (cm_por_px, cantos[4,2]) do maior marcador, ou None."""
    cinza = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
    dicionario = cv2.aruco.getPredefinedDictionary(cv2.aruco.DICT_4X4_50)
    detector = cv2.aruco.ArucoDetector(dicionario, cv2.aruco.DetectorParameters())
    cantos, ids, _ = detector.detectMarkers(cinza)
    if ids is None or len(cantos) == 0:
        return None
    melhor = max(cantos, key=lambda c: cv2.contourArea(c.reshape(-1, 2)))
    pts = melhor.reshape(4, 2).astype(np.float64)
    lados = [np.linalg.norm(pts[i] - pts[(i + 1) % 4]) for i in range(4)]
    lado_px = float(np.mean(lados))
    if lado_px < 10:
        return None
    return lado_cm / lado_px, pts


@lru_cache(maxsize=1)
def _sessao():
    p = modelos.caminho("peso_seg")
    if p is None:
        return None
    import onnxruntime as ort

    return ort.InferenceSession(str(p), providers=["CPUExecutionProvider"])


def _mascara_heuristica(img: np.ndarray) -> np.ndarray:
    lab = cv2.cvtColor(img, cv2.COLOR_BGR2LAB)
    lum = cv2.GaussianBlur(lab[..., 0], (5, 5), 0)
    _, mascara = cv2.threshold(lum, 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)
    nucleo = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))
    mascara = cv2.morphologyEx(mascara, cv2.MORPH_OPEN, nucleo, iterations=2)
    return cv2.morphologyEx(mascara, cv2.MORPH_CLOSE, nucleo, iterations=1)


def _mascara_onnx(sess, img: np.ndarray) -> np.ndarray:
    h, w = img.shape[:2]
    x = cv2.resize(cv2.cvtColor(img, cv2.COLOR_BGR2RGB), (512, 512)).astype(np.float32) / 255.0
    x = np.transpose(x, (2, 0, 1))[None, ...]
    prob = np.asarray(sess.run(None, {sess.get_inputs()[0].name: x})[0]).reshape(512, 512)
    return cv2.resize(((prob > 0.5) * 255).astype(np.uint8), (w, h), interpolation=cv2.INTER_NEAREST)


def segmentar(img: np.ndarray, excluir: np.ndarray | None = None) -> list[float]:
    """Areas (px) das aves isoladas, ja filtradas."""
    sess = _sessao()
    mascara = _mascara_onnx(sess, img) if sess is not None else _mascara_heuristica(img)
    if excluir is not None:
        mascara[excluir > 0] = 0

    dist = cv2.distanceTransform(mascara, cv2.DIST_L2, 5)
    if dist.max() <= 0:
        return []
    frente = np.uint8(dist > 0.5 * dist.max()) * 255
    fundo = cv2.dilate(mascara, np.ones((3, 3), np.uint8), iterations=2)
    desconhecido = cv2.subtract(fundo, frente)
    _, marcadores = cv2.connectedComponents(frente)
    marcadores = marcadores + 1
    marcadores[desconhecido > 0] = 0
    marcadores = cv2.watershed(img.copy(), marcadores)

    h, w = mascara.shape
    areas = []
    for rotulo in range(2, int(marcadores.max()) + 1):
        regiao = (marcadores == rotulo) & (mascara > 0)
        area = int(regiao.sum())
        if area < 30:
            continue
        ys, xs = np.nonzero(regiao)
        if ys.min() <= 2 or xs.min() <= 2 or ys.max() >= h - 3 or xs.max() >= w - 3:
            continue  # cortada na borda
        areas.append(float(area))
    if not areas:
        return []
    mediana = float(np.median(areas))
    return [a for a in areas if 0.35 * mediana <= a <= 2.2 * mediana]


def estatisticas(pesos: np.ndarray, seed: int = 0) -> dict:
    media = float(pesos.mean())
    rng = np.random.default_rng(seed)
    if len(pesos) >= 2:
        amostras = rng.choice(pesos, size=(500, len(pesos)), replace=True).mean(axis=1)
        inf, sup = np.percentile(amostras, [2.5, 97.5])
        cv = float(pesos.std(ddof=1) / media * 100)
    else:
        inf = sup = media
        cv = 0.0
    unif = float(((pesos >= 0.9 * media) & (pesos <= 1.1 * media)).mean() * 100)
    return {
        "peso_medio_g": round(media, 1),
        "intervalo_inf_g": round(float(inf), 1),
        "intervalo_sup_g": round(float(sup), 1),
        "cv_pct": round(cv, 2),
        "uniformidade_pct": round(unif, 1),
    }


def analisar(
    img: np.ndarray,
    lado_marcador_cm: float = LADO_MARCADOR_CM,
    coef_a: float = COEF_A,
    coef_b: float = COEF_B,
) -> dict:
    img, _ = redimensionar(img, 1600)
    q = qualidade(img)
    modelo = "peso_seg.onnx" if _sessao() is not None else VERSAO_HEURISTICA
    base = {"modelo": modelo, "coef_a": coef_a, "coef_b": coef_b, "qualidade": q}

    marcador = detectar_marcador(img, lado_marcador_cm)
    if marcador is None:
        q["ok"] = False
        q["motivos"].append("marcador ArUco nao encontrado: coloque o marcador impresso no chao, dentro da foto")
        return {**base, "contagem": 0}
    cm_por_px, cantos = marcador

    excluir = np.zeros(img.shape[:2], np.uint8)
    centro = cantos.mean(axis=0)
    ampliado = (cantos - centro) * 1.6 + centro  # margem branca do marcador
    cv2.fillConvexPoly(excluir, ampliado.astype(np.int32), 255)

    areas_px = segmentar(img, excluir)
    if len(areas_px) < 3:
        q["ok"] = False
        q["motivos"].append("poucas aves isoladas na foto (minimo 3): afaste o celular ou espere as aves se espalharem")
        return {**base, "contagem": len(areas_px), "cm_por_px": round(cm_por_px, 5)}

    areas_cm2 = np.array(areas_px) * cm_por_px**2
    pesos = coef_a * np.power(areas_cm2, coef_b)
    est = estatisticas(pesos)
    confianca = 0.4 if q["ok"] else 0.2
    if est["peso_medio_g"] < 20 or est["peso_medio_g"] > 6000:
        q["ok"] = False
        q["motivos"].append("estimativa fora da faixa plausivel: confira o tamanho do marcador")
        confianca = 0.1
    return {
        **base,
        **est,
        "contagem": int(len(areas_cm2)),
        "area_media_cm2": round(float(areas_cm2.mean()), 2),
        "areas_cm2": [round(float(a), 2) for a in areas_cm2],
        "cm_por_px": round(cm_por_px, 5),
        "confianca": confianca,
    }


def gerar_marcador(px: int = 800, marcador_id: int = 0) -> bytes:
    """PNG do marcador para imprimir (com margem branca)."""
    dicionario = cv2.aruco.getPredefinedDictionary(cv2.aruco.DICT_4X4_50)
    m = cv2.aruco.generateImageMarker(dicionario, marcador_id, px)
    m = cv2.copyMakeBorder(m, px // 8, px // 8, px // 8, px // 8, cv2.BORDER_CONSTANT, value=255)
    ok, buf = cv2.imencode(".png", m)
    return buf.tobytes() if ok else b""
