# Diagnóstico e desenho: IA de Campo (bioacústica e visão computacional), eGranja

**Personas:** 16-A (ML em Bioacústica), 16-B (Visão Computacional e Edge AI), 16-C (Veterinário de sanidade avícola), 16-D (MLOps e Dados)
**Fase:** 1, diagnóstico e desenho (somente leitura, nenhum arquivo do repositório foi alterado)
**Data:** 2026-12-03
**Regra transversal (usuário):** usar sempre componentes open source, com pesos e licenças abertas compatíveis com uso comercial. ML Kit, Google Cloud e APIs proprietárias não entram como solução principal. Quando não houver alternativa aberta viável, o caso fica registrado como **conflito** para o usuário decidir (seção 11).

> Convenção de confiança: **[confirmado]** = verificado no código com arquivo:linha. **[conhecimento]** = conhecimento técnico externo com boa confiança. **[incerto]** = precisa ser verificado antes de decidir (versão, licença ou existência do recurso).

---

## 1. Sumário executivo

1. **A fundação de mídia não existe de verdade.** O `/upload` descarta o arquivo (`backend/internal/service/upload_service.go:106`) e devolve uma URL `/media/...` que nenhuma rota serve. Hoje toda foto e todo áudio do chat e do checklist se perdem. Sem corrigir isso nenhum recurso de IA de campo funciona. Isso também conta como perda de dados para os recursos que já existem.
2. **Sync e alertas também são pré-requisitos e estão incompletos.** O `/sync` é um stub que não grava nada, com contrato divergente entre cliente e servidor. Os alertas são calculados na hora, não são persistidos e não geram push. Sem alerta persistido não dá para medir taxa de falso alarme nem antecedência, que são as métricas centrais do recurso.
3. **Arquitetura recomendada: híbrida e centrada no servidor no MVP.** O app Flutter faz a captura guiada e checagens de qualidade em Dart puro, que rodam também na web. O backend Go orquestra (autorização, MinIO, fila de jobs, alertas). Um **microserviço Python OSS sem estado** (FastAPI + ONNX Runtime + librosa/OpenCV) faz a inferência. A inferência no aparelho (LiteRT via `tflite_flutter`) entra só na evolução, para os modelos que se provarem úteis, e só em Android/iOS. A web usa sempre o servidor.
4. **Honestidade sobre dados.** Sem dataset rotulado por veterinário, o MVP entrega: (a) um índice acústico **heurístico** (energia por banda, taxa de vocalização, eventos impulsivos tipo tosse via YAMNet, Apache-2.0) com tendência por galpão; (b) peso médio por **área projetada calibrada com as pesagens reais do próprio lote**; (c) escore de cama por **embeddings DINOv2 (Apache-2.0) + classificador linear** treinado com poucas dezenas de fotos rotuladas. A meta de "48 h antes da mortalidade" **não pode ser prometida**: ela vira hipótese medida retroativamente.
5. **Esforço total estimado:** fundação G, peso/uniformidade G, cama M, acústica G, sensores fixos G. As fatias F0 a F3 dependem das ondas 1 e 2 (upload real, autorização por objeto, sync, alertas persistidos).

---

## 2. Inventário do que existe e pode ser reaproveitado

| Área | O que existe | Local | Reaproveitável? |
|---|---|---|---|
| Gravação de áudio | `record` 5.2.1 (`AudioRecorder`), permissão, timer, AAC 44,1 kHz 128 kbps | `flutter_app/pubspec.yaml` (seção Media), `flutter_app/lib/features/chat/presentation/screens/chat_screen.dart:47,252-275,308` | **Sim, parcial.** O padrão de UI e permissão serve. A configuração precisa mudar para PCM/WAV, mono, 16 kHz, sem AGC e sem supressão de ruído (IA-006). |
| Foto | `image_picker` 1.2.1 (câmera/galeria, 1920 px, qualidade 85) | `flutter_app/lib/core/utils/media_upload_helper.dart:39-63`, `checklist_screen.dart:44,113-133` | **Parcial.** Serve para a foto da cama. Para o peso, a captura guiada precisa do plugin `camera` (overlay, nível e ponto fixo) e não pode recomprimir a imagem (qualidade 85 e redimensionamento atrapalham a medição de área). |
| Helper de upload | `MediaUploadHelper` + `ApiClient.apiUpload` (multipart) | `media_upload_helper.dart:25-96`, `flutter_app/lib/core/network/api_client.dart:190-222` | **Sim, como base.** Precisa de upload via URL pré-assinada, de `MultipartFile.fromBytes` na web e de retomada (IA-004). |
| Upload no backend | Validação de tipo e tamanho, nome UUID | `backend/internal/service/upload_service.go:15-128`, `handler/upload_handler.go:39-61` | **Só a validação.** O armazenamento é falso (IA-001). |
| MinIO | Serviço e bucket no compose, config de storage | `docker/docker-compose.yml:25-60`, `backend/internal/config/config.go:29,82-83` | **Sim (infra).** O Go não tem client S3 (`backend/go.mod` sem minio/s3). Atenção à licença AGPL (C-03). |
| Pesagem | `pesagens` + `pesagem_items` (amostra = quantidade + peso) | `backend/internal/model/pesagem.go:11-42`, `pesagem_item.go:11-35`, Drift `app_database.dart:51-80` | **Sim, como verdade de campo para calibrar o peso.** Uniformidade e CV não existem (IA-011). |
| Benchmarks Cobb/Ross | Tabela por dia (peso, CA, GPD) | `app_database.dart:178-188`, `backend/internal/model/benchmark_linhagem.go` | **Sim.** Prior de peso por idade para validar estimativas absurdas. |
| Mortalidade | Registro diário com causa e foto | `backend/internal/model/mortalidade.go:11-24` | **Sim.** Desfecho para avaliar a antecedência do índice acústico. A causa "Infecciosa" é o rótulo fraco mais útil. |
| Ambiência | `registros_ambientais` (min/max T/UR por dia, manual/iot) | `backend/internal/model/registro_ambiental.go:11-24`, rotas `cmd/server/main.go:231-232` | **Sim.** Covariável do índice térmico. A granularidade diária é grossa demais para cruzar com uma gravação de 60 s. Usar `iot_readings` quando houver. |
| IoT/MQTT | paho, tópico `egranja/+/+/sensors`, grava `iot_readings`, alerta só em log | `backend/internal/service/mqtt_service.go:42-95,98-174,177-236` | **Sim.** Base para sensores acústicos fixos (novo tópico de *features*). Os alertas IoT precisam virar alertas de verdade (IA-010). |
| Leituras IoT | `iot_readings(galpao_id, sensor_tipo, valor, timestamp)` + índice | `model/iot_reading.go:11-21`, `migrations/001_initial.sql:385-394` | **Sim.** T/UR instantâneas no momento da gravação. O CHECK de `sensor_tipo` (`001_initial.sql:389`) não aceita tipo acústico: precisa de uma migration nova. |
| Alertas | 10 regras calculadas na hora, sem persistência | `backend/internal/service/alerta_service.go:73-107` | **Sim (regras e struct `Alerta`).** Precisa de uma tabela de eventos de alerta (IA-008). |
| Push | `EnviarParaTecnico` (FCM) implementado, **sem chamador** | `backend/internal/service/notificacao_service.go:134-158` | **Sim**, desde que o disparo seja ligado (IA-009). |
| Scheduler | cron com tarefas placeholder | `backend/internal/service/scheduler_service.go:46-123` | **Sim (infra cron).** O job do índice de risco entra aqui. |
| Assistente IA | Gemini, contexto do lote em texto, histórico `ia_interacoes` | `backend/internal/service/ia_service.go:16-26,72-116,175-237`, `model/ia_interacao.go:15` | **Sim, só como consumidor do resultado** (resumo textual das medições estimadas). Não serve para inferência (proprietário, C-01). |
| Galpão | `comprimento_m`, `largura_m`, `tipo_ventilacao`, coordenadas | `migrations/001_initial.sql:59-78`, Drift `app_database.dart:160-176` | **Sim.** A área do galpão alimenta a densidade e o mapa de cama por região. O tipo de ventilação entra como covariável de ruído no áudio. |
| Checklist | Itens JSONB com `foto_url`, tela com foto por item | `backend/internal/model/checklist.go:12-31`, `checklist_screen.dart:113-133,863-878` | **Sim.** Ponto de entrada natural para a "foto da cama do dia" e a "gravação do galpão do dia" como itens do checklist. |
| Offline (Drift) | 12 tabelas + `sync_queue` (só JSON) | `flutter_app/lib/core/database/app_database.dart:190-197,203-249` | **Parcial.** Não guarda arquivos nem o estado de upload (IA-007, IA-017). |
| Sync | Fila FIFO, batch `/sync` e replay individual | `flutter_app/lib/core/sync/sync_service.dart:85-220` | **Só depois da onda 2** (IA-007). |
| Gráficos | `fl_chart` | `pubspec.yaml` | **Sim.** Séries do índice acústico e do peso estimado contra o peso real. |
| Rotas | go_router com 47 rotas (`/ia/*`, `/iot/*`, `/lotes/:loteId/*`) | `flutter_app/lib/core/router/app_router.dart:127-589` | **Sim.** Novas rotas sob `/lotes/:loteId/ia-campo/*`. |

