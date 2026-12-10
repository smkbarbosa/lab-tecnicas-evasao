# Makefile — netkit-firewall-lab
# Orquestração do laboratório containerizado (Netkit-JH como backend primário).
#
# Convenções:
#   - BACKEND=netkit|kathara  (compartilha lab/ e cenários)
#   - RUN_ID: identificador UTC único por execução de evidências
#   - Nenhum alvo apaga evidências coletadas anteriormente

SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

PROJECT_DIR := $(shell pwd)
COMPOSE     := ./scripts/docker.sh compose -f container/docker-compose.yml
EXEC        := $(COMPOSE) exec -T lab
DOCKER      := ./scripts/docker.sh
BACKEND     ?= netkit
RUN_ID      ?= $(shell date -u +%Y%m%dT%H%M%SZ)
export BACKEND RUN_ID

.PHONY: help preflight install install-native validate lint test start console \
        record baseline anti-spoofing icmp-inspection hardening \
        integration-test collect report verify stop demo versions-lock poc

help: ## Exibe esta ajuda
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) \
	  | awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2}'

preflight: ## Diagnóstico do ambiente hospedeiro (Fase 1)
	./scripts/preflight.sh

install: ## Constrói a imagem Docker (etapa de instalação do Netkit-JH)
	$(COMPOSE) build

install-native: ## [alternativa] Instala Netkit-JH nativamente no hospedeiro (requer sudo)
	./scripts/install.sh

validate: ## Valida comandos Netkit, gravação e ferramentas de QA
	./scripts/validate-environment.sh
	$(EXEC) ./scripts/validate-environment.sh

lint: ## Análise estática com ShellCheck
	shellcheck -x scripts/*.sh backends/common.sh backends/*/adapter.sh
	shellcheck -s sh lab/*.startup || true
	@echo "ShellCheck: OK"

test: ## Testes unitários e de configuração (Bats) — não requer o lab ativo
	bats tests/unit tests/config

start: ## Sobe o contêiner e inicializa a topologia Netkit
	$(COMPOSE) up -d
	$(EXEC) ./scripts/backend.sh start

console: ## Anexa ao console tmux (consoles das três máquinas)
	$(DOCKER) exec -it netkit-firewall-lab tmux attach -t lab

record: ## Inicia gravação Asciinema da sessão interativa (RUN_ID=$(RUN_ID))
	./scripts/record.sh interactive $(RUN_ID)

baseline: ## Cenário 5.1 — baseline
	./scripts/run-scenario.sh baseline $(RUN_ID)

anti-spoofing: ## Cenário 5.2 — filtragem anti-spoofing
	./scripts/run-scenario.sh anti-spoofing $(RUN_ID)

icmp-inspection: ## Cenário 5.3 — inspeção do protocolo ICMP
	./scripts/run-scenario.sh icmp-inspection $(RUN_ID)

hardening: ## Cenário 5.4 — hardening
	./scripts/run-scenario.sh hardening $(RUN_ID)

integration-test: ## Testes de integração (requer lab ativo)
	bats tests/integration

collect: ## Coleta evidências da execução RUN_ID=$(RUN_ID)
	./scripts/collect-evidence.sh $(RUN_ID)

report: ## Gera report.md e matriz experimental a partir das evidências
	./scripts/report.sh $(RUN_ID)

verify: ## Verifica integridade (SHA256SUMS) das evidências
	./scripts/verify-evidence.sh $(RUN_ID)

stop: ## Encerramento controlado (NÃO remove evidências)
	-$(EXEC) ./scripts/backend.sh stop
	$(COMPOSE) down --remove-orphans

demo: ## Execução experimental completa, preservando evidências mesmo em falha
	./scripts/demo.sh $(RUN_ID)

versions-lock: ## Registra versões/digests em container/versions.lock
	./scripts/versions-lock.sh

poc: ## Prova de conceito: Netkit-JH dentro do Docker (gate do projeto)
	./scripts/poc-netkit-docker.sh
