# Servico de inferencia da IA de campo (D51). Estagios:
#   base    -> dependencias + modelos baixados no build (sha256 conferido)
#   test    -> pytest (docker build --target test -t egranja/inference:test inference
#              && docker run --rm egranja/inference:test)
#   runtime -> imagem final, usuario nao root (padrao)
FROM python:3.12-slim AS base

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    MODELS_DIR=/app/models \
    NUMBA_CACHE_DIR=/tmp/numba

WORKDIR /app
COPY requirements.txt .
RUN pip install -r requirements.txt

COPY modelos.json .
COPY scripts/ scripts/
RUN python scripts/baixar_modelos.py modelos.json /app/models

COPY app/ app/

FROM base AS test
COPY requirements-dev.txt .
RUN pip install -r requirements-dev.txt
COPY tests/ tests/
CMD ["python", "-m", "pytest", "-q", "tests"]

FROM base AS runtime
RUN useradd --system --uid 10001 --home /app inference && chown -R inference /app
USER inference
EXPOSE 8000
HEALTHCHECK --interval=15s --timeout=5s --retries=10 \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health')"
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--workers", "1"]