---

## 3. Achados (formato da Fase 1)

| ID | Persona | Severidade | Local | Evidência | Impacto | Correção proposta | Esforço |
|---|---|---|---|---|---|---|---|
| IA-001 | 16-D | **Crítica** | `backend/internal/service/upload_service.go:79-106` | `// Em producao, faria o upload para MinIO` e depois `_, _ = io.Copy(io.Discard, file)`. A URL `/media/%s/%s` não é servida por nenhuma rota em `cmd/server/main.go:153-321`. | Fotos de mortalidade, checklist e chat e os áudios do chat se perdem em silêncio, e a URL gravada aponta para o nada. Bloqueia 100% da IA de campo. | Client S3 OSS no Go (`minio-go`, Apache-2.0 [conhecimento], que funciona com qualquer S3) e fluxo de URL pré-assinada (PUT direto ao storage, sem passar o binário pelo Go). Objeto privado e GET pré-assinado de curta duração. | M |
| IA-002 | 16-D | Alta | `backend/internal/handler/upload_handler.go:39-60` | O upload só exige estar autenticado e não vincula granja, galpão ou lote nem verifica dono. | Sem modelo de autorização para mídia. Com URL real, qualquer usuário poderia ler a mídia de outro produtor. | Toda mídia nasce como `captura` vinculada a lote/galpão e passa pela mesma checagem de dono das rotas de lote (`getLoteAutenticado`, `ia_handler.go:250`). | M |
| IA-003 | 16-A | Média | `upload_service.go:16-33,58` | `MaxAudioSize = 2MB`, os tipos aceitos não incluem `audio/wav` nem `audio/flac`, e o Content-Type é confiado ao cliente. | 60 s de WAV mono 16 kHz/16 bit ≈ 1,92 MB (no limite). A 22,05 kHz passa do limite. Arquivo malicioso com MIME falso passa. | Endpoint de captura com limites por finalidade (áudio de análise até 8 MB, foto de visão até 8 MB, vídeo até 30 MB), aceitar WAV/FLAC e detectar o tipo pelo conteúdo (`http.DetectContentType` ou magic bytes). | P |
| IA-004 | 16-B | Alta | `flutter_app/lib/core/network/api_client.dart:198`, `chat_screen.dart:2,178,359` | `MultipartFile.fromFile(filePath)` e `dart:io File` não funcionam no Flutter web. | No build web o upload e o preview de mídia quebram. A captura web da IA de campo herdaria o problema. | Abstrair a mídia como `XFile`/bytes, usar `MultipartFile.fromBytes` na web e importação condicional para `dart:io`. | P |
| IA-005 | 16-A/16-B | Alta | `flutter_app/android/app/src/main/AndroidManifest.xml` (45 linhas, sem `uses-permission`), `flutter_app/ios/Runner/Info.plist` (sem `NSMicrophoneUsageDescription` e sem `NSCameraUsageDescription`) | `INTERNET` só existe em `src/debug` e `src/profile` (`android/app/src/debug/AndroidManifest.xml:6`). | Em release no Android não há rede nem gravação (falta `RECORD_AUDIO`). No iOS o app é encerrado ao pedir microfone ou câmera. | Declarar `INTERNET`, `RECORD_AUDIO` e `CAMERA` no manifest principal e as *usage descriptions* em pt-BR no Info.plist, com textos que expliquem a finalidade (LGPD). | P |
| IA-006 | 16-A | Média | `chat_screen.dart:268-273` | `RecordConfig(encoder: AudioEncoder.aacLc, sampleRate: 44100, bitRate: 128000)`, com o processamento padrão do SO. | AAC com perdas e com AGC/supressão de ruído do SO apaga transientes de tosse e espirro e altera a energia por banda. Não serve como dado de análise. | Perfil de captura próprio: `AudioEncoder.wav` (ou `pcm16bits` em stream), 16 kHz, mono, `autoGain:false`, `echoCancel:false`, `noiseSuppress:false` [conhecimento: opções do `record` 5.x; o suporte varia por plataforma, validar na F0]. | P |
| IA-007 | 16-D | **Crítica** (dependência da onda 2) | `sync_service.dart:135-138` contra `backend/internal/handler/sync_handler.go:28-40,83-90`; `daos/sync_queue_dao.dart:28-30,67-70` | O cliente envia `{"operations":[{id,method,url,data}]}` e o servidor exige `{"operacoes":[{tipo,acao,lote_id,dados,timestamp}]}` e só faz log ("registramos que a operacao foi recebida"). Operações marcadas `failed` nunca voltam para `pending`. | Perda de dados offline. Medições estimadas e capturas sincronizadas por esse caminho se perderiam. A fila também não suporta arquivos. | Onda 2 corrige o contrato e a persistência. Para a IA: upload de arquivo fora da fila JSON, com uma tabela própria de estado de upload (seção 6.3) e idempotência por UUID do cliente. | G (onda 2) |
| IA-008 | 16-C/16-D | Alta | `backend/internal/service/alerta_service.go:73-107` | `VerificarAlertas` recalcula a cada GET e nada é gravado. | Sem estado (aberto/reconhecido/falso positivo), sem deduplicação, sem histórico. Não dá para medir precisão, falso alarme nem antecedência do alerta acústico. | Tabela `alertas_eventos` com origem (regra/acústica/visão), estado e feedback do técnico, gerada por job e por evento. | M |
| IA-009 | 16-C | Alta | `backend/internal/service/notificacao_service.go:134-158` | `EnviarParaTecnico` não tem chamador (grep em `backend/`). | Alerta precoce que ninguém recebe não é alerta precoce. | Disparar push ao criar `alertas_eventos` de prioridade ALTA ou CRÍTICA, com deduplicação por janela. | P |
| IA-010 | 16-A | Média | `mqtt_service.go:88,163-172` | Assinatura fixa `+/+/sensors`. Alertas IoT só vão para `logger.Warn`. O payload não tem `device_id`. | Os sensores acústicos fixos não têm onde publicar e os alertas IoT não chegam ao usuário. | Novo tópico `egranja/{galpao_id}/acustica/features` com payload versionado e `device_id`, ACL por dispositivo no Mosquitto (persona 12) e alerta IoT gravado em `alertas_eventos`. | M |
| IA-011 | 16-B/16-C | Alta | Ausência: `grep -ri uniformidade backend/internal flutter_app/lib` não retorna nada. Especificação `especificacao:252,610-611`. `model/pesagem_item.go:14-16` | A especificação exige uniformidade (±10% do PM) e CV%. Os itens de pesagem guardam grupos (quantidade + peso), o que não dá uma distribuição individual. | Requisito ausente. Para calibrar a uniformidade estimada por câmera faltam pesos individuais de referência. | Onda de domínio: modo de pesagem individual (item com quantidade = 1) e cálculo de CV e uniformidade. Para IA, os pares foto × peso individual são a verdade de campo. | M |
| IA-012 | 16-D | Média | `backend/internal/handler/ia_handler.go:176` contra `migrations/001_initial.sql:419` | `Tipo: "analise"`, mas o CHECK aceita só `predicao_peso, anomalia, recomendacao, analise_foto, chat_assistente`. | O histórico da análise proativa falha ao inserir (o erro só vai para log). Não existe tipo para contexto de IA de campo. | Migration nova que ajusta o CHECK e corrige o tipo para `recomendacao` (ou adiciona `analise`). | P |
| IA-013 | 16-C | Média | `backend/internal/service/ia_service.go:16-26,175-237` | O system prompt não proíbe diagnóstico. O contexto não inclui ambiência, IoT nem clima. | Risco de o assistente "diagnosticar" bronquite a partir de um índice Beta. | Acrescentar a regra "não diagnosticar; sinalizar risco e recomendar acionar técnico ou veterinário" e incluir as medições estimadas com selo Beta e precisão medida. | P |
| IA-014 | 16-C/16-D | Média | `migrations/001_initial.sql:22` | `CHECK (tipo IN ('produtor','tecnico'))`. | Não existe papel de veterinário para rotular e validar com peso diferente. | Atributo `habilitacao` (ex.: `veterinario` com CRMV) no usuário técnico, sem criar novo tipo de login. Migration nova. | P |
| IA-015 | 16-A | Média | `backend/internal/service/scheduler_service.go:79-123` | As três tarefas do cron são placeholders. | O índice de risco diário e a tendência precisam de um job real. | Implementar o job `ia_campo_risco` (a cada 1 h) depois da onda 3 ou junto com a F3. | M |
| IA-016 | 16-D | Média | `flutter_app/lib/core/database/app_database.dart:239-249` | `schemaVersion => 1` e `onUpgrade` vazio. | A primeira tabela nova exige uma migração de schema local nunca testada, com risco de perder o banco do produtor no update. | Migração Drift v2 com teste de migração (`drift_dev schema dump/verify`) antes de qualquer tabela de IA. | P |
| IA-017 | 16-B | Média | `flutter_app/pubspec.yaml:8` (`sdk: ^3.11.3`), `pubspec.lock` (`dart: ">=3.11.3"`, `flutter: ">=3.38.4"`) | O toolchain declarado diverge do informado (Flutter 3.38/Dart 3.10). [conhecimento] O Flutter 3.38 traz Dart 3.10, e Dart 3.11 só vem com uma versão posterior do Flutter. | Com Flutter 3.38 o `pub get` falha. As versões de plugins de ML precisam ser escolhidas para o SDK real. | Confirmar `flutter --version`, fixar o SDK no CI e alinhar o `environment`. | P |
| IA-018 | 16-D | Alta | `especificacao` (grep `lgpd|consentimento|retenção` sem resultado) e nenhum model de consentimento | A especificação não trata a LGPD. O áudio do galpão capta voz humana e as fotos podem captar pessoas e metadados GPS no EXIF. | Tratamento de dado pessoal sem base legal registrada, aviso ou retenção. | Modelo de consentimento e aviso, VAD para cortar fala, desfoque de pessoas, remoção do EXIF e retenção (seção 9). Levar ao checkpoint (persona 11). | M |
| IA-019 | 16-D | Média | `config.go:82-83`, `docker/docker-compose.yml:31-32,55` | Credenciais `minioadmin` como padrão. | Os datasets de IA (áudio e imagem de granjas) ficariam expostos. | Já está no backlog SEC. Aqui é dependência obrigatória antes da F0. | P |
| IA-020 | 16-A | Baixa | `backend/internal/config/config.go:90`, `ia_service.go:40` | O modelo padrão `gemini-2.0-flash` está fixo como default. | [incerto] O ciclo de vida desse modelo pode já ter expirado. | Default configurável e verificado no boot (persona 13). Ver também C-01. | P |

