# Modelos e licenças do serviço `inference` (IA de campo, D51)

Regra (D04, D51): só componentes OSS com licença permissiva. **Nada de Ultralytics (AGPL-3.0)**, YOLOv7/v9 (GPL) nem pesos de licença não comercial.

## Modelos baixados no build

O `Dockerfile` roda `scripts/baixar_modelos.py`, que lê `modelos.json`, baixa cada modelo com URL, confere o `sha256` e grava em `/app/models`. Um `sha256` divergente quebra o build.

| Tarefa | Arquivo | Versão | Licença | Origem | Uso |
|---|---|---|---|---|---|
| `vad` | `silero_vad.onnx` | 5.1.2 | MIT | https://github.com/snakers4/silero-vad | Detecta voz humana no áudio do galpão; os trechos com fala são removidos antes das features (LGPD). |

## Tarefas sem peso aberto utilizável (heurística + ponto de troca)

Não existe hoje um peso pré-treinado aberto, de licença permissiva, para **escore de cama** nem para **segmentação de frango de corte em vista de cima em galpão comercial** (veja `docs/refatoracao/diagnostico/diag-ia-de-campo.md`, seções 4.3 e 10). O serviço usa então uma heurística documentada e deixa o ponto de troca pronto. **Para trocar**, basta:

1. colocar o arquivo ONNX em `MODELS_DIR` (padrão `/app/models`) com o nome da tabela abaixo;
2. preencher `url`, `sha256`, `versao`, `licenca` e `origem` em `modelos.json` (o build passa a baixar);
3. reiniciar o serviço. `GET /health` e `GET /v1/modelos` mostram `tipo: onnx` em vez de `heuristica`.

| Tarefa | Arquivo esperado | Heurística atual | Contrato do ONNX |
|---|---|---|---|
| `cama` | `cama.onnx` | `heuristica-cama-v1`: umidade aparente = escuridão + perda de textura (desvio local) + reflexos especulares, convertida para a escala 0–4. | Entrada `features` float32 `[1,5]` na ordem `brilho, saturacao, fracao_escura, fracao_especular, textura`, **ou** entrada `imagem` float32 `[1,3,224,224]` RGB 0–1. Saída: escore `[1,1]` em 0–4. Caminho recomendado: embeddings DINOv2 ViT-S/14 (Apache-2.0) + regressão ordinal, treinada com os rótulos do técnico e do veterinário (tela de rotulagem). |
| `peso_seg` | `peso_seg.onnx` | `heuristica-peso-v1`: limiar de Otsu no canal L (Lab), abertura morfológica e watershed na transformada de distância. | Entrada float32 `[1,3,512,512]` RGB 0–1; saída: probabilidade de "ave" `[1,1,512,512]` (ou `[1,512,512]`). O restante do pipeline (ArUco, filtros, alometria, calibração) não muda. Candidatos Apache-2.0: RTMDet-Ins, YOLOX + MobileSAM, D-FINE. |

Sem modelo de áudio supervisionado: os índices `indice_respiratorio` e `indice_estresse` são heurísticos (`heuristica-som-v1`, ver `app/som.py`). O YAMNet (Apache-2.0) fica para quando houver uma conversão ONNX validada.

## Peso por câmera: alometria e calibração

- Escala: marcador **ArUco `DICT_4X4_50`** (qualquer id), lado padrão de **20 cm** (`GET /v1/peso/marcador.png` gera o PNG para imprimir). Sem marcador a foto é recusada.
- Peso por ave: `peso_g = a · área_cm² ^ b`, com `a = 0,41` e `b = 1,5` (valores iniciais, a validar).
- O backend calibra o fator do lote com as pesagens reais (balança, até 1 dia de distância) e com os rótulos do técnico, e exibe o **MAPE medido fora da amostra**.

## Dependências Python (runtime)

| Pacote | Versão | Licença |
|---|---|---|
| fastapi | 0.115.6 | MIT |
| uvicorn | 0.34.0 | BSD-3-Clause |
| python-multipart | 0.0.20 | Apache-2.0 |
| numpy | 2.1.3 | BSD-3-Clause |
| scipy | 1.14.1 | BSD-3-Clause |
| numba (dependência do librosa) | 0.61.0 | BSD-2-Clause |
| librosa | 0.10.2.post1 | ISC |
| soundfile (libsndfile LGPL-2.1, ligação dinâmica) | 0.12.1 | BSD-3-Clause |
| onnxruntime | 1.20.1 | MIT |
| opencv-python-headless (OpenCV ≥ 4.5 é Apache-2.0) | 4.10.0.84 | Apache-2.0 / MIT (wheel) |

Testes: pytest 8.3.4 (MIT), httpx 0.28.1 (BSD-3-Clause). As dependências transitivas do librosa (scikit-learn, joblib, soxr, audioread, pooch, lazy_loader, decorator, msgpack) são BSD, ISC, MIT ou Apache-2.0; a exceção é o soxr (LGPL-2.1, biblioteca compartilhada usada sem modificação).
