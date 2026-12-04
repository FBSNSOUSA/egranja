# ADR-0010: IA de campo em microsserviço Python

- **Status:** aceita
- **Data:** 2026-12-03
- **Origem:** D51; diag-ia-de-campo

## Contexto

O produtor quer estimar cama, peso e estresse por foto e som. Não há pesos abertos de licença permissiva prontos para esses casos, e a promessa de aviso com 48 h de antecedência não pode ser feita sem dados.

## Decisão

O serviço `inference/` (FastAPI, ONNX Runtime, OpenCV, librosa, todos permissivos) atende três tarefas, na ordem **cama, peso e som**. Sem modelo treinado, usa **heurísticas documentadas** com ponto de troca por ONNX (`inference/MODELS.md`). Tudo é rotulado **Beta**, mostra a precisão medida (concordância com os rótulos do técnico), pode ser desligado por granja e a meta de 48 h virou uma antecedência medida. Voz humana no áudio é descartada (LGPD). Não se usa Ultralytics (AGPL). O backend orquestra capturas, rotulagem e alertas.

## Consequências

- Os resultados são indicativos até haver dados rotulados.
- O peso por câmera exige o marcador ArUco de 20 cm.
- O serviço sobe sob o perfil `inference` do compose.