---

## 4. Viabilidade técnica no stack atual

### 4.1 Pacotes Flutter (todos OSS)

| Pacote | Uso | Licença | Android/iOS | Web | Observação |
|---|---|---|---|---|---|
| `record` (já em uso, 5.2.1) | Captura WAV/PCM, stream PCM | [incerto] BSD-3-Clause, verificar no pub.dev | Sim | Sim (grava em blob; stream PCM depende do navegador) | No web o `path` é uma blob URL e o upload precisa usar bytes (IA-004). |
| `camera` (flutter/packages) | Preview com overlay, captura sem recompressão, stream de frames | BSD-3-Clause [conhecimento] | Sim | Parcial (`camera_web`: preview e foto, sem `startImageStream`) | Na web: foto sim, inferência no aparelho não. |
| `image_picker` (já em uso) | Foto simples (cama) | BSD-3-Clause | Sim | Sim | Passar `imageQuality: 100` e sem redimensionar para as fotos de visão. |
| `sensors_plus` | Nível e ângulo do aparelho (acelerômetro) para padronizar a altura e o ângulo da foto | BSD-3-Clause [conhecimento] | Sim | Parcial (DeviceMotion do navegador) | Guia "aparelho na horizontal, câmera para baixo". |
| `tflite_flutter` (mantido pelo time TensorFlow) | Inferência LiteRT (TFLite) no aparelho | Apache-2.0 [conhecimento] | Sim (delegates GPU/NNAPI/CoreML) | **Não** | Usar a versão compatível com o SDK real (IA-017). [incerto] Avaliar se já existe um pacote oficial com o nome LiteRT. O runtime LiteRT é Apache-2.0. |
| ONNX Runtime para Flutter (pacotes comunitários) | Alternativa ao LiteRT | ONNX Runtime é MIT. [incerto] Os wrappers Flutter são comunitários e variam em manutenção | Sim | Não (ONNX Runtime Web exigiria JS interop) | Preferir LiteRT no aparelho e ONNX no servidor. |
| `fftea` | FFT em Dart puro (checagens de qualidade e espectro simples no aparelho) | [incerto] Apache-2.0, verificar | Sim | **Sim** | O banco de filtros mel precisa ser implementado à mão (cerca de 100 linhas). Só para triagem. |
| `image` (Dart puro) | Variância do Laplaciano (desfoque), brilho e histograma | MIT [conhecimento] | Sim | Sim | Checagem de qualidade da foto na web e no celular. |
| ~~google_mlkit_*~~ | — | Proprietário (Google ML Kit) | — | — | **Excluído** pela regra OSS. |

**O que não roda na web e precisa de fallback no servidor:** toda inferência de modelo (LiteRT), o stream de frames da câmera e possivelmente o stream PCM em alguns navegadores. **Decisão: na web, captura + checagem de qualidade em Dart puro + inferência sempre no servidor.** Isso combina com o perfil da web (técnico no escritório, rotulagem e revisão), já que a captura de campo é majoritariamente mobile.

### 4.2 Processamento de áudio: onde fazer

| Opção | Bibliotecas OSS (licença) | Prós | Contras |
|---|---|---|---|
| Dart no aparelho | `fftea` [incerto Apache-2.0] | Offline, funciona na web | Ecossistema pobre (sem MFCC/VAD prontos), duplicação de código com o treino, CPU fraca em aparelho básico |
| Go no backend | `gonum/dsp/fourier` (BSD-3) [conhecimento], `go-audio/wav` [incerto Apache-2.0] | Sem serviço novo, binário único | Sem decodificador AAC/Opus em Go puro (exige ffmpeg, LGPL/GPL conforme o build). Sem VAD, YAMNet ou ecossistema de ML. Paridade com o treino em Python fica difícil |
| **Microserviço Python** | numpy/scipy (BSD-3), **librosa (ISC)**, soundfile/libsndfile (BSD-3 / LGPL-2.1, uso dinâmico ok), **Silero VAD (MIT)**, **YAMNet (Apache-2.0)** via LiteRT/ONNX, ONNX Runtime (MIT), FastAPI (MIT) | Mesmo código no treino e na produção, ecossistema completo, YAMNet já tem classes *Cough*, *Sneeze*, *Speech*, *Chicken, rooster* [conhecimento, ontologia AudioSet] | Mais um serviço (deploy, observabilidade). Custo de CPU |

**Recomendação:** microserviço Python sem estado para áudio e visão. O Go continua dono do banco, da autorização e do storage. No aparelho ficam só as checagens de qualidade da captura (nível, clipping, duração, estimativa de SNR, fala detectada por energia e cruzamento por zero), e o VAD real roda no servidor.

### 4.3 Visão: modelos OSS e licenças

| Tarefa | Recomendado (licença permissiva) | Evitar (motivo) |
|---|---|---|
| Detecção de aves (bounding box) | **YOLOX** (Apache-2.0), **RTMDet / MMDetection** (Apache-2.0), **RT-DETR** repositório original (Apache-2.0), **D-FINE** (Apache-2.0) [conhecimento] | **Ultralytics YOLOv5/8/11 (AGPL-3.0)**: oferecer como SaaS ou distribuir no app obriga a abrir o código ou comprar licença comercial. **YOLOv7/v9** (GPL-3.0). **YOLO-NAS** (pesos com licença não comercial) |
| Segmentação de instância / máscara para área | **SAM / SAM 2** (Apache-2.0), **MobileSAM** (Apache-2.0) para gerar máscaras a partir das caixas. Em seguida, treinar um segmentador leve próprio (RTMDet-Ins, Apache-2.0) | Mask R-CNN com pesos de origem de licença duvidosa |
| Detecção *zero-shot* "chicken" sem dataset | **OWLv2** (código e pesos Apache-2.0, via HF `transformers` Apache-2.0), **Grounding DINO** (Apache-2.0). Só no servidor, pesados | APIs de visão em nuvem (proprietárias) |
| Embeddings para escore de cama | **DINOv2** (Apache-2.0 desde 2023) [conhecimento] + regressão logística (scikit-learn, BSD-3) | — |
| Classificador leve no aparelho (evolução) | **MobileNetV3 / EfficientNet-Lite** (código Apache-2.0) com fine-tuning próprio | Pesos pré-treinados em ImageNet: os termos do ImageNet restringem a uso de pesquisa e a herança disso nos pesos é discutida juridicamente (C-04) |
| Marcador de referência de escala | **ArUco** (OpenCV contrib, Apache-2.0 a partir do 4.5) | — |
| Desfoque de pessoas (LGPD) | Detector "person" do próprio YOLOX/RTMDet COCO (Apache-2.0) | — |

