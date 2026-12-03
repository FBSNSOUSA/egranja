# Diagnóstico e desenho: Mapa de Tempo em Tempo Real (persona 13-B, Meteorologia e GIS)

Projeto: eGranja, repositório em `C:\Users\fbdsn\Documents\egranja`.
Data da pesquisa: 03/12/2026. Fase: diagnóstico e desenho. Nenhum arquivo do repositório foi alterado.

> **Regra do usuário (recebida durante a análise):** usar sempre recursos **open source, dados abertos e auto-hospedáveis**. Por isso a biblioteca de mapa recomendada é OSS (`flutter_map`). As camadas vêm de dados abertos (NASA GIBS/GOES, NOAA, Open-Meteo auto-hospedado, GFS/ICON) e o render de tiles e do vento é feito por nós no backend. Fontes proprietárias aparecem só como "não recomendado / alternativa", com o motivo. Quando uma camada não tem fonte aberta viável, isso aparece como **conflito para o usuário decidir**.

---

## 1. Resumo executivo

- **O que existe hoje.** O app tem só a previsão numérica da Open-Meteo, pedida por galpão a cada abertura de tela e sem cache de leitura, mais regras simples de alerta diário. Não há mapa de tempo. O código com `google_maps_flutter` (galpões em mapa híbrido) está **morto**: ninguém importa o arquivo e não há chave de API configurada.
- **Problemas graves encontrados no clima atual:**
  1. Quando o backend falha, o app mostra **previsão inventada** com o rodapé "Dados de Open-Meteo" (MET-001).
  2. O backend usa a **API pública gratuita da Open-Meteo, que não pode ser usada comercialmente**, num SaaS (MET-002).
  3. O agendador de clima não faz nada (MET-004).
- **Recomendação de stack (toda aberta):**
  - Mapa: `flutter_map` 8.3.x (BSD-3).
  - Mapa base: raster próprio a partir de dados do OSM (OpenFreeMap/OpenMapTiles + tileserver-gl). Os tiles públicos do OSM servem só para desenvolvimento.
  - Nuvens: NASA GIBS `GOES-East_ABI_GeoColor_v0_NRT` e `GOES-East_ABI_Band13_Clean_Infrared_v0_NRT`, com proxy e cache.
  - Precipitação observada: estimativa por satélite NOAA GOES-19 (Enterprise Rain Rate/RRQPE, a cada 10 min, 2 km), renderizada por nós.
  - Raios: NOAA GOES-19 GLM.
  - Vento, temperatura, umidade e chuva prevista: Open-Meteo **auto-hospedado** (AGPL, dados CC BY 4.0), alimentado por GFS/ICON/ECMWF open data.
  - Partículas de vento: `CustomPainter` próprio sobre o `flutter_map`.
- **Conflito principal (decisão do usuário):** não há **radar meteorológico de solo aberto e confirmado** para o Brasil. Os radares são do DECEA/REDEMET (API com chave e termos não confirmados), do Cemaden e do CPTEC (licença CC BY-ND, sem API documentada). O MVP proposto usa **chuva estimada por satélite** em vez de radar. É menos preciso em células convectivas pequenas, mas é aberto e cobre o Brasil inteiro. Ver seção 6.
- **Conflito de ambiente:** o `pubspec.yaml` exige Dart `^3.11.3` (`flutter_app/pubspec.yaml:7`) e o `pubspec.lock` foi resolvido para Dart >=3.11.3. A máquina tem Flutter 3.38.5 com Dart 3.10.4, então `flutter pub get` falha localmente. O `flutter_map` 8.4.0 exige Flutter >=3.41. O 8.3.2 aceita Dart >=3.6. Ver MET-012.

---

## 2. O que existe (leitura do código)

| Área | Arquivo:linha | Observação |
|---|---|---|
| Fonte de previsão | `backend/internal/service/clima_service.go:103-110` | Chama `https://api.open-meteo.com/v1/forecast` (API pública) com variáveis horárias de temperatura, umidade, probabilidade e volume de chuva e vento, mais variáveis diárias, para 7 dias. Timeout de 10 s (`:94-96`). Não tem retry, circuit breaker nem interface para mock. |
| Cache | `clima_service.go:196-221`, `clima_handler.go:69-76` | Grava a previsão diária em `previsoes_tempo` numa goroutine, mas **nunca lê** esse cache. Cada request vai à Open-Meteo. `SalvarPrevisao` sempre retorna `nil`. |
| Alertas de clima | `clima_service.go:224-294` | Limiares fixos diários: Tmax >35/40, Tmin <10/5, vento >40/60 km/h, chuva >50/100 mm. Não usa dados horários, rajada, índice de temperatura e umidade (ITU/THI), idade do lote nem tipo de ventilação. Os alertas são calculados na hora e **não são persistidos nem enviados por push**. |
| Handler | `backend/internal/handler/clima_handler.go:45-120` | Rotas `GET /galpoes/:id/clima/previsao` e `/alertas` (`backend/cmd/server/main.go:315-316`). A autorização valida dono ou colaborador (`:131-167`). `/alertas` faz uma segunda chamada externa idêntica (`:109`). |
| Modelo | `backend/internal/model/previsao_tempo.go:11-29` | Uma linha por granja por dia (`Data date`). Não guarda hora, rajada nem tempo de execução do modelo. `Provedor` tem default `open-meteo`. |
| Agendador | `backend/internal/service/scheduler_service.go:48`, `:79-104` | Cron de hora em hora registrado, mas `tarefaPrevisaoTempo` é **stub** (`_ = ctx; _ = granjas`). |
| Coordenadas | `backend/internal/model/granja.go:18-19`, `galpao.go:17-23` | A granja e o galpão têm lat/lon `numeric(10,7)`. O galpão tem `OrientacaoGraus`, `ComprimentoM`, `LarguraM`, `TipoVentilacao` e `LadoCortinas`, o que basta para desenhar a planta do galpão no mapa e personalizar a recomendação ("vento de sul, lado da cortina sul"). |
| Flutter: clima | `flutter_app/lib/features/clima/presentation/providers/clima_provider.dart:64-102` | Busca a previsão e os alertas. Em qualquer erro que não seja de rede, usa `_buildFallbackPrevisao()` (`:137+`), que **simula** temperatura e chuva. |
| Flutter: tela | `flutter_app/lib/features/clima/presentation/screens/clima_screen.dart:222` (condição atual), `:409` (7 dias), `:520-640` (gráfico horário em `fl_chart`), `:685-690` (rodapé "Dados de Open-Meteo") | Não tem mapa, cache offline nem indicação de "dados de HH:MM". |
| Flutter: Google Maps | `flutter_app/lib/features/galpao/presentation/screens/mapa_galpoes_native.dart:44-59` (`GoogleMap`, `MapType.hybrid`, zoom 17) e `mapa_galpoes_web.dart:6-8` (lista de cards porque "GoogleMap não está disponível na web") | **Nenhum dos dois arquivos é importado.** `mapa_galpoes_screen.dart:102-103` usa sempre `_buildSchematicView`. Não há chave do Maps no AndroidManifest, no `ios/Runner` nem no `web/index.html`. |
| Parse de coordenadas | `flutter_app/lib/features/galpao/domain/entities/galpao_mapa.dart:87-88` | Usa `?? 0` quando falta lat/lon, o que poria o galpão em 0°,0° (Golfo da Guiné) num mapa real. |
| Dependências | `flutter_app/pubspec.yaml:42` (`google_maps_flutter: ^2.12.1`), `:20` (`dio`), `:32` (`drift`), `:36` (`fl_chart`) | Não tem `flutter_map` nem `latlong2`. |
| Infra | `docker/docker-compose.yml` | Postgres 15, MinIO e Mosquitto. **Não há Redis.** O cache de frames pode usar MinIO mais LRU em memória. |
| Push | `backend/internal/service/notificacao_service.go:64` (`EnviarPush`) | FCM já existe e pode receber o alerta de aproximação. |
| Alertas zootécnicos | `backend/internal/service/alerta_service.go:75-112` | Também são calculados na hora, por lote. Não há tabela de alertas nem deduplicação. |

