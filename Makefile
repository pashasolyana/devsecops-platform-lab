SHELL := /usr/bin/env bash

# Подхватываем .env для целей make (curl/echo и т.п.)
-include .env
export

COMPOSE := docker compose -f ops/compose/compose.yml --env-file .env

.PHONY: up down restart status logs-gitlab logs-vault urls health

up:
	$(COMPOSE) up -d

down:
	$(COMPOSE) down

restart:
	$(COMPOSE) down
	$(COMPOSE) up -d

status:
	$(COMPOSE) ps

logs-gitlab:
	$(COMPOSE) logs -f gitlab

logs-vault:
	$(COMPOSE) logs -f vault

urls:
	@echo "GitLab: http://localhost:$(GITLAB_HTTP_PORT)"
	@echo "Vault : http://localhost:$(VAULT_PORT)"

health:
	@echo "== GitLab HTTP =="
	@curl -fsS -I http://localhost:$(GITLAB_HTTP_PORT) | head -n 1 || true
	@echo "== Vault health =="
	@curl -fsS http://localhost:$(VAULT_PORT)/v1/sys/health || true
	@echo