### 4.4 Arquitetura recomendada

```
 [Flutter mobile/web]
   captura guiada (record/camera/image_picker/sensors_plus)
   checagem de qualidade em Dart puro (fftea, image)
   Drift: capturas_locais (arquivo + estado) ── upload retomável
        │ 1. POST /capturas (metadados, UUID do cliente) → URL pré-assinada
        │ 2. PUT direto no storage S3 (MinIO/alternativa)
        │ 3. POST /capturas/:id/concluir (sha256)
        ▼
 [Backend Go] (dono de authz, DB, alertas)
   capturas, ml_jobs (fila em Postgres: SELECT ... FOR UPDATE SKIP LOCKED)
   worker Go → chama o serviço de inferência com URL GET pré-assinada + metadados
   grava medicoes_estimadas → regras de alerta → alertas_eventos → FCM
   ia_service: resumo textual para o assistente
        │ HTTP interno (mTLS ou token de serviço, rede privada)
        ▼
 [egranja-ml (Python, OSS, stateless)]
   FastAPI + ONNX Runtime CPU + librosa + OpenCV + Silero VAD + YAMNet
   /v1/audio/analisar  /v1/visao/peso  /v1/visao/cama  /v1/saude
   modelos carregados do registry (MinIO) por versão
        ▲
 [Sensores fixos (evolução)] ESP32-S3/RPi: extraem features localmente
   MQTT egranja/{galpao}/acustica/features (vetor a cada 5 min)
   clipes brutos ocasionais via HTTP pré-assinado para rotulagem
```

| Alternativa | Prós | Contras | Veredito |
|---|---|---|---|
| Tudo no aparelho | Offline total, custo de servidor zero | Não roda na web, aparelho básico (persona José) é lento, app incha, sem dados centralizados para melhorar o modelo, atualizar modelo é difícil | Só na evolução, para modelos maduros |
| Tudo no Go | Um binário | Sem ecossistema de ML, CGO para ONNX (`onnxruntime_go`, MIT [conhecimento]), sem paridade com o treino | Não |
| **Go orquestra + Python infere (recomendado)** | Paridade treino/produção, autorização centralizada, web suportada, modelos trocados sem release do app | Serviço novo, custo de CPU, exige conectividade (o resultado chega quando houver sinal) | **Sim, no MVP** |
| Híbrido evoluído | Triagem no aparelho offline (YAMNet LiteRT ~4 MB [conhecimento], classificador de cama MobileNet int8 < 5 MB) e análise completa no servidor | Duas implementações de pré-processamento (risco de divergência, que exige teste de paridade) | Evolução (F5) |

**Fila:** Postgres com `SKIP LOCKED` evita infraestrutura nova (Redis/RabbitMQ). O volume esperado é baixo (dezenas a centenas de capturas por dia por região).

---

## 5. Pipelines técnicos

### 5.1 Bioacústica (16-A)

**Captura guiada (celular):** 60 s, WAV 16 kHz mono 16 bit, processamento do SO desligado. Posição: centro do galpão, a 1,0–1,5 m do piso, parado, sem falar. O operador registra o estado de ventiladores/exaustores, nebulização e aquecedores. Horário padronizado (duas janelas fixas, ex.: 7 h e 15 h, porque a vocalização tem ritmo circadiano e muda com a alimentação). Repetir em 2 ou 3 pontos do galpão se o galpão for maior que 100 m. Metadados automáticos: idade do lote, T/UR da última leitura IoT (`iot_readings`) ou entrada manual, modelo do aparelho.

**Pré-processamento:** remoção de DC, high-pass ~150 Hz (ventiladores concentram energia em baixa frequência e harmônicas da rotação), subtração espectral com perfil de ruído estimado nos quantis baixos de energia, normalização por RMS. Silero VAD (MIT) marca a fala: trechos com fala são **zerados** antes de persistir a cópia de dataset e entram como exclusão nas features.

**Features (janelas de 1 s, hop de 0,5 s):** mel-espectrograma 64 bandas, MFCC 13 + deltas, energia por banda (ex.: 0,15–1 / 1–2 / 2–4 / 4–8 kHz), centroide e planicidade espectral, taxa de vocalização (picos de energia em 2–5 kHz por minuto), eventos impulsivos curtos de banda larga (candidatos a tosse/espirro) e embeddings YAMNet com as probabilidades das classes *Cough*, *Sneeze*, *Chicken, rooster*, *Speech*.

**Saídas do MVP (heurísticas, não classificador):**
- `indice_risco_respiratorio` (0–100): taxa de eventos tipo tosse/espirro por minuto, normalizada pela **linha de base do próprio galpão e da idade** (z-score contra os dias anteriores do lote e contra lotes anteriores do mesmo galpão).
- `indice_estresse_termico` (0–100): combinação de taxa de vocalização, deslocamento espectral e T/UR (índice temperatura-umidade calculado com a fórmula aprovada pelo veterinário). Calor: ofego (*panting*) e redução de vocalização ativa. Frio: aumento de vocalização aguda de pintos (*distress calls*) nas primeiras semanas. [conhecimento, com padrão sujeito à validação 16-C]
- **Tendência:** inclinação em 48 h e alerta por variação, não por valor absoluto.

**Por que a tendência e não o valor:** cada galpão tem ruído próprio (ventilação túnel contra convencional, `galpaos.tipo_ventilacao`). Um valor absoluto não se compara entre galpões, a variação contra a linha de base do próprio galpão sim.

**A meta das 48 h:** com gravações pontuais 1 a 2 vezes por dia o poder de detecção é limitado. Sensores fixos com amostragem contínua são o caminho realista para antecedência. O app vai **medir** a antecedência retroativamente (data do primeiro alerta acústico contra a data em que a mortalidade diária passou de 0,5% ou contra o diagnóstico confirmado) e exibir isso.

### 5.2 Peso médio e uniformidade (16-B)

**Captura:** 5 fotos em pontos predefinidos do galpão (mapa simples frente/meio/fundo). Câmera apontada para baixo (≥ 80°, verificado com `sensors_plus`), altura padrão (ex.: braço estendido ≈ 1,6–1,8 m, ou bastão-suporte barato) e um **marcador ArUco impresso de 20 × 20 cm** no chão no quadro. O marcador dá a escala (cm/px) e corrige a perspectiva por homografia. Sem marcador, a estimativa fica muito pior e o app deve recusar ou exibir baixa confiança.

**Processamento:** detecção (YOLOX/RTMDet, Apache-2.0), depois máscara (MobileSAM com prompt de caixa) e filtragem. São descartadas as aves cortadas na borda, as sobrepostas (IoU de máscaras), as em postura atípica (excentricidade da elipse fora da faixa) e as fora da zona central do quadro (menor distorção). Por ave: área projetada em cm², comprimento e largura da elipse ajustada.

**Regressão calibrada:** `peso = a · área^b` (alometria, b ≈ 1,5 em teoria para área → volume) com prior por idade da curva Cobb/Ross do lote. **Calibração por lote:** cada pesagem manual feita até 24 h de uma captura vira um par (média de área, peso médio real). Com ≥ 2 pares, o coeficiente `a` é reajustado por lote (modelo hierárquico simples: coeficientes globais + ajuste do lote). A estimativa sai com intervalo (bootstrap das aves detectadas).

**Uniformidade/CV:** a distribuição de pesos estimados por ave dá CV e uniformidade. **Viés conhecido:** o erro de medição infla o CV. Correção: `CV_real² ≈ CV_obs² − CV_erro²`, com `CV_erro` estimado nos pares calibrados (requer pesagem individual, IA-011). Até haver pesos individuais, a uniformidade estimada é exibida como **indicativa**, não numérica.

**Literatura (incerteza marcada):** há trabalhos com câmeras fixas de cima e área projetada que relatam erro relativo de poucos por cento em condições controladas [conhecimento, ex.: Mollah et al., 2010, imagem digital para peso de frango, com confiança moderada na referência exata]. Existem produtos comerciais de câmera fixa para peso de frango [conhecimento: ex.: Fancom eYeNamic, proprietário, citado apenas como prova de viabilidade]. **Celular na mão, em lote comercial denso, é bem mais difícil.** Meta realista para o Beta: MAE de 5–8% do peso médio após calibração do lote, a ser medida e não prometida.

### 5.3 Escore de cama (16-B + 16-C)

**Escala proposta (a validar pelo veterinário):** 0 a 4 inspirada no protocolo Welfare Quality® para frangos [conhecimento, confiança moderada na redação exata]: 0 = seca e solta; 1 = seca mas não se move facilmente com o pé; 2 = marca a pegada; 3 = gruda na bota; 4 = emplastada/placas, crosta. Complementos manuais: **teste do punho** (aperta a cama na mão: esfarela / forma bola / escorre) e a região (perto de bebedouro, comedouro, parede ou centro).

