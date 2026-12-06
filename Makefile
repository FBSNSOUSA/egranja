# =============================================================
# Granjex - Makefile da raiz  [OPS-013]
# Toda a logica fica em scripts/dev.sh (POSIX sh + Docker), entao funciona
# em Linux, macOS e Windows com Git Bash. Sem `make` instalado, rode
# `sh scripts/dev.sh <alvo>` com o mesmo nome de alvo.
#
# Variaveis uteis: PROFILES="ia-local clima-local"  MODEL=llama3.2:3b  CONFIRM=1
# =============================================================
SHELL := sh
DEV := sh scripts/dev.sh

.DEFAULT_GOAL := help
.PHONY: help up infra down reset logs ps config migrate seed-dev test e2e ollama-pull

help: ## lista os alvos
	@$(DEV) help

up: ## sobe tudo (build + healthchecks)
	@$(DEV) up

infra: ## sobe so postgres, minio, mosquitto e ntfy
	@$(DEV) infra

down: ## derruba os containers (mantem os volumes)
	@$(DEV) down

reset: ## derruba e apaga os volumes (exige CONFIRM=1)
	@$(DEV) reset

logs: ## acompanha os logs (SVC=backend para um servico)
	@$(DEV) logs $(SVC)

ps: ## estado dos servicos
	@$(DEV) ps

config: ## valida o docker compose
	@$(DEV) config

migrate: ## aplica as migrations (golang-migrate)
	@$(DEV) migrate

seed-dev: ## contas e dados de teste (so APP_ENV=development)
	@$(DEV) seed-dev

test: ## testes Go (Postgres descartavel) e Flutter
	@$(DEV) test

e2e: ## testes de uso humano (Playwright sobre o Flutter web E2E=true)
	@$(DEV) e2e

ollama-pull: ## baixa um modelo no Ollama local (MODEL=...)
	@$(DEV) ollama-pull
