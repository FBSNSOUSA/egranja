# ADR-0009: Mapa de tempo com fontes abertas

- **Status:** aceita
- **Data:** 2026-12-03
- **Origem:** D50, D44; diag-mapa-tempo

## Contexto

O produtor precisa ver chuva e calor chegando. Não há fonte aberta confirmada para radar de solo e raios no Brasil.

## Decisão

O mapa usa `flutter_map` (BSD) e mapa base OSM **servido pelo proxy do backend** (cache, upstream configurável; tileserver-gl na produção). Camadas: nuvens (NASA GIBS, GeoColor e infravermelho animados) e precipitação, temperatura, umidade e vento com partículas, a partir da grade do Open-Meteo (passado e previsão). Há linha do tempo, **alerta de aproximação** (chuva em 50 km e 90 min, calor em 24 h) e modo para internet ruim. O cliente do Open-Meteo tem URL configurável: a API pública só em desenvolvimento, instância auto-hospedada (perfil `clima-local`) na produção. **Raios e radar de solo ficaram fora do MVP.**

## Consequências

- Os tiles públicos de OSM e a API pública do Open-Meteo não servem para produção.
- Os limiares do alerta de aproximação estão a validar.
- O acesso aos tiles exige JWT e tem limite de taxa próprio.