**Captura:** foto a ~1 m, vertical, sem flash direto (reflexo em cama úmida engana), 1 foto por região numa grade 3 × 2 do galpão, o que gera um **mapa de calor por região** (usa `comprimento_m` e `largura_m` do galpão).

**Modelo MVP:** embeddings DINOv2 ViT-S/14 (Apache-2.0) congelados + regressão logística ordinal (scikit-learn, BSD-3). Com 100–300 fotos rotuladas já se obtém um classificador útil [conhecimento: *linear probing* sobre DINOv2 costuma funcionar bem com poucos rótulos, mas aqui sem medição própria]. Antes disso: **sem modelo**, apenas o registro do escore manual com foto (que já é dado de rotulagem). Evolução: destilar para MobileNetV3 int8 no aparelho.

---

## 6. Modelo de dados (migrations novas; nunca editar a 001)

### 6.1 PostgreSQL

```sql
-- 004_ia_campo.sql (esboço)
CREATE TABLE ia_campo_config (
  granja_id UUID PRIMARY KEY REFERENCES granjas(id),
  bioacustica_habilitada BOOLEAN NOT NULL DEFAULT false,
  visao_peso_habilitada  BOOLEAN NOT NULL DEFAULT false,
  visao_cama_habilitada  BOOLEAN NOT NULL DEFAULT false,
  compartilhar_para_treino BOOLEAN NOT NULL DEFAULT false, -- opt-in explícito
  updated_by UUID REFERENCES usuarios(id),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE consentimentos (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  usuario_id UUID NOT NULL REFERENCES usuarios(id),
  granja_id UUID REFERENCES granjas(id),
  finalidade VARCHAR(40) NOT NULL CHECK (finalidade IN
    ('captura_audio','captura_imagem','uso_treino_modelos')),
  versao_termo VARCHAR(20) NOT NULL,
  aceito_em TIMESTAMPTZ NOT NULL DEFAULT now(),
  revogado_em TIMESTAMPTZ,
  dispositivo VARCHAR(120)
);

CREATE TABLE capturas_midia (
  id UUID PRIMARY KEY,                       -- gerado no cliente (idempotência)
  granja_id UUID NOT NULL REFERENCES granjas(id),
  galpao_id UUID NOT NULL REFERENCES galpaos(id),
  lote_id UUID REFERENCES lotes(id),
  usuario_id UUID NOT NULL REFERENCES usuarios(id),
  origem VARCHAR(20) NOT NULL CHECK (origem IN ('celular','sensor_fixo')),
  dispositivo_id VARCHAR(80),
  tipo VARCHAR(10) NOT NULL CHECK (tipo IN ('audio','foto','video')),
  finalidade VARCHAR(20) NOT NULL CHECK (finalidade IN ('bioacustica','peso','cama')),
  storage_key TEXT NOT NULL,
  content_type VARCHAR(60) NOT NULL,
  tamanho_bytes BIGINT,
  sha256 CHAR(64),
  duracao_s NUMERIC(6,2), sample_rate INTEGER,
  largura_px INTEGER, altura_px INTEGER,
  regiao_galpao VARCHAR(20),                 -- ex.: 'frente-esq', grade 3x2
  capturado_em TIMESTAMPTZ NOT NULL,         -- relógio do aparelho
  recebido_em TIMESTAMPTZ,                   -- relógio do servidor
  idade_lote_dias INTEGER,
  metadados JSONB NOT NULL DEFAULT '{}',     -- T/UR, ventilação, ângulo, aruco, app_versao, modelo aparelho
  qualidade JSONB,                           -- snr, clipping, blur, brilho
  contem_fala BOOLEAN,                       -- VAD
  status VARCHAR(20) NOT NULL DEFAULT 'aguardando_upload' CHECK (status IN
    ('aguardando_upload','recebida','processando','processada','rejeitada_qualidade','erro')),
  consentimento_id UUID REFERENCES consentimentos(id),
  retencao_ate DATE,
  deleted_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_capturas_galpao_data ON capturas_midia(galpao_id, finalidade, capturado_em DESC);
CREATE INDEX idx_capturas_lote ON capturas_midia(lote_id, capturado_em DESC);

CREATE TABLE ml_modelos (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tarefa VARCHAR(30) NOT NULL,               -- bioacustica_risco, peso_area, cama_escore, deteccao_aves, vad...
  versao VARCHAR(20) NOT NULL,               -- semver
  tipo VARCHAR(10) NOT NULL CHECK (tipo IN ('regras','onnx','tflite')),
  runtime VARCHAR(10) NOT NULL CHECK (runtime IN ('servidor','aparelho')),
  storage_key TEXT, sha256 CHAR(64), tamanho_bytes BIGINT,
  licenca VARCHAR(40) NOT NULL,              -- ex.: 'Apache-2.0' (rastreio da regra OSS)
  origem_pesos TEXT,                         -- URL/commit do upstream
  dataset_versao_id UUID,
  metricas JSONB,                            -- MAE, F1, kappa, por segmento
  status VARCHAR(15) NOT NULL DEFAULT 'rascunho' CHECK (status IN
    ('rascunho','beta','ativo','aposentado')),
  min_app_versao VARCHAR(20),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (tarefa, versao, runtime)
);

CREATE TABLE ml_jobs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  captura_id UUID NOT NULL REFERENCES capturas_midia(id),
  tarefa VARCHAR(30) NOT NULL,
  status VARCHAR(12) NOT NULL DEFAULT 'pendente' CHECK (status IN ('pendente','rodando','ok','erro')),
  tentativas INTEGER NOT NULL DEFAULT 0, erro TEXT,
  locked_at TIMESTAMPTZ, created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_ml_jobs_pendentes ON ml_jobs(status, created_at) WHERE status = 'pendente';

CREATE TABLE medicoes_estimadas (
  id UUID PRIMARY KEY,                       -- cliente ou servidor
  captura_id UUID REFERENCES capturas_midia(id),
  lote_id UUID REFERENCES lotes(id),
  galpao_id UUID NOT NULL REFERENCES galpaos(id),
  tipo VARCHAR(40) NOT NULL CHECK (tipo IN ('peso_medio_g','cv_pct','uniformidade_pct',
     'escore_cama','indice_risco_respiratorio','indice_estresse_termico',
     'taxa_vocalizacao_min','eventos_tosse_min','contagem_aves_quadro')),
  valor NUMERIC(12,3) NOT NULL,
  intervalo_inf NUMERIC(12,3), intervalo_sup NUMERIC(12,3),
  confianca NUMERIC(4,3),
  modelo_id UUID NOT NULL REFERENCES ml_modelos(id),
  executado_em VARCHAR(10) NOT NULL CHECK (executado_em IN ('servidor','aparelho')),
  detalhes JSONB,                            -- distribuição, n aves, mapa por região, componentes do índice
  status VARCHAR(20) NOT NULL DEFAULT 'valida' CHECK (status IN
    ('valida','baixa_qualidade','contestada')),
  medido_em TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_medicoes_galpao_tipo ON medicoes_estimadas(galpao_id, tipo, medido_em DESC);

CREATE TABLE rotulos (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  captura_id UUID NOT NULL REFERENCES capturas_midia(id),
  rotulador_id UUID NOT NULL REFERENCES usuarios(id),
  papel VARCHAR(15) NOT NULL CHECK (papel IN ('produtor','tecnico','veterinario')),
  tarefa VARCHAR(30) NOT NULL,
  valor JSONB NOT NULL,                      -- {"classe":"suspeita_respiratoria"} | {"escore":3} | {"segmentos":[{"ini":1.2,"fim":1.5,"classe":"tosse"}]}
  confianca SMALLINT CHECK (confianca BETWEEN 1 AND 3),
  protocolo_versao VARCHAR(20) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (captura_id, rotulador_id, tarefa)  -- vários rotuladores por item, para medir concordância
);

CREATE TABLE pares_calibracao_peso (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  lote_id UUID NOT NULL REFERENCES lotes(id),
  pesagem_id UUID NOT NULL REFERENCES pesagens(id),
  medicao_id UUID NOT NULL REFERENCES medicoes_estimadas(id),
  delta_horas NUMERIC(5,1) NOT NULL,
  peso_real_g NUMERIC(10,2) NOT NULL, peso_estimado_g NUMERIC(10,2) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE datasets_versoes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  tarefa VARCHAR(30) NOT NULL, versao VARCHAR(20) NOT NULL,
  manifest_key TEXT NOT NULL,                -- lista de captura_id + rótulo consolidado (MinIO)
  n_amostras INTEGER NOT NULL, criterios JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE alertas_eventos (               -- pré-requisito (IA-008), útil para todo o app
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  lote_id UUID NOT NULL REFERENCES lotes(id),
  galpao_id UUID REFERENCES galpaos(id),
  tipo VARCHAR(50) NOT NULL,
  origem VARCHAR(15) NOT NULL CHECK (origem IN ('regra','iot','bioacustica','visao')),
  prioridade VARCHAR(10) NOT NULL,
  mensagem TEXT NOT NULL, valor NUMERIC(12,3), limite NUMERIC(12,3),
  medicao_id UUID REFERENCES medicoes_estimadas(id),
  estado VARCHAR(20) NOT NULL DEFAULT 'aberto' CHECK (estado IN
    ('aberto','reconhecido','resolvido','falso_positivo')),
  feedback_por UUID REFERENCES usuarios(id), feedback_texto TEXT,
  chave_dedup VARCHAR(120) NOT NULL,         -- tipo+lote+janela
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (chave_dedup)
);

ALTER TABLE usuarios ADD COLUMN habilitacao VARCHAR(20)
  CHECK (habilitacao IN ('veterinario','zootecnista','agronomo'));   -- IA-014
ALTER TABLE usuarios ADD COLUMN registro_profissional VARCHAR(30);
-- e ajuste do CHECK de ia_interacoes.tipo (IA-012) e de iot_readings.sensor_tipo se as features acústicas forem gravadas lá
```

