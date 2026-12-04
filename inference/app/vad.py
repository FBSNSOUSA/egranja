"""Deteccao de voz humana (VAD) para descartar fala do audio (LGPD, D51).

Usa o Silero VAD (MIT) em ONNX Runtime quando o modelo foi baixado no build
(MODELS_DIR/silero_vad.onnx). Sem o modelo, cai numa heuristica: energia
concentrada em 80-1000 Hz (F0 e primeiros harmonicos da fala), sinal tonal
(planicidade baixa) e acima do piso de ruido. A heuristica e so um fallback:
pode confundir zumbido harmonico de motor com fala (descarta a mais, nunca a
menos do que deveria, o que e o lado seguro para a LGPD).

Ambos devolvem a probabilidade de fala por quadro de 32 ms (512 amostras a
16 kHz).
"""

from __future__ import annotations

from functools import lru_cache

import numpy as np

from . import modelos

SR = 16000
QUADRO = 512  # 32 ms


class SileroVAD:
    nome = "silero_vad.onnx"

    def __init__(self, caminho: str):
        import onnxruntime as ort

        opts = ort.SessionOptions()
        opts.inter_op_num_threads = 1
        opts.intra_op_num_threads = 1
        self.sess = ort.InferenceSession(caminho, sess_options=opts, providers=["CPUExecutionProvider"])

    def probabilidades(self, y: np.ndarray) -> np.ndarray:
        estado = np.zeros((2, 1, 128), dtype=np.float32)
        contexto = np.zeros((1, 64), dtype=np.float32)
        sr = np.array(SR, dtype=np.int64)
        n = len(y) // QUADRO
        out = np.zeros(n, dtype=np.float32)
        for i in range(n):
            bloco = y[i * QUADRO : (i + 1) * QUADRO].astype(np.float32)[None, :]
            x = np.concatenate([contexto, bloco], axis=1)
            prob, estado = self.sess.run(None, {"input": x, "state": estado, "sr": sr})
            contexto = x[:, -64:]
            out[i] = float(np.asarray(prob).reshape(-1)[0])
        return out


class EnergiaVAD:
    nome = "heuristica-vad-energia-v1"

    def probabilidades(self, y: np.ndarray) -> np.ndarray:
        n = len(y) // QUADRO
        if n == 0:
            return np.zeros(0, dtype=np.float32)
        quadros = y[: n * QUADRO].reshape(n, QUADRO) * np.hanning(QUADRO)
        espec = np.abs(np.fft.rfft(quadros, axis=1)) ** 2 + 1e-12
        freqs = np.fft.rfftfreq(QUADRO, 1 / SR)
        voz = (freqs >= 80) & (freqs <= 1000)  # F0 e primeiros harmonicos da fala
        energia = espec.sum(axis=1)
        razao_voz = espec[:, voz].sum(axis=1) / energia
        planicidade = np.exp(np.log(espec).mean(axis=1)) / espec.mean(axis=1)
        piso = np.percentile(energia, 20) + 1e-12
        fala = (razao_voz > 0.6) & (planicidade < 0.1) & (energia > 6 * piso)
        return fala.astype(np.float32)


@lru_cache(maxsize=1)
def carregar():
    p = modelos.caminho("vad")
    if p is not None:
        try:
            return SileroVAD(str(p))
        except Exception:  # noqa: BLE001 - modelo corrompido: cai na heuristica
            pass
    return EnergiaVAD()


def segmentos_fala(probs: np.ndarray, limiar: float = 0.5, margem_s: float = 0.3, min_s: float = 0.25) -> list[tuple[float, float]]:
    """Converte probabilidades por quadro em segmentos [ini, fim] (s), com margem."""
    dur_q = QUADRO / SR
    ativo = probs >= limiar
    segs: list[list[float]] = []
    i = 0
    while i < len(ativo):
        if ativo[i]:
            j = i
            while j < len(ativo) and ativo[j]:
                j += 1
            ini, fim = i * dur_q, j * dur_q
            if fim - ini >= min_s:
                ini, fim = max(0.0, ini - margem_s), fim + margem_s
                if segs and ini <= segs[-1][1]:
                    segs[-1][1] = fim
                else:
                    segs.append([ini, fim])
            i = j
        else:
            i += 1
    total = len(probs) * dur_q
    return [(round(a, 3), round(min(b, total), 3)) for a, b in segs]
