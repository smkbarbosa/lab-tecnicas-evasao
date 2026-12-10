#!/usr/bin/env bash
# scripts/console.sh — monta o layout de consoles das três máquinas na sessão
# tmux do contêiner (identificação clara de cada máquina).
#
# Uso: scripts/console.sh

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

COMPOSE=(./scripts/docker.sh compose -f container/docker-compose.yml)

"${COMPOSE[@]}" up -d >/dev/null

"${COMPOSE[@]}" exec -T lab bash -lc '
    set -euo pipefail
    # Sessão "lab" existe (criada pelo CMD do contêiner)
    tmux has-session -t lab 2>/dev/null || tmux new-session -d -s lab

    if tmux list-windows -t lab 2>/dev/null | grep -q "machines"; then
        tmux kill-window -t lab:machines
    fi
    tmux new-window -t lab -n machines
    tmux select-window -t lab:machines

    # Três painéis, um por máquina, cada um anexado ao console via vconnect
    tmux send-keys -t lab:machines "vconnect -m attacker" C-m
    tmux split-window -h -t lab:machines
    tmux send-keys -t lab:machines "vconnect -m firewall" C-m
    tmux split-window -v -t lab:machines
    tmux send-keys -t lab:machines "vconnect -m target" C-m
    tmux select-layout -t lab:machines tiled
    tmux select-window -t lab:machines

    echo "Janela \"machines\" criada com os consoles de attacker, firewall e target."
    echo "Use: make console  (para anexar)"
'