**Regras:** a medição estimada **nunca** grava em `pesagens`. A tela de pesagem e os indicadores oficiais (ICA, IEP, remuneração) continuam usando só a balança. A estimativa aparece em paralelo, com o selo "Estimado por câmera (Beta)".

### 6.2 Storage (bucket S3)

`egranja-ia/{granja_id}/{galpao_id}/{finalidade}/{yyyy}/{mm}/{captura_id}.{wav|jpg|mp4}`, privado, criptografia no servidor, lifecycle por prefixo (retenção, seção 9). Datasets e modelos em `egranja-ml/datasets/...` e `egranja-ml/modelos/{tarefa}/{versao}/`.

### 6.3 Drift (schema v2, depois de IA-016)

- `CapturasLocais` (PK texto = UUID; caminho local do arquivo; metadados JSON; `estadoUpload`: pendente/enviando/enviado/concluído/erro; tentativas; `bytesEnviados` para retomada; `qualidadeJson`).
- `MedicoesEstimadasLocais` (espelho de leitura e resultados do aparelho na evolução).
- `ModelosLocais` (tarefa, versão, caminho, sha256, ativo).

Na web, o arquivo fica em IndexedDB (via Drift web, blob) e o upload é imediato quando há conexão.

---

## 7. Endpoints novos (todos sob `/api/v1`, com checagem de dono do lote/galpão)

| Método e rota | Função |
|---|---|
| `GET/PUT /granjas/:id/ia-campo/config` | Liga/desliga cada recurso por granja e o opt-in de treino |
| `POST /consentimentos` · `DELETE /consentimentos/:id` | Aceite e revogação, com versão do termo |
| `POST /capturas` | Cria a captura (UUID do cliente, idempotente) e devolve a URL PUT pré-assinada (expira em 15 min) |
| `POST /capturas/:id/concluir` | Confirma o upload (sha256, tamanho, tipo real), muda o status para `recebida` e cria o `ml_job` |
| `GET /capturas/:id` | Status + medições + qualidade |
| `GET /lotes/:id/capturas?finalidade=&de=&ate=` | Histórico |
| `DELETE /capturas/:id` | Exclusão pelo titular (apaga o objeto e anonimiza os derivados) |
| `GET /lotes/:id/medicoes-estimadas?tipo=&de=&ate=` | Série para gráficos |
| `POST /medicoes-estimadas` | Resultado calculado no aparelho (evolução). Idempotente por UUID |
| `GET /galpoes/:id/ia-campo/risco?de=&ate=` | Índices acústicos + tendência + componentes |
| `GET /lotes/:id/ia-campo/desempenho` | Precisão medida (MAE peso contra balança, concordância do escore de cama, falsos alarmes) exibida ao usuário |
| `GET /rotulagem/fila?tarefa=&granja_id=` | Fila do técnico/veterinário, priorizada por incerteza do modelo e pelos alertas abertos |
| `POST /capturas/:id/rotulos` | Rótulo (classe, escore, segmentos) |
| `GET /capturas/:id/midia` | URL GET pré-assinada curta (para tocar o áudio ou ver a foto) |
| `GET /capturas/:id/espectrograma` | PNG gerado pelo serviço ML (cache no storage) para a tela de rotulagem |
| `GET /ml/modelos/manifest?plataforma=&app_versao=` | Modelos de aparelho ativos para a granja (evolução) |
| `GET /ml/modelos/:id/download` | URL pré-assinada + sha256 |
| `PATCH /alertas/:id` | Reconhecer, resolver ou marcar falso positivo (feedback) |

**Serviço interno egranja-ml** (rede privada, token de serviço): `POST /v1/audio/analisar`, `POST /v1/visao/peso`, `POST /v1/visao/cama`, `POST /v1/audio/espectrograma`, `GET /v1/saude`, `GET /v1/modelos`. Recebe URL pré-assinada + metadados e devolve JSON. Não acessa o Postgres.

**MQTT (evolução):** `egranja/{galpao_id}/acustica/features` (payload `{v:1, device_id, ts, janela_s, features:{...}, versao_extrator}`). Exige ACL por dispositivo (persona 12).

---

## 8. Telas novas do app (Flutter)

1. **IA de Campo (Beta)**, aba no detalhe do lote (`/lotes/:loteId/ia-campo`): cards "Som do galpão", "Peso por câmera" e "Cama", cada um com a última leitura, a tendência e o selo de precisão medida ("Erro médio contra balança neste lote: 6%"). Aparece só se o recurso estiver ligado na granja.
2. **Captura de áudio guiada**: checklist de 4 itens (ficar parado no centro, ninguém falando, ventilação no estado normal, sem máquina ligada perto), seletor do estado de ventilação/nebulização, VU-meter grande, contagem regressiva de 60 s, botão grande (luvas e sol). No fim: qualidade (ok/refazer) e aviso "detectamos voz; o trecho será descartado".
3. **Captura de peso guiada**: mapa dos 5 pontos, preview com overlay (quadro-alvo, detecção do ArUco em tempo real quando possível), nível pelo acelerômetro ("incline menos"), checagem de desfoque e brilho e progresso 1/5…5/5.
4. **Captura de cama**: grade 3 × 2 do galpão, foto por região, escore manual opcional 0–4 com fotos de referência e teste do punho.
5. **Resultado**: valor + faixa ("1,82 kg, entre 1,74 e 1,90"), comparação com a curva da linhagem, "Estimado por câmera (Beta), não substitui a balança", botão **"Confirmar com balança"** que abre `nova_pesagem_screen.dart` e gera o par de calibração.
6. **Série do índice acústico por galpão**: gráfico com faixas (normal/atenção), marcação de mortalidade diária e T/UR no mesmo eixo de tempo e explicação em linguagem simples do que fazer (texto validado pelo veterinário).
7. **Rotulagem (técnico/veterinário)**: fila, player com espectrograma, marcação de segmentos (tosse, espirro, estertor, fala, ruído de máquina), classe geral do clipe, escore de cama com fotos-âncora e indicação de concordância com outros rotuladores. Na web funciona igual, porque é o lugar ideal para rotular em volume.
8. **Configuração da granja**: liga/desliga por recurso, termo de consentimento, opt-in de uso para treino e "apagar minhas gravações".
9. **Alertas**: novos tipos com origem "Som do galpão (Beta)" e ações "reconhecer" e "foi alarme falso".

---

## 9. Integrações, entrega de modelos e LGPD

**Alertas (com limiares a validar pelo veterinário, 16-C):**
- `risco_respiratorio_acustico`: índice > p95 da linha de base do galpão por 2 leituras seguidas, ou inclinação em 48 h acima do limiar. Prioridade **MÉDIA no Beta**. Sobe para ALTA se coincidir com queda de água > 15% (regra 5 existente) ou com mortalidade diária em alta. Nunca CRÍTICA só pelo som.
- `estresse_termico_acustico`: índice alto + T/UR da última leitura. ALTA quando confirmado pelo IoT.
- `cama_umida`: ≥ 2 regiões com escore ≥ 3.
- `uniformidade_estimada_baixa`: sugere pesagem individual, sem afirmar nada.
- Todo alerta grava em `alertas_eventos`, deduplica por janela de 12 h, dispara FCM ao técnico (`notificacao_service.go:134`) e aceita feedback.

**Texto ao produtor (regra 16-C):** "Sinal de risco. Não é diagnóstico. Observe as aves (respiração, olhos, consumo de água) e acione seu técnico." Nunca nomear doença ("bronquite infecciosa") na tela do produtor. Para o técnico/veterinário, os componentes do índice podem ser mostrados.

