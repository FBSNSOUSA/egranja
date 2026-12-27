# Deploy do Granjex (Google Cloud ou qualquer servidor Ubuntu)

O Granjex roda inteiro em contêineres Docker num único servidor Ubuntu 24.04. Nada depende de serviço exclusivo do Google: para trocar de provedor, veja [Migrar para outro servidor](#migrar-para-outro-servidor).

## Arquitetura

| Endereço | Serviço |
|---|---|
| `https://granjex.com.br` | site de apresentação |
| `https://app.granjex.com.br` | app web, API (`/api/v1`) e WebSocket (`/ws`) |
| `https://midia.granjex.com.br` | fotos e áudios (MinIO, URLs assinadas) |
| `https://push.granjex.com.br` | notificações (ntfy) |

O Caddy recebe as portas 80 e 443 e emite os certificados HTTPS sozinho (Let's Encrypt). O banco, o MinIO, o MQTT e o backend ficam presos em `127.0.0.1` e só são acessíveis por túnel SSH.

Arquivos: `docker/docker-compose.prod.yml` (ajustes de produção sobre o compose de dev), `docker/caddy/Caddyfile`, `scripts/gcp/` e `scripts/servidor/`.

## Primeira publicação

Todos os comandos rodam no seu computador, na raiz do repositório (Git Bash).

### 1. Criar o servidor no Google Cloud

```sh
gcloud auth login
PROJETO=<id-do-projeto> sh scripts/gcp/criar-servidor.sh
```

Cria um IP fixo, libera 80 e 443 no firewall e sobe uma `e2-standard-2` (2 vCPU, 8 GB) com Ubuntu 24.04 em São Paulo, com disco de 50 GB e a chave `~/.ssh/id_ed25519_egranja_vps`. No fim mostra o IP.

### 2. Preparar o servidor

```sh
SERVIDOR=granjex@<ip> sh scripts/servidor/preparar.sh
```

Instala o Docker, o firewall (22, 80 e 443), 4 GB de swap, atualizações automáticas de segurança e o backup diário.

### 3. DNS

No registro.br, em DNS do domínio, crie registros `A` apontando para o IP: `granjex.com.br`, `www`, `app`, `midia` e `push`.

Sem domínio ainda, use o sslip.io, que não exige cadastro: com o IP `34.95.10.20`, o domínio fica `34-95-10-20.sslip.io` e o app fica em `https://app.34-95-10-20.sslip.io`.

### 4. Gerar o `.env` de produção

```sh
DOMINIO=granjex.com.br ACME_EMAIL=<seu-email> sh scripts/servidor/gerar-env.sh
```

Gera `~/.granjex/producao.env` com senhas novas e copia a chave do Gemini do `.env` local. **Guarde uma cópia segura desse arquivo:** sem ele não dá para restaurar os backups. Ele nunca vai para o Git.

Começa em `APP_ENV=staging`: sobe sem o Asaas e as faturas mostram a faixa "Ambiente de teste".

### 5. Publicar

```sh
SERVIDOR=granjex@<ip> sh scripts/servidor/deploy.sh
```

Envia o código do commit atual e o `.env`, compila e sobe. O primeiro build leva de 10 a 20 minutos. Só vai o que está commitado.

### 6. Criar o administrador

```sh
SERVIDOR=granjex@<ip> ADMIN_EMAIL=<email> sh scripts/servidor/criar-admin.sh
```

A senha (12 caracteres ou mais) é digitada no terminal e não aparece. O seed de desenvolvimento é recusado fora de `APP_ENV=development`, então nenhuma conta de teste existe em produção.

Depois, entre como admin em **Administração → Provedores de IA** e confira se o Gemini está ativo.

## Dia a dia

| Tarefa | Comando |
|---|---|
| Publicar nova versão | `SERVIDOR=granjex@<ip> sh scripts/servidor/deploy.sh` |
| Ver os serviços | `ssh -i ~/.ssh/id_ed25519_egranja_vps granjex@<ip> sudo granjex-compose ps` |
| Ver logs do backend | `... sudo granjex-compose logs -f --tail 200 backend` |
| Mudar uma configuração | edite `~/.granjex/producao.env` e rode o deploy |
| Console do MinIO | `ssh -L 19001:127.0.0.1:19001 ...` e abra `http://127.0.0.1:19001` |

## Ligar o que falta

- **Cobrança real:** no `producao.env`, preencha `ASAAS_API_KEY`, troque `ASAAS_API_URL` para `https://api.asaas.com/v3` e `APP_ENV=production`; no painel do Asaas, aponte o webhook para `https://app.<domínio>/api/v1/cobranca/webhooks/asaas` com o `ASAAS_WEBHOOK_TOKEN` do arquivo. Rode o deploy.
- **E-mail:** preencha `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASS` e `SMTP_FROM`. Sem isso, "esqueci minha senha" não envia e-mail.
- **Clima comercial:** a API pública da Open-Meteo é só para uso não comercial. Com clientes pagantes, assine e preencha `OPEN_METEO_API_KEY`.
- **IA de campo local:** `COMPOSE_PROFILES=inference` e `INFERENCE_URL=http://inference:8000`. Usa bastante memória; considere uma máquina de 16 GB.
- **Backup fora do servidor:** no servidor, rode `sudo rclone config` (Google Drive, Backblaze B2 ou outro) e acrescente `RCLONE_DESTINO=<remoto>:granjex-backups` ao `producao.env`.

## Backups

Todo dia às 03:30, `/opt/granjex/bin/backup.sh` grava em `/opt/granjex/backups` o banco (`banco-AAAAMMDD-HHMM.dump`) e as fotos (`midia-*.tar.gz`), com 14 dias de retenção. Log em `/var/log/granjex-backup.log`. Para rodar na hora: `sudo /opt/granjex/bin/backup.sh`.

### Restaurar um backup

No servidor, com o mesmo `.env` do servidor de origem:

```sh
sudo granjex-compose stop backend flutter-web caddy
sudo granjex-compose exec -T postgres pg_restore -U granjex -d granjex --clean --if-exists --no-owner < banco-AAAAMMDD-HHMM.dump
sudo docker run --rm -v egranja_minio_data:/dados -v "$PWD":/b alpine:3.20 sh -c 'rm -rf /dados/* && tar -xzf /b/midia-AAAAMMDD-HHMM.tar.gz -C /dados'
sudo granjex-compose up -d --wait
```

## Migrar para outro servidor

1. Crie o servidor novo (Ubuntu 24.04, com a sua chave SSH) e rode `preparar.sh` e `deploy.sh` com o **mesmo** `producao.env`.
2. Um dia antes, reduza o TTL do DNS para 5 minutos no registro.br.
3. Na hora da troca, no servidor antigo: `sudo granjex-compose stop backend flutter-web caddy` e `sudo /opt/granjex/bin/backup.sh`.
4. Copie os dois arquivos mais novos de `/opt/granjex/backups` para o servidor novo e siga [Restaurar um backup](#restaurar-um-backup).
5. Aponte o DNS para o IP novo. O Caddy emite os certificados sozinho em poucos minutos.
6. Confira o app e só então desligue o servidor antigo.

O app no celular continua funcionando: o endereço é o mesmo e o que for registrado sem internet durante a troca sincroniza depois.

## Custos no Google Cloud (referência)

`e2-standard-2` em São Paulo, disco de 50 GB e IP fixo: em torno de US$ 80 a 90 por mês, mais o tráfego de saída. Os créditos de teste (normalmente US$ 300 por 90 dias) cobrem os 3 primeiros meses. Antes de acabarem, ative a conta paga ou migre.
