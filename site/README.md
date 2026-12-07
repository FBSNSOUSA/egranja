# Site do Granjex

Página de apresentação estática, sem build e sem framework, para carregar rápido com sinal fraco (cerca de 480 KB no total; fontes subconjunto em woff2 e prints em webp).

- `index.html`: a página, com o CSS embutido. Os botões "Criar conta" e "Entrar" apontam para `https://app.granjex.com.br`; em `localhost` apontam para `http://localhost:18000`.
- `termos/index.html`: Termo de Uso, gerado a partir de `GET /api/v1/termos/uso`. Regere quando a versão do termo mudar. O app abre esta página em `granjex.com.br/termos`.
- `img/`: prints reais de `docs/refatoracao/telas-granjex/` convertidos para webp.
- `marca/`: logotipos, selos de módulo e favicons copiados de `brand/`.
- `fontes/`: Barlow e Inter (SIL OFL 1.1), só com os caracteres latinos.

Local: `docker compose ... up -d site` publica em http://localhost:18001.
Produção: servir esta pasta no domínio raiz (`granjex.com.br`) e o app em `app.granjex.com.br`.

Regras de texto: módulos que ainda não existem aparecem só como "Lista de espera", sem dizer que estão em desenvolvimento nem prometer prazo. Os preços seguem os planos padrão da migration `001000_contas_cobranca` e precisam ser atualizados se o admin mudar os valores.