**Assistente (Gemini, existente):** `buildContextoLote` (`ia_service.go:175`) recebe linhas como "Índice respiratório acústico (Beta, precisão ainda não validada): 62/100, +18 em 48 h" e "Peso estimado por câmera (Beta, erro médio 6%): 1,82 kg". O system prompt recebe a regra de não diagnosticar (IA-013). **Nunca enviar áudio nem imagem bruta ao Gemini** (terceiro proprietário, LGPD). Ver C-01.

**Entrega de modelos ao aparelho (evolução F5):** manifest por plataforma e versão do app. Download só no Wi-Fi ou com consentimento de dados móveis, em diretório de suporte do app, com verificação de sha256, mantendo a versão anterior para rollback e desativação remota por `ml_modelos.status`. Orçamento: < 5 MB por modelo (int8), sem nada embarcado no APK além do código. Na web não há download, só servidor.

**LGPD (16-D, alinhar com persona 11):**
- **Base legal e aviso:** termo específico antes da primeira captura, explicando finalidade, retenção e que a voz é descartada. Consentimento separado e opcional para "usar para treinar modelos".
- **Voz:** aviso na captura (VAD por energia no aparelho), Silero VAD no servidor, trechos com fala zerados na cópia persistida e áudio original apagado em até 24 h após o processamento quando houver fala. Áudio sem fala: retenção de 90 dias, ou indefinida apenas se rotulado e com opt-in de treino.
- **Imagens:** remover EXIF/GPS no aparelho, detectar "person" e desfocar antes de persistir para o dataset.
- **Terceiros:** nenhuma mídia sai para terceiros. O serviço de inferência é próprio e OSS.
- **Direitos do titular:** `DELETE /capturas/:id`, exclusão em cascata na revogação e exportação das próprias capturas.
- A especificação não tem seção de LGPD (IA-018): levar ao checkpoint.

---

## 10. Estratégia de dados honesta

| Recurso | Entregável **sem** dataset rotulado | Depende de coleta | Métrica exibida |
|---|---|---|---|
| Bioacústica | Qualidade de captura, VAD, taxa de vocalização, energia por banda, eventos tipo tosse (YAMNet, genérico, treinado em humanos e outros sons e não em frangos), índice relativo à linha de base do galpão, tendência | Classificador conforto/calor/frio/respiratório: centenas de clipes rotulados por veterinário com desfecho confirmado (necropsia/sorologia/PCR quando houver). Detector de tosse específico de frango: milhares de segmentos rotulados | Correlação do índice com a mortalidade em D+1/D+2, taxa de falso alarme (feedback), antecedência medida |
| Peso | Contagem e área por detector/segmentador genérico (OWLv2/SAM zero-shot no servidor, Apache-2.0) + regressão alométrica com prior da curva e **calibração pelas pesagens reais do próprio lote** | Detector ajustado para frango em vista de cima em galpão comercial (≈ 300–1.000 imagens com caixas, que o SAM ajuda a rotular). Pesos individuais para uniformidade | MAE % contra a balança por lote e por idade |
| Uniformidade | Indicativa (CV observado com aviso de viés) | Pesagens individuais (IA-011) para estimar o erro de medição | Diferença de CV contra a balança individual |
| Cama | Registro manual do escore + foto (já é rótulo). Agrupamento por embeddings para sugerir "parecida com fotos escore X" | 100–300 fotos com escore de técnico/veterinário (2 rotuladores numa parte, para medir kappa) | Kappa ponderado contra o veterinário |

**Datasets públicos (confiança marcada):**
- **AudioSet / YAMNet** [conhecimento]: classes genéricas (*Chicken, rooster*, *Fowl*, *Cough*, *Sneeze*, *Speech*). Os rótulos do AudioSet são CC-BY. Os pesos do YAMNet são Apache-2.0. Útil para VAD e eventos genéricos. **Não** distingue estados sanitários de frangos.
- **Vocalização de frangos e galinhas:** existem coleções pequenas em Zenodo, Kaggle e Mendeley Data [incerto: rótulos, condições e licenças variam e é preciso conferir caso a caso, e muitos são de poedeiras e não de frango de corte]. Linhas de pesquisa conhecidas [conhecimento, referências a confirmar]: vocalização e peso/idade em frangos jovens (Fontana, Tullo, Guarino et al., Universidade de Milão, ~2015–2017); detecção de estertores (*rales*) em aves com doença respiratória (Georgia Tech, ~2014–2016); estresse térmico por vocalização em poedeiras (China Agricultural University, ~2018–2020). Os produtos comerciais de monitoramento de tosse (ex.: SoundTalks, em suínos) são proprietários e não fornecem dados.
- **Imagens de frangos:** Roboflow Universe tem dezenas de datasets comunitários de "chicken detection" [conhecimento: existem, mas a qualidade e a licença variam por dataset (CC-BY-4.0, outras ou nenhuma); conferir uma por uma, e poucos são de vista de cima em galpão comercial]. COCO tem a classe "bird" (CC-BY-4.0 nas anotações, imagens do Flickr com licenças mistas), útil só como inicialização.
- **Cama:** não conheço dataset público rotulado de escore de cama com confiança. **Assumir coleta própria.**

**Protocolo de rotulagem (16-C):** guia de rotulagem com exemplos de áudio e foto por classe, versionado (`protocolo_versao`). Classes de áudio: conforto, estresse por calor, estresse por frio, suspeita respiratória e inconclusivo. Segmentos: tosse, espirro, estertor, fala, máquina. 20% dos itens com dupla rotulagem para medir concordância (kappa). Rótulos do produtor contam como fracos e entram com peso menor. **Desfecho** (mortalidade por causa, diagnóstico laboratorial, vacinação recente de BI/ND, porque a reação vacinal também causa sinais respiratórios) é ligado à captura pela janela de tempo.

**MLOps:** dataset = manifest versionado no storage (lista de `captura_id` + rótulo consolidado). Treino offline em notebook/pipeline Python (PyTorch, BSD-3) com exportação para ONNX (Apache-2.0) e LiteRT. Registro em `ml_modelos` com licença e origem dos pesos. Promoção rascunho → beta → ativo só com métricas em conjunto de validação **separado por granja** (para não vazar o galpão entre treino e teste). Retreino mensal ou a cada N rótulos novos. Monitoramento em produção: MAE contra a balança, deriva (distribuição de features por modelo de aparelho) e taxa de falso alarme. Opcionais OSS: **Label Studio Community** (Apache-2.0) para rotulagem em massa no escritório; **MLflow** (Apache-2.0) ou **DVC** (Apache-2.0) se a tabela simples ficar curta.

---

## 11. Conflitos com a regra OSS (decisão do usuário)

| ID | Conflito | Opções |
|---|---|---|
| C-01 | O assistente usa **Gemini** (proprietário), já em produção (`ia_service.go:12,56`). A IA de campo só envia resumo textual a ele, mas continua dependente de API proprietária. | (a) manter o Gemini só como camada de texto (recomendado no curto prazo); (b) migrar para um LLM de pesos abertos auto-hospedado (ex.: famílias Qwen/Mistral sob Apache-2.0 [incerto por modelo e versão]) com custo de GPU; (c) desligar o resumo de IA de campo no assistente. |
| C-02 | **Ultralytics YOLO** (AGPL-3.0) é o detector mais popular e mais documentado. | Usar YOLOX, RTMDet, RT-DETR ou D-FINE (Apache-2.0). O custo é um pouco mais de engenharia de treino. Recomendado. |
| C-03 | **MinIO** (servidor) é AGPL-3.0, e [incerto] a distribuição comunitária mudou em 2025 (recursos e binários). Usar sem modificação, como serviço separado, costuma ser considerado aceitável, mas é decisão jurídica. | (a) manter o MinIO sem modificação; (b) **SeaweedFS** (Apache-2.0); (c) Ceph RGW (LGPL); (d) S3 gerenciado (proprietário). O código Go usa `minio-go` (Apache-2.0), que funciona com qualquer S3, então a troca é barata. |
| C-04 | Pesos pré-treinados em **ImageNet** e **COCO** (imagens Flickr com licenças mistas): o código é Apache/BSD, mas a cadeia de direitos dos pesos é juridicamente discutida. | Aceitar o risco (prática de mercado), ou preferir modelos com pesos declaradamente Apache-2.0 (DINOv2, SAM, OWLv2) e treinar o detector final com dados próprios. |
| C-05 | **FCM** (push) é proprietário e já está em uso. | Fora do escopo da IA de campo. Registrar apenas. Alternativa OSS: ntfy/UnifiedPush, com UX pior no Android comum. |