---

## 3. Achados (formato do prompt)

| ID | Persona | Severidade | Local | Evidência | Impacto | Correção proposta | Esforço |
|---|---|---|---|---|---|---|---|
| MET-001 | 13-B | **Alta** | `flutter_app/lib/features/clima/presentation/providers/clima_provider.dart:80-86`, `:137+`; `clima_screen.dart:685-690` | Em erro que não é de rede, `previsao = _buildFallbackPrevisao()` gera temperatura simulada ("Simular variacao de temperatura") e a tela continua mostrando "Dados de Open-Meteo". | O produtor pode decidir o manejo (cortina, nebulização, aquecimento) com base em dados falsos rotulados como reais. | Remover o fallback simulado. Mostrar o último dado real em cache (Drift) com o aviso "dados de HH:MM", ou um estado de erro. | P |
| MET-002 | 13-B | **Alta** | `backend/internal/service/clima_service.go:104-105` | Usa `api.open-meteo.com` (gratuita). Os termos dizem que o plano gratuito é para "evaluation and prototyping" e que uso comercial exige plano pago (https://open-meteo.com/en/pricing). | Violação de licença num SaaS. Bloqueio a partir de 10 mil chamadas/dia sem cache. | Auto-hospedar o Open-Meteo (AGPL, Docker) alimentado pelo open-data (seção 5.3). Na transição, base URL configurável por variável de ambiente. | M |
| MET-003 | 13-B | Média | `clima_handler.go:62`, `:109`; `clima_service.go:196-221` | Cada GET faz chamada externa, `/alertas` repete a mesma chamada e o cache gravado nunca é lido. | Latência, custo e limite. Galpões da mesma granja buscam o mesmo ponto várias vezes. | Cache por célula de grade (lat/lon arredondados a 0,05°) com TTL de 30 a 60 min. Um único fetch serve previsão e alertas. Fetch pela granja, não pelo galpão. | P |
| MET-004 | 13-B | Alta | `backend/internal/service/scheduler_service.go:79-104` | `tarefaPrevisaoTempo` é stub. | Alertas climáticos nunca são gerados proativamente nem enviados. O requisito de alerta antecipado não existe. | Implementar o job: granjas com coordenadas, depois previsão, alertas persistidos e push. Somar o job de nowcast a cada 10 min (seção 5.6). | M |
| MET-005 | 13-B | Média | `clima_service.go:224-294` | Limiares diários fixos, sem dados horários, ITU/THI, rajada ou idade das aves. | Alerta tardio ou irrelevante. Onda de calor em pintinho de 3 dias e em frango de 40 dias recebe o mesmo alerta. | Regras horárias com ITU, rajada e chuva acumulada em 1 h e 3 h, parametrizadas por idade do lote e tipo de ventilação. Textos validados pelo Zootecnista e pelo Veterinário. | M |
| MET-006 | 13-B | Média | `clima_service.go:46-54`, `alerta_service.go:23` | Os alertas não têm tabela, deduplicação nem estado (enviado/lido/expirado). | Spam de push ou nenhum push. Sem histórico para auditoria. | Tabela `alertas_clima` com `dedup_key` única (seção 5.8). | M |
| MET-007 | 13-B | Média | `flutter_app/lib/features/galpao/presentation/screens/mapa_galpoes_native.dart:1-145`, `mapa_galpoes_web.dart`; `mapa_galpoes_screen.dart:102-103` | Os arquivos não são importados em lugar nenhum e não há chave do Google Maps configurada. | Dependência pesada (`google_maps_flutter`) sem uso, mais custo e chave de API se fosse ativada. | Substituir pelo `flutter_map` (OSS) e remover `google_maps_flutter` do pubspec depois da migração. | P |
| MET-008 | 13-B | Média | `flutter_app/lib/features/galpao/domain/entities/galpao_mapa.dart:87-88` | `latitude ?? 0`, `longitude ?? 0`. | Num mapa real, o galpão sem GPS apareceria no oceano. | Tornar o campo nulo (`double?`) e excluir o galpão do mapa com a nota "sem localização: cadastrar". | P |
| MET-009 | 13-B | Média | `backend/internal/model/previsao_tempo.go:11-29` | Uma linha por dia, sem hora, rajada, `run_time` nem fonte do modelo. | Não suporta linha do tempo horária, nowcast nem auditoria do alerta. | Novas tabelas (seção 5.8). Manter `previsoes_tempo` para compatibilidade. | M |
| MET-010 | 13-B | Alta (requisito ausente) | — | Não há mapa de tempo, camadas, linha do tempo nem alerta de aproximação. | Requisito da persona 13-B e da Onda 5.5 ausente. | Desenho das seções 5 e 7. | G |
| MET-011 | 13-B | Baixa | `clima_screen.dart:685-690` | Só diz "Dados de Open-Meteo". | As licenças CC BY 4.0 (Open-Meteo, ECMWF, DWD), ODbL (OSM) e o pedido de crédito da NASA/NOAA exigem atribuição correta. | Componente de atribuição dinâmica por camada ativa (seção 5.5). | P |
| MET-012 | 13-B | Média | `flutter_app/pubspec.yaml:7` (`sdk: ^3.11.3`); `pubspec.lock` (`dart: ">=3.11.3"`, `flutter: ">=3.38.4"`) | A máquina local tem Flutter 3.38.5 e Dart 3.10.4, então `pub get` falha. `flutter_map` 8.4.0 exige Flutter >=3.41.0 e Dart >=3.10. O 8.3.2 aceita Dart >=3.6. | Build quebrado no ambiente atual. A escolha de versão do `flutter_map` depende disso. | Decidir: subir o ambiente para Flutter 3.41+ (Dart 3.11), que o pubspec já exige, e usar `flutter_map` 8.4.x; ou baixar a restrição do pubspec e fixar `flutter_map: ~8.3.2`. Ver pergunta 5. | P |
| MET-013 | 13-B | Média | `clima_service.go:85-100` | `ClimaService` é struct concreto com `http.Client` interno e não tem interface. | Não dá para trocar a fonte (pública para auto-hospedada) nem testar com mock. | Interface `ProvedorPrevisao` e `ProvedorCamadas`, com URL base via config. | P |

---

## 4. Pesquisa de fontes (dados atuais, dezembro de 2026)

Legenda: ✅ confirmado na fonte citada; ⚠️ não confirmado ou parcialmente confirmado; ❌ não serve para a regra open source.

### 4.1 Tabela comparativa

| Fonte | Camadas | Cobertura Brasil | Atualização | Licença / uso comercial em SaaS | Custo / limites | Chave | Aberta? | Veredito |
|---|---|---|---|---|---|---|---|---|
| **NASA GIBS** (WMTS) | GOES-East: GeoColor, Band13 Clean IR, Air Mass, Dust, FireTemp, Red Visible 1 km ✅; IMERG Precipitation Rate (30 min v7 NRT) ✅ | GOES-East (GOES-19, operacional desde 2025) ✅ cobre todo o Brasil | Geoestacionário a cada 10 min, latência de ~40 min para GeoColor segundo a Worldview ⚠️ (o artigo é da era GOES-16). NRT em geral <3,5 h. IMERG Early tem latência de horas, então **não é tempo real** ⚠️ | A NASA apoia "full and open sharing". Pede crédito "imagery provided by services from NASA's GIBS". Uso comercial não está escrito na página ⚠️, mas a NASA Earth Science Data Policy é aberta e os dados GOES são da NOAA, governo dos EUA | Gratuito, sem limite publicado ⚠️ | Não | ✅ | **Recomendado** para nuvens, com proxy e cache no backend |
| **NOAA GOES-19** (S3 `noaa-goes19`, NODD) | ABI L2 RRQPE / Enterprise Rain Rate (chuva estimada, 2 km, 10 min) ✅; GLM (raios) ✅ (prefixo S3 não confirmado ⚠️); CMI (bandas) | Disco completo, inclui o Brasil ✅ | 10 min ✅ | Dados NODD "open to the public and can be used as desired", com atribuição pedida e sem sugerir endosso da NOAA ✅. O RRQPE antigo tem aviso de aposentadoria (set/2026) e o produto Enterprise o substitui ✅ | Gratuito. Saída de dados do S3 sem custo ao leitor ⚠️ | Não | ✅ | **Recomendado** para chuva observada e raios (render próprio) |
| **NOAA GFS** (S3 `noaa-gfs-bdp-pds`) | Vento U/V, temperatura, umidade, chuva, rajada, CAPE, 0,25° GRIB2 ✅ | Global ✅ | 4 rodadas/dia ✅ (saída horária até 120 h ⚠️ não confirmada na busca) | Aberto (NODD) ✅ | Gratuito | Não | ✅ | Fonte de base do Open-Meteo auto-hospedado ou para processamento direto |
| **ECMWF IFS open data / DWD ICON** | Campos de modelo | Global | 2 a 4 rodadas/dia | CC BY 4.0 ⚠️ (não verificado nesta rodada; o README do Open-Meteo cita os dois como dados abertos) | Gratuito | Não | ✅ | Via Open-Meteo auto-hospedado |
| **Open-Meteo** (API pública) | Previsão por ponto e multiponto. **Não tem tiles** ✅ | Global | Horária, por modelo | Dados CC BY 4.0 ✅, mas **o plano gratuito não permite uso comercial** ✅ | 10 mil/dia, 5 mil/h, 600/min. Planos pagos com preço não exibido na página ⚠️ | Não (grátis) | Código AGPL, dados CC BY | ❌ para produção (termos) |
| **Open-Meteo auto-hospedado** | O mesmo da API, em servidor nosso ✅ (Docker ou pacote Ubuntu) | Global (escolhemos modelos e variáveis) | Conforme sincronização com o open-data | Código AGPL-3.0, dados CC BY 4.0 com atribuição ✅. Usar sem modificar o servidor não obriga a abrir nosso código. Se for modificado, publicar as modificações (AGPL) | Custo de VM e disco. Requisito de hardware não publicado ⚠️ | Não | ✅ | **Recomendado** para vento, temperatura, umidade, chuva prevista e rajada |
| **RainViewer** | Radar passado (2 h), tiles ✅. **Nowcast descontinuado em 01/01/2026**, **satélite IR descontinuado em 01/01/2026**, **zoom máximo 7**, **só o esquema de cor Universal Blue**, 100 req/IP/min ✅ | Agrega radares disponíveis. Cobertura do Brasil não confirmada ⚠️ | ~10 min | Gratuito só para uso pessoal, educacional ou comunitário. Uso comercial "contact us", sem plano pago ✅. Atribuição obrigatória. Sem SLA | Grátis com limites | Não | ❌ (proprietário, não comercial) | **Não recomendado** |
| **LibreWXR** (OSS, "drop-in" da API RainViewer) | Radar de redes abertas (EUA, Canadá, Europa, Japão etc.), RRQPE global, nowcast experimental de 60 min, GLM ✅ | **Sem radar no Brasil.** Usa RRQPE por satélite mais modelos ✅ | 10 min | AGPL-3.0, auto-hospedável (Docker) ✅. O servidor público é CC BY 4.0 | VM própria | Não | ✅ | **Alternativa interessante** para acelerar a camada de chuva por satélite e nowcast (avaliar na fatia 3) |
| **CPTEC/INPE** (DSAT, satélite e radar) | GOES-19 processado (DSAT); coleção GOES19-L2-CMI no Brazil Data Cube (STAC) ✅; radares | Brasil ✅ | 10 min (satélite) | Aviso geral do site: **CC BY-ND 3.0** (sem derivações) ⚠️. Não há licença específica nem API documentada para tiles | Gratuito ⚠️ | ⚠️ | Parcial (ND impede recolorir e recortar) | Não recomendado para tiles. O STAC GOES-19 é uma opção a avaliar |
| **INMET** | Estações automáticas (horárias, 90 dias) ✅; página de radar com dados "Comando da Aeronáutica / DECEA" ✅ | Brasil ✅ | Horária | Divulgação gratuita ✅. Licença formal e token da API não confirmados ⚠️ | Gratuito ⚠️ | Token ⚠️ | Dados públicos | Útil para **observação de estação** (validar alerta). Não serve para camada de mapa |
| **REDEMET / DECEA** | Produtos de radar via API (documentação em `ajuda.decea.mil.br/base-de-conhecimento/api-redemet-produtos-radar/`, que respondeu 403) ⚠️ | Rede nacional de radares ⚠️ | ⚠️ | Termos de uso **não confirmados** ⚠️ | Gratuito com chave (relato de fórum) ⚠️ | Sim ⚠️ | Público, sem licença aberta explícita | **Conflito / a verificar**: única fonte de radar de solo nacional |
| **Cemaden** | Radares e nowcasting próprios. Plataforma com limite de 12 req/min para externos ⚠️ | Regiões monitoradas ⚠️ | ⚠️ | Não confirmado ⚠️ | ⚠️ | ⚠️ | ⚠️ | A verificar |
| **OpenWeatherMap** | Maps 1.0 (camadas atuais, 15 camadas no plano gratuito ⚠️), Maps 2.0 / History & Forecast no plano Developer (140 GBP/mês) ou acima ✅ | Global (modelo) | 10 min a 2 h conforme o plano ✅ | ODbL nos planos fixos ✅. Proprietário | Grátis: 60/min, 1M/mês. Pagos: 30 a 1.200 GBP/mês ✅ | Sim | ❌ | Não recomendado (proprietário, chave, custo) |
| **Windy** (Map Forecast / Point Forecast) | Mapa completo (Leaflet), modelos | Global | — | Proprietário. Trial "not intended for production" ✅ | ~990 EUR/ano cada; ECMWF +1.000 EUR/ano ⚠️ (agregadores terceiros) | Sim | ❌ | Não recomendado |
| **Tomorrow.io / MapTiler Weather / Mapbox** | Tiles de tempo, partículas de vento (Mapbox `raster-particle`, MapTiler Weather SDK) | Global | — | Proprietários, com chave e cobrança por uso. Preços não verificados nesta rodada ⚠️ | — | Sim | ❌ | Não recomendado. Além disso, os SDKs são web/GL e não se integram ao `flutter_map` |

### 4.2 Mapa base

| Opção | Licença / política | Veredito |
|---|---|---|
| **Tiles públicos do OSM** (`tile.openstreetmap.org`) | Política da OSMF: atribuição visível, User-Agent próprio com contato, Referer na web, cache mínimo de 7 dias, **proibido** pré-baixar ou modo offline. Uso pesado é bloqueado. Para serviços comerciais o acesso "may be withdrawn at any point", sem SLA ✅ | Só para desenvolvimento e piloto pequeno |
| **OpenFreeMap** | MIT, sem chave, uso comercial permitido, sem limite na instância pública. **Só vetor** (estilos MapLibre). Auto-hospedável, com downloads semanais em MBTiles/PMTiles. Atribuição "© OpenMapTiles Data from OpenStreetMap" ✅ | **Recomendado como fonte de dados**. Como o `flutter_map` 8 não tem plugin vetorial estável com web (o `vector_map_tiles` 8.0.0 é só para `flutter_map ^7` e não suporta web ✅), servimos **raster** gerado com **tileserver-gl** (OSS) a partir do MBTiles do Brasil |
| **Satélite de fundo** | EOX Sentinel-2 cloudless **2016: CC BY 4.0** (uso comercial OK); 2018+: CC BY-NC-SA (não comercial) ✅. Resolução de 10 m | Opcional. O galpão (~15 × 150 m) fica pouco visível em 10 m, então desenhamos a **planta do galpão** como polígono a partir de `ComprimentoM`, `LarguraM` e `OrientacaoGraus`. **Conflito**: imagem de alta resolução como a do Google exige fonte proprietária |

---

## 5. Desenho da solução

### 5.1 Biblioteca Flutter

| Critério | **flutter_map** (BSD-3) | google_maps_flutter (TileOverlay) | Outras (maplibre_gl, trackasia_gl) |
|---|---|---|---|
| OSS / sem chave | ✅ | ❌ SDK proprietário, chave e faturamento Google | MapLibre é OSS, mas o plugin Flutter é baseado em plataforma |
| Web | ✅ (Android, iOS, web, desktop) | TileOverlay na web: suporte inicial **sem opacidade, cache nem placeholder** (commit `google_maps_flutter_web`) ⚠️ | ⚠️ varia |
| Várias camadas raster com opacidade | ✅ `TileLayer` empilhável. Opacidade por `Opacity` ou `ColorFiltered` no widget ⚠️ (o parâmetro exato depende da versão) | Transparência no nativo, não na web | ✅ |
| Animação de frames | Trocar a URL com `{time}` ou manter N `TileLayer`/`OverlayImageLayer` pré-carregados e alternar a opacidade. Controle total em Dart | Recriar overlays, com flicker | Via estilo GL |
| Cache | ✅ embutido desde a 8.2 (não web, 1 GB soft, respeita HTTP). Na web o navegador faz o cache ✅ | Nativo | — |
| Partículas | `CustomPainter` como camada filha recebendo `MapCamera` ✅ | Overlay de widget sobre o mapa, com sincronia difícil | Plugins só para GL proprietário (`trackasia_wind`) |
| Compatibilidade | 8.4.0: Dart >=3.10, **Flutter >=3.41**. 8.3.2: Dart >=3.6 ✅ | — | — |

**Decisão: `flutter_map`** com `latlong2`. Versão `^8.4.0` se o ambiente subir para Flutter 3.41 (que o pubspec já exige) ou `~8.3.2` se ficar no 3.38.5. A tela de galpões (MET-007) migra junto e o `google_maps_flutter` sai.

**Partículas de vento.** Não existe pacote maduro para `flutter_map` (o `trackasia_wind` é para TrackAsia GL; `particle_fx` e `atmospheric_particles` são genéricos). Implementação própria:
- O backend entrega uma grade U/V da área da granja (por exemplo 400 × 400 km com 0,1° a 0,25°, cerca de 40×40 pontos) como JSON compacto quantizado em int8 (cerca de 3 a 6 KB gzip), ou como PNG com U em R e V em G (técnica do webgl-wind).
- `WindParticleLayer` (`StatefulWidget` com `Ticker`): de 600 a 2.000 partículas conforme o aparelho. Posição em lat/lon, velocidade por interpolação bilinear da grade, projeção pela `MapCamera`. Desenho com `canvas.drawRawPoints` ou `drawVertices` mais rastro (2 ou 3 frames anteriores com alfa decrescente; evitar `saveLayer` por frame). Cor pela velocidade, idade máxima de 60 a 100 frames, respawn aleatório.
- Em aparelho fraco (FPS < 40 por 2 s): reduzir as partículas pela metade, depois desligar o rastro, depois mostrar só setas estáticas (barbelas) a cada N pontos. Pausar quando a tela sai de foco. Na web funciona igual (CanvasKit/skwasm).

### 5.2 Camadas e fontes (MVP aberto)

| Camada | Fonte | Como chega ao app | Passado → agora → previsão |
|---|---|---|---|
| Nuvens (dia: cor real; noite: IR) | GIBS `GOES-East_ABI_GeoColor_v0_NRT` (EPSG:3857) e `GOES-East_ABI_Band13_Clean_Infrared_v0_NRT` | Proxy de tiles `/clima/tiles/goes-geocolor/{time}/{z}/{x}/{y}` com cache | Passado: últimas 2 a 3 h, a cada 10 ou 20 min. Sem previsão (opcional: cobertura de nuvens do modelo) |
| Chuva observada | NOAA GOES-19 Enterprise Rain Rate/RRQPE (NetCDF, 10 min) | Worker baixa, recorta a América do Sul, renderiza paleta mm/h em imagem PNG por região da granja (bbox) e guarda no MinIO | Passado: 2 h |
| Chuva nowcast (0 a 90 min) | Extrapolação por fluxo óptico dos frames RRQPE (pysteps, BSD-3, em worker Python) ou o nowcast do LibreWXR auto-hospedado | Imagens bbox `+10…+90 min` | Curto prazo |
| Chuva, vento, temperatura, umidade previstos (1 a 48 h) | Open-Meteo auto-hospedado (GFS 0,25°, ICON, ECMWF IFS open data) | Backend consulta multiponto da grade da granja e renderiza PNG bbox (temperatura, umidade, chuva) e grade U/V (vento) | Previsão horária |
| Raios | GOES-19 GLM (eventos e flashes) | Pontos GeoJSON das últimas 30 a 60 min ao redor da granja | Passado |
| Galpões e granja | Banco (`galpaos`) | Polígonos (planta orientada) e marcadores com status de IoT | — |
| Mapa base | tileserver-gl com OpenMapTiles/OpenFreeMap (Brasil) | `/tiles/base/{z}/{x}/{y}.png` | — |

**Por que imagem por bbox e não tiles para os campos de modelo:** uma granja precisa de uma área de cerca de 400 km. Uma imagem de 512×512 por frame (cerca de 40 a 80 KB) via `OverlayImageLayer` é bem mais barata que gerar uma pirâmide de tiles, e 24 a 48 frames horários cabem em 2 a 3 MB. Tiles ficam só para o satélite (GIBS), que já vem em pirâmide.

### 5.3 Backend Go: proxy, cache e workers

**Componentes novos:**
1. `internal/clima/provider`: interfaces `ProvedorPrevisao` (Open-Meteo, com URL base configurável) e `ProvedorCamadas` (GIBS, GOES, nowcast). Resolve MET-013.
2. `internal/clima/tileproxy`: proxy GIBS com `singleflight` (uma busca por tile mesmo com N clientes), LRU em memória de 200 a 500 MB e MinIO como nível 2. Tiles com `time` passado são **imutáveis** (`Cache-Control: public, max-age=86400, immutable`). Timeout de 5 s e circuit breaker; se a fonte cair, serve o último frame disponível.
3. `internal/clima/render`: colorização em Go puro (`image/png` e paletas fixas) de grades em PNG bbox. Reprojeção simples, porque lat/lon equirretangular para Web Mercator numa área de 400 km é aceitável com reamostragem por linha.
4. **Worker GOES** (decisão de implementação): ler NetCDF4/HDF5 em Go é frágil. Recomendação: um **sidecar Python** (xarray, netCDF4, pysteps, todos OSS) no compose, acionado a cada 10 min, que grava as grades recortadas (formato simples: binário float16 mais JSON de metadados, ou Cloud-Optimized GeoTIFF) no MinIO. O Go só lê e coloriza. Alternativa: rodar o LibreWXR (AGPL, Docker) e consumir a API compatível com RainViewer.
5. **Open-Meteo auto-hospedado** no compose (`open-meteo/open-meteo`), sincronizando só os modelos e variáveis necessários (GFS, ICON, IFS: `temperature_2m`, `relative_humidity_2m`, `precipitation`, `wind_u/v` ou `speed/direction_10m`, `wind_gusts_10m`, `cape`, `cloud_cover`). Na transição (dev e piloto), o mesmo cliente aponta para a API pública via variável de ambiente.
6. **tileserver-gl** no compose servindo o MBTiles do Brasil em raster.

**Endpoints** (todos autenticados por granja com a mesma regra de dono ou colaborador do `clima_handler.go:131-167`):

| Método e rota | Resposta | TTL / cache |
|---|---|---|
| `GET /granjas/:id/clima/mapa/manifest?camadas=nuvens,chuva,vento,temp,raios&qualidade=auto` | `{gerado_em, centro, bbox, camadas:[{id, tipo:"tiles"\|"imagem"\|"grade"\|"pontos", frames:[{t, kind:"obs"\|"nowcast"\|"prev", url}], legenda:{unidade, paradas:[…]}, atribuicao, dados_de}]}` | `max-age=60` mais ETag. A `url` de cada frame é assinada (HMAC, validade de 1 h) para ser cacheável sem header de auth |
| `GET /clima/tiles/:camada/:t/:z/:x/:y.png?sig=` | PNG (proxy GIBS) | Imutável para `t` passado |
| `GET /clima/frames/:granja/:camada/:t.png?sig=&res=512\|256` | PNG bbox | Imutável |
| `GET /clima/vento/:granja/:t.bin?sig=` | Grade U/V int8 mais cabeçalho (bbox, nx, ny, escala) | Imutável por `run_time` |
| `GET /clima/raios/:granja?desde=` | GeoJSON | 60 s |
| `GET /tiles/base/:z/:x/:y.png` | Proxy ou redirecionamento ao tileserver-gl | 7 dias |
| `GET /granjas/:id/clima/aproximacao` | Estado atual do alerta (abaixo) | 60 s |
| (existentes) `/galpoes/:id/clima/previsao` e `/alertas` | Passam a ler do cache por célula (MET-003) | 30 a 60 min |

**Chaves no servidor:** a stack aberta não exige chave. A REDEMET (se adotada) e qualquer fonte paga futura ficam só no backend (`CLIMA_REDEMET_KEY` etc.) e nunca aparecem no app.

**Jobs do agendador** (`scheduler_service.go`):
- A cada 10 min: GOES (chuva, raios) e depois nowcast e avaliação de aproximação.
- A cada hora: previsão por granja, frames de modelo e alertas por previsão.
- Diário: limpeza de frames com mais de 48 h no MinIO.

### 5.4 Telas e interações (Flutter)

- **Entrada:** nova aba "Mapa" na tela de Clima (`clima_screen.dart`) e atalho no card de alerta ("ver no mapa").
- **Mapa** (`flutter_map`): centralizado na granja, zoom inicial de cerca de 9 (raio de 50 km) com botão "ver granja" (zoom 16, polígonos dos galpões).
  - Círculos de 10, 30 e 50 km ao redor da granja (referência visual para o alerta "a 30 km").
  - Seta de movimento da célula de chuva quando houver alerta.
- **Seletor de camadas** (bottom sheet com chips grandes, pensado para luva e sol):
  - Nuvens, Chuva, Vento, Temperatura, Umidade, Raios.
  - No máximo uma camada raster principal mais vento mais raios ao mesmo tempo, para evitar poluição visual e consumo.
- **Linha do tempo** (barra inferior):
  - Botão play/pause.
  - Slider com marcas: passado (cinza), "Agora" (destaque), nowcast (tracejado), previsão.
  - Rótulo "Qua 14:20 (há 30 min)" e velocidade de 1x ou 2x.
  - Pré-carrega os frames antes de animar (`precacheImage` e tiles), com indicador "carregando 6/12".
- **Legenda** fixa por camada (paleta com unidade: mm/h, °C, %, km/h), em vírgula decimal pt-BR.
- **Atribuição** dinâmica no canto: "© OpenStreetMap · NASA GIBS · NOAA · Open-Meteo (CC BY 4.0)".
- **Toque no mapa:** popup com o valor do ponto no frame (temperatura, chuva, vento), lido da grade.
- **Modo internet ruim:**
  - Detecção por `connectivity_plus` e tempo de download do manifest.
  - Pede `qualidade=baixa` (imagens de 256 px, frames a cada 30 min, sem tiles de satélite em zoom alto, partículas desligadas) e nunca anima mais de 6 frames.
  - Guarda no Drift o último manifest e as últimas imagens de cada camada.
  - Offline: mostra o último frame em cache com faixa amarela "Dados de 14:20 (sem conexão)". **Nunca simula dado** (MET-001).
  - Aviso de consumo de dados na primeira abertura em rede móvel e opção "animar só no Wi-Fi".
- **Acessibilidade:** paletas seguras para daltonismo (chuva em azul-roxo, temperatura em escala divergente), alvos de 48 dp ou mais e alto contraste ao sol.
- **Beta:** selo "Beta" e chave por granja (exigência da Onda 5).

### 5.5 Consumo e desempenho (estimativas)

| Item | Qualidade normal | Qualidade baixa |
|---|---|---|
| Manifest | 3 a 8 KB | 3 a 8 KB |
| Chuva: 12 obs + 9 nowcast | 21 × 50 KB ≈ 1 MB | 8 × 15 KB ≈ 120 KB |
| Nuvens GIBS, 12 frames × cerca de 9 tiles visíveis | 12 × 9 × 25 KB ≈ 2,7 MB | 4 frames ≈ 0,9 MB |
| Temperatura, 24 frames | ≈ 1,2 MB | 8 × 15 KB ≈ 120 KB |
| Vento, 24 grades | ≈ 100 KB | 6 grades ≈ 25 KB |

Uma sessão típica de uma camada animada fica entre 1 e 3 MB (normal) ou entre 0,2 e 0,5 MB (baixa). Com o cache imutável, a segunda abertura baixa só os frames novos.

### 5.6 Lógica de alerta de aproximação

**Entradas:**
- Frames de chuva observada dos últimos 60 min (RRQPE ou radar, se a REDEMET for aprovada).
- Nowcast de 0 a 90 min.
- Previsão horária do Open-Meteo para o ponto da granja e uma vizinhança de 50 km (chuva, rajada, CAPE, temperatura, umidade).
- Raios do GLM.

**Algoritmo (job a cada 10 min, por granja ativa):**
1. **Detecção de células:** recortar 150 km ao redor da granja. Binarizar a chuva ≥ 5 mm/h (moderada) e ≥ 20 mm/h (forte). Rotular os componentes conectados (área ≥ 4 pixels de 2 km) e calcular centróide, área, intensidade p90 e número de raios em 10 km.
2. **Rastreamento:** associar cada célula ao frame anterior (sobreposição ou vizinho mais próximo). Vetor de movimento = média dos deslocamentos do centróide em 3 a 6 frames, ou campo de fluxo óptico do pysteps (mais robusto).
3. **ETA:** projetar a borda mais próxima da célula na direção do movimento e verificar se a trajetória passa a menos de R (por exemplo 5 km) da granja. `distância_km = distância(borda, granja)`, `ETA = distância / velocidade`.
4. **Disparo:**
   - **Chuva forte:** p90 ≥ 20 mm/h, ETA ≤ 90 min e trajetória intercepta.
   - **Tempestade com raios:** mais de N raios em 10 min na célula.
   - **Vendaval:** rajada prevista ≥ 60 km/h nas próximas 3 h, ou célula com raios e CAPE alto.
   - **Calor:** ITU/THI horário previsto acima do limiar por idade do lote nas próximas 6 a 24 h (exemplo: aves com mais de 21 dias e ITU ≥ 78, valor a validar pelo Zootecnista). Calor não "se aproxima" como chuva, então é alerta por previsão com antecedência.
   - **Frio** para pintinhos: Tmin prevista abaixo do limiar por idade.
5. **Confirmação cruzada (reduz falso positivo da estimativa por satélite):** exigir duas leituras consecutivas, ou previsão horária com chuva ≥ 2 mm/h no ponto em ±1 h.
6. **Texto:** "Frente de chuva forte a ~30 km a sudoeste, chegada estimada em ~1 h (14:50–15:20). Recomendação: …" A recomendação é personalizada por `LadoCortinas`, `TipoVentilacao` e idade do lote, e validada pelo Zootecnista e pelo Veterinário.
7. **Deduplicação:** `dedup_key = granja + tipo + janela de 3 h`. Atualizar o ETA no mesmo alerta, no máximo um push por hora por tipo, e marcar "encerrado" quando a célula dissipar ou passar.
8. **Integração:** persistir em `alertas_clima`, enviar por `NotificacaoService.EnviarPush` (`notificacao_service.go:64`) com `data:{tipo, granja_id, deep_link:"/clima/mapa?alerta=…"}`, opcionalmente pelo WhatsApp (template utility, persona 13-A) e listar junto com os alertas existentes.
9. **Métrica de acerto (Beta):** comparar o alerta com a chuva observada na estação INMET mais próxima ou com o IoT do galpão e exibir a taxa de acerto, como pede a Onda 5.

### 5.7 Comportamento quando a fonte falha

- GIBS fora: a camada mostra "imagem de satélite indisponível desde HH:MM" e o resto funciona.
- GOES atrasado (mais de 30 min): o alerta de aproximação fica suspenso e o app mostra "monitoramento de chuva atrasado". **Não inventar.**
- Open-Meteo próprio fora: usa a última rodada no cache (até 12 h), avisando a idade do dado.

### 5.8 Modelo de dados (novas migrations; nenhuma quebra de contrato)

```text
clima_frames            -- índice de frames gerados (metadados; binário no MinIO)
  id uuid pk, camada varchar(30), fonte varchar(30), tipo varchar(10) [obs|nowcast|prev],
  valid_time timestamptz, run_time timestamptz null, regiao_key varchar(40) (célula 1°x1° ou granja_id),
  bbox numeric[4], resolucao int, objeto_minio text, bytes int, criado_em timestamptz
  idx (camada, regiao_key, valid_time)

alertas_clima
  id uuid pk, granja_id uuid fk, galpao_id uuid null, tipo varchar(30)
  [chuva_forte|tempestade_raios|vendaval|calor|frio], severidade varchar(10),
  origem varchar(20) [nowcast|previsao], detectado_em, inicio_previsto, fim_previsto,
  distancia_km numeric, direcao_graus int, velocidade_kmh numeric, intensidade numeric,
  mensagem text, recomendacao text, status varchar(15) [ativo|atualizado|encerrado|expirado],
  dedup_key varchar(120) unique, push_enviado_em timestamptz null, payload jsonb, criado_em

granja_clima_config
  granja_id uuid pk fk, mapa_beta_ativo bool default false, raio_alerta_km int default 50,
  limiar_chuva_mmh numeric default 20, limiar_rajada_kmh numeric default 60,
  alertas_push bool default true, qualidade_padrao varchar(10) default 'auto'
```

- `previsoes_tempo` continua igual. Opcionalmente ganha `run_time` e `modelo` para auditoria.
- `galpao_mapa.dart`: lat/lon passam a ser nulos (MET-008).
- Drift no app: tabela `clima_cache` (chave = URL do frame ou manifest, bytes, `dados_de`) para o modo offline.

---

## 6. Conflitos para o usuário decidir

1. **Radar de chuva no Brasil sem fonte aberta confirmada.** As opções:
   - **(a) Recomendada para o MVP:** chuva estimada por satélite GOES-19 (aberta, Brasil inteiro, 10 min, 2 km). Menos precisa que radar para chuva fraca e células pequenas. Comunicar como "chuva estimada por satélite".
   - **(b)** Pedir chave da API REDEMET/DECEA. É dado público, mas termos, limites e permissão de redistribuição em app comercial não foram confirmados; a página de documentação respondeu 403.
   - **(c)** Formalizar parceria com o Cemaden ou o CPTEC. A licença do site do CPTEC é CC BY-ND, que impede derivar (recolorir e recortar).
   - **(d)** RainViewer: proprietário, não comercial, zoom máximo 7, sem nowcast desde 01/2026. **Não recomendado.**
2. **Imagem de satélite de alta resolução no fundo** (ver o galpão como no Google híbrido). Fontes abertas e comerciais chegam a 10 m (EOX 2016, CC BY 4.0). A proposta é desenhar a planta do galpão a partir do cadastro. Alta resolução exige fonte proprietária.
3. **Hospedar Open-Meteo, tileserver-gl e o worker Python.** Aumenta o custo de infra (VM com disco para os dados de modelo; requisito oficial não publicado). A alternativa paga, com plano comercial da Open-Meteo, viola a regra "auto-hospedado".

---

## 7. Plano em fatias

| # | Fatia | Conteúdo | Esforço | Depende de |
|---|---|---|---|---|
| 0 | Correções do clima atual | MET-001 (remover dado simulado, cache Drift com "dados de HH:MM"), MET-003 (cache por célula, um fetch), MET-013 (interface e URL base configurável), MET-008, MET-011 | P | — |
| 1 | Open-Meteo auto-hospedado | Container no compose, sincronização GFS/ICON/IFS das variáveis necessárias, troca da URL base (resolve MET-002), healthcheck | M | 0 |
| 2 | Mapa base e galpões em `flutter_map` | Decidir a versão do Flutter (MET-012). `flutter_map` e `latlong2`. tileserver-gl com MBTiles do Brasil (OSM público só em dev). Polígonos dos galpões e círculos de raio. Migra a tela de galpões e remove `google_maps_flutter` (MET-007). Web, Android e iOS | M | — |
| 3 | Nuvens GIBS e linha do tempo | Proxy de tiles com cache imutável e `singleflight`, manifest, slider, play/pause, pré-carga, legenda e atribuição | M | 2 |
| 4 | Campos de modelo: temperatura, umidade, chuva prevista e vento | Render bbox PNG em Go, grade U/V, `WindParticleLayer` com degradação automática | G | 1, 3 |
| 5 | Chuva observada por satélite, raios e nowcast | Worker Python (xarray e pysteps) ou LibreWXR. Frames no MinIO. GLM. Camadas obs e nowcast na linha do tempo | G | 3 |
| 6 | Alertas | Tabelas `alertas_clima` e `granja_clima_config`. Agendador real (MET-004). Regras horárias com ITU por idade (MET-005, MET-006). Aproximação com ETA. Push FCM. Textos validados por Zootecnista e Veterinário. Métrica de acerto versus INMET e IoT | G | 1, 5 |
| 7 | Modo internet ruim e polimento | Qualidade baixa, "animar só no Wi-Fi", offline com último frame, testes em aparelho fraco (Android Go, 2 GB) e na web, chave Beta por granja | M | 3 a 6 |
| 8 (opcional) | Radar REDEMET | Se a decisão 6.1(b) for aprovada e os termos permitirem | M | 5 |

**Ordem para valor rápido:** 0, então 2, então 3 (o mapa com nuvens animadas já é visível), então 1 e 4 (vento e temperatura), então 5 e 6 (chuva e alertas), então 7.

---

## 8. Riscos

| Risco | Prob. | Impacto | Mitigação |
|---|---|---|---|
| Licença: usar a Open-Meteo pública comercialmente (já ocorre) | Alta | Bloqueio do serviço | Fatia 1 prioritária |
| Licença: política dos tiles OSM para app comercial | Média | Bloqueio sem aviso | Tileserver próprio (fatia 2). OSM público só em dev |
| Licença AGPL (Open-Meteo, LibreWXR) | Baixa | Obrigação de publicar modificações do servidor | Usar as imagens sem modificar. Se modificar, publicar o fork |
| Atribuições obrigatórias (CC BY, ODbL, NASA, NOAA) | Média | Descumprimento | Componente de atribuição por camada |
| Estimativa por satélite gera falso positivo ou negativo de chuva | Alta | Confiança no alerta | Confirmação cruzada com previsão, rótulo "estimado", métrica de acerto visível, Beta |
| Latência de GIBS e GOES (40 min ou mais em alguns produtos) ⚠️ | Média | Alerta tardio | Usar o GOES direto do S3 para chuva. GIBS só para a visualização de nuvens |
| Infra própria (disco e CPU do Open-Meteo e do worker) | Média | Custo e manutenção | Sincronizar só a América do Sul e as variáveis necessárias. Medir no piloto |
| Desempenho das partículas em celular fraco | Média | Travamento e bateria | Contagem adaptativa, degradação para setas estáticas, pausa fora de foco |
| Consumo de dados em rede rural | Alta | Custo para o produtor, UX | Qualidade baixa automática, imagem bbox em vez de tiles, cache imutável, "só Wi-Fi" |
| Versão do Flutter divergente (MET-012) | Alta | Build quebrado | Decisão antes da fatia 2 |
| A fonte GOES muda de produto (RRQPE aposentado em 2026) | Média | Camada some | Abstração `ProvedorCamadas` e monitoramento de frame atrasado |
| Recomendação de manejo errada | Média | Dano às aves | Validação pelo Zootecnista e pelo Veterinário. O app sinaliza risco, não decide |

---

## 9. Perguntas que só o usuário pode responder

1. **Radar:** aceita "chuva estimada por satélite" no MVP? Quer que se peça a chave da REDEMET/DECEA ou se busque parceria com o Cemaden ou o CPTEC (seção 6.1)?
2. **Infra:** onde vão rodar Open-Meteo, tileserver-gl e o worker Python (mesma VM do backend ou VM dedicada)? Há limite de disco e CPU?
3. **Fundo do mapa:** a planta desenhada do galpão mais um satélite aberto de 10 m basta, ou a imagem de alta resolução é requisito (o que exigiria fonte proprietária)?
4. **Alertas:** qual raio e antecedência são desejados (padrão proposto: 50 km e até 90 min para chuva, 24 h para calor)? Push e WhatsApp, ou só push?
5. **Ambiente Flutter:** subir para Flutter 3.41+ (o pubspec já exige Dart 3.11) ou manter o 3.38.5 e ajustar o pubspec?
6. **Web:** o mapa animado precisa ter paridade total na web ou pode ser uma versão reduzida (sem partículas) no primeiro corte?

---

## 10. Fontes consultadas

- RainViewer API: https://www.rainviewer.com/api.html ; transição 2025-2026: https://rainviewer.com/api/transition-faq.html ; Weather Maps API: https://rainviewer.com/api/weather-maps-api.html
- LibreWXR: https://github.com/JoshuaKimsey/LibreWXR
- Open-Meteo, preços e termos: https://open-meteo.com/en/pricing ; código e auto-hospedagem: https://github.com/open-meteo/open-meteo
- OpenWeatherMap, preços: https://openweathermap.org/price
- NASA GIBS: https://nasa-gibs.github.io/gibs-api-docs/available-visualizations/ ; lista WMTS EPSG:3857 NRT: https://gibs.earthdata.nasa.gov/wmts/epsg3857/nrt/ ; política: https://www.earthdata.nasa.gov/engage/open-data-services-software/earthdata-developer-portal/gibs-api ; GeoColor na Worldview: https://earthdata.nasa.gov/news/feature-articles/nasa-worldview-adds-geocolor-imagery-from-joint-nasa-noaa-goes-east-goes-west ; GOES-19 operacional: https://cimss.ssec.wisc.edu/satellite-blog/archives/63985
- NOAA GOES-19 RRQPE/Enterprise Rain Rate: https://catalog.data.gov/dataset/noaa-goes-r-series-advanced-baseline-imager-abi-level-2-rainfall-rate-quantitative-precipi ; https://ospo.noaa.gov/products/atmosphere/err/ ; aposentadoria do GRR/QPE: https://www.nesdis.noaa.gov/news/retirement-of-goes-r-rainfall-ratequantitative-precipitation-estimation-grrqpe ; GLM GOES-19: https://www.nesdis.noaa.gov/news/noaa-releases-initial-imagery-the-goes-19-lightning-mapper
- NOAA GFS no AWS: https://registry.opendata.aws/noaa-gfs-bdp-pds ; https://docs.opendata.aws/noaa-gfs-pds/readme.html
- Windy, preços: https://api.windy.com/map-forecast/pricing ; https://apis.io/finops/windy/windy-finops/ (terceiro)
- OSM, política de tiles: https://operations.osmfoundation.org/policies/tiles/
- OpenFreeMap: https://openfreemap.org/
- EOX Sentinel-2 cloudless: https://eox.at/2023/10/sentinel-2-cloudless-2022/
- INMET radar: https://portal.inmet.gov.br/produtos/radar ; estações: https://portal.inmet.gov.br/servicos/esta%C3%A7%C3%B5es-autom%C3%A1ticas
- REDEMET/DECEA: https://community.windy.com/topic/18153/radar-data-source-brazil (fórum) ; https://ajuda.decea.mil.br/base-de-conhecimento/api-redemet-produtos-radar/ (403, não lida)
- CPTEC/INPE: https://data.inpe.br/bdc/stac/v1/collections/GOES19-L2-CMI-1 ; https://www.gov.br/pt-br/servicos/obter-dados-meteorologicos-espacializados-observacoes-e-estimativas
- Cemaden: https://plataforma-clima-ambiente-readthedocs.readthedocs.io/en/latest/cemaden_data.html
- flutter_map: https://pub.dev/packages/flutter_map ; versões: https://pub.dev/packages/flutter_map/versions ; pubspec: https://raw.githubusercontent.com/fleaflet/flutter_map/master/pubspec.yaml ; cache: https://docs.fleaflet.dev/layers/tile-layer/built-in-caching
- vector_map_tiles: https://pub.dev/packages/vector_map_tiles
- google_maps_flutter_web, tile overlays: https://flutter.googlesource.com/mirrors/packages/+/9e219221632e58b65f36bd9e45f0699e1eff12df
- Partículas: https://pub.dev/packages/trackasia_wind/score ; https://github.com/openearth/windgl ; https://docs.mapbox.com/mapbox-gl-js/example/raster-particle-layer.md

**Não confirmado nesta rodada:**
- Zoom máximo e latência exata das camadas GOES GeoColor no GIBS.
- Prefixo S3 do GLM GOES-19.
- Saída horária do GFS.
- Licença formal do ECMWF open data e do DWD ICON (citada pelo Open-Meteo).
- Termos da API REDEMET.
- Licença específica do DSAT/CPTEC.
- Token e termos da API do INMET.
- Preços de Tomorrow.io, MapTiler e Mapbox (fora do escopo pela regra open source).
- Requisitos de hardware do Open-Meteo auto-hospedado.