Licenças dos componentes recomendados (resumo): Flutter plugins `record` [incerto BSD-3], `camera`/`image_picker`/`sensors_plus` (BSD-3), `tflite_flutter` e LiteRT (Apache-2.0), `fftea` [incerto Apache-2.0], `image` (MIT), Drift (MIT). Go: `minio-go` (Apache-2.0), gonum (BSD-3). Python: FastAPI (MIT), ONNX Runtime (MIT), ONNX (Apache-2.0), PyTorch (BSD-3), numpy/scipy/scikit-learn (BSD-3), librosa (ISC), OpenCV ≥ 4.5 (Apache-2.0), Silero VAD (MIT), YAMNet (Apache-2.0), DINOv2/SAM/SAM2/MobileSAM/OWLv2/Grounding DINO/YOLOX/RTMDet/RT-DETR/D-FINE (Apache-2.0), Label Studio CE/MLflow/DVC (Apache-2.0). Mosquitto (EPL-2.0/EDL-1.0). **Toda licença marcada [incerto] precisa ser conferida no repositório upstream antes da adoção, e a coluna `ml_modelos.licenca` guarda o resultado.**

---

## 12. Plano de implementação em fatias

Pré-requisitos das ondas 1 e 2 (não são da IA, mas bloqueiam): testes de caracterização + CI Flutter; **upload real (IA-001/002)**; credenciais do storage (IA-019); autorização por objeto; contrato de sync corrigido (IA-007); permissões Android/iOS (IA-005); toolchain alinhado (IA-017).

| Fatia | Conteúdo | Esforço | Depende de |
|---|---|---|---|
| **F0, fundação de mídia e governança** | Tabelas `capturas_midia`, `consentimentos`, `ia_campo_config`, `alertas_eventos`, `ml_modelos`, `ml_jobs`; URL pré-assinada; Drift v2 com `CapturasLocais` e upload retomável; perfil de captura WAV; web via bytes; termo e consentimento; flags por granja; papel de veterinário; esqueleto do `egranja-ml` (FastAPI, `/v1/saude`, Dockerfile não root, compose) | **G** | Ondas 1 e 2, IA-016 |
| **F1, Beta "Cama" (o menor risco, mais rápido para gerar valor e rótulo)** | Captura por região + escore manual 0–4 + teste do punho; mapa de calor; alerta `cama_umida` pelo escore **manual**; fila de rotulagem de fotos. Depois de ~150 rótulos: DINOv2 + regressão logística no servidor, com kappa exibido | **M** | F0 |
| **F2, Beta "Peso por câmera"** | Captura guiada (camera + sensors_plus + ArUco); detecção/segmentação zero-shot no servidor; regressão alométrica + prior da curva; calibração automática a cada pesagem real (`pares_calibracao_peso`); tela de resultado com MAE do lote; uniformidade "indicativa". Em paralelo (domínio): pesagem individual + CV/uniformidade oficiais (IA-011) | **G** | F0, IA-011 |
| **F3, Beta "Som do galpão"** | Captura guiada 60 s; pipeline heurístico (VAD, bandas, vocalização, YAMNet); linha de base por galpão; índice e tendência; job horário (IA-015); alertas acústicos MÉDIA com feedback; espectrograma e rotulagem de segmentos; resumo para o assistente + regra de não diagnosticar (IA-013) | **G** | F0, alertas persistidos, push (IA-009) |
| **F4, avaliação e primeiros modelos treinados** | Painel de desempenho por recurso; detector de frango ajustado (YOLOX/RTMDet) com dados próprios; classificador acústico supervisionado se houver ≥ algumas centenas de clipes com desfecho; análise retroativa da antecedência do alerta | **G** | 2 a 3 lotes completos com F1 a F3 em uso |
| **F5, edge (offline)** | Manifest e download de modelos; YAMNet e classificador de cama em LiteRT no aparelho (Android/iOS); teste de paridade de features Dart/Python; web segue no servidor | **M** | F4 com modelos aprovados |
| **F6, sensores fixos** | Firmware de referência (ESP32-S3 ou Raspberry Pi) extraindo features; tópico MQTT `acustica/features` com ACL; clipes brutos ocasionais para rotulagem; índice contínuo (melhor chance de antecedência real) | **G** | F3, IoT seguro (persona 12), hardware definido pelo usuário |

Ordem sugerida (diferente da ordem da Onda 5 do prompt, para avaliação do Tech Lead): **F0 → F1 (cama) → F2 (peso) → F3 (som)**. A cama vem antes do peso porque gera rótulo desde o primeiro dia, não depende de modelo e tem o menor risco de dano por erro. Cada fatia entra como Beta, com flag por granja e precisão visível.

---

## 13. Riscos e o que o veterinário precisa validar

| Risco | Probabilidade/impacto | Mitigação |
|---|---|---|
| Precisão insuficiente do peso com celular na mão | Alta / médio | ArUco obrigatório, recusar captura ruim, calibração por lote, exibir MAE real e nunca substituir a balança |
| Variação de luz (galpão escuro, dark house, sol entrando pela cortina) | Alta / médio | Checagem de brilho e desfoque, instrução de luz, normalização. Em dark house, aceitar luz de manejo e registrar a condição |
| Ruído de ventiladores, exaustores, nebulizadores e alimentadores | Alta / alto (áudio) | Registrar o estado dos equipamentos, linha de base por galpão, high-pass e subtração espectral, comparar só leituras de condição parecida |
| Falsos alarmes acústicos que desgastam a confiança | Alta / alto | Prioridade MÉDIA no Beta, deduplicação, feedback "alarme falso", limiar ajustado por galpão, combinar com água/mortalidade antes de escalar |
| Aparelhos fracos (Android básico, persona José) | Média / médio | MVP sem inferência no aparelho, só checagens leves em Dart. Fila de upload offline |
| Tamanho do app | Baixa / médio | Nenhum modelo embarcado. Download sob demanda (F5) |
| Custo de servidor (CPU de visão) | Média / médio | Inferência assíncrona em CPU com ONNX Runtime, modelos pequenos, *zero-shot* pesado (OWLv2/SAM) só até ter detector próprio, lote de jobs |
| Upload em 3G rural | Alta / médio | WAV 60 s ≈ 1,9 MB e fotos ≈ 1–3 MB cada. Upload retomável só no Wi-Fi opcional. FLAC (sem perdas) reduz ~40–50% [conhecimento] se o `record` suportar na plataforma |
| Vazamento de voz e imagem de pessoas | Média / alto | VAD, desfoque, retenção curta, bucket privado, consentimento |
| Dependência de rótulos que não chegam | Alta / alto | Rotulagem embutida no fluxo do técnico (a fila prioriza os alertas abertos), escore manual da cama como rótulo nativo |
| Licenças (AGPL, pesos) | Média / alto | Tabela de licenças + coluna `licenca` em `ml_modelos` + conflitos C-01 a C-05 |

**Validação do veterinário (16-C):** (1) estados detectáveis e nomenclatura exibida (sem nome de doença ao produtor); (2) limiares e prioridade de cada alerta novo; (3) texto de recomendação para cada alerta ("o que fazer agora"); (4) escala de escore de cama (0–4) com fotos-âncora regionais; (5) protocolo de rotulagem de áudio (classes, segmentos, confiança, uso do desfecho laboratorial); (6) fatores de confusão a registrar (vacinação BI/ND recente, troca de ração, manejo de cortina, apanha); (7) índice térmico (fórmula THI e faixas por idade); (8) revisão periódica dos falsos alarmes.

---

## 14. Perguntas que só o usuário pode responder

1. Há **veterinário ou técnico disponível para rotular** (quantas horas por semana) e acesso a **diagnóstico laboratorial** (PCR/sorologia/necropsia) para confirmar os casos respiratórios?
2. **Aparelhos-alvo:** modelos e faixa de Android/iOS dos produtores e técnicos? A captura guiada na web precisa existir ou a web fica só para revisão e rotulagem?
3. Existem ou estão previstos **sensores fixos** (quais, quantos galpões, energia e conectividade no galpão)? Quem fornece o hardware?
4. Existem **pesagens com balança** em volume para calibrar (frequência por lote)? É viável fazer **pesagem individual** (ave a ave) em parte das pesagens?
5. Toolchain real: `flutter --version` mostra 3.38/Dart 3.10 ou 3.41+/Dart 3.11 (IA-017)?
6. Conflitos OSS C-01 a C-05: manter o Gemini como camada de texto? Manter o MinIO (AGPL) ou trocar por SeaweedFS? Aceitar pesos pré-treinados em ImageNet/COCO?
7. Política de **retenção** e opt-in de uso para treino: dados de uma granja podem melhorar o modelo usado pelas outras?
8. Onde roda o microserviço Python (mesma VM do backend, outra VM, GPU disponível)? Qual o teto de custo mensal?
9. Prioridade de negócio entre os três recursos: concorda com a ordem cama → peso → som?
