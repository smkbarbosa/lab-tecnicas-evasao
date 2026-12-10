#!/usr/bin/env bash
# guard-host.sh — impede a execução de scripts destinados às máquinas virtuais
# no ambiente hospedeiro (requisito de segurança do prompt, seção 12).
#
# Uso:
#   scripts/guard-host.sh --require-guest <script> [args...]
#   scripts/guard-host.sh --require-host          # para scripts do hospedeiro
#
# Critérios de detecção de MáQUINA NETKIT (guest):
#   - /etc/vhostconfigured (Netkit-JH <= 1.1.3)
#   - /etc/netkit/.vhostconfigured (Netkit-JH >= 2.0.0)
#   - "User-mode Linux" ou "UML" em /proc/version
#
# Critérios de detecção de HOSPEDEIRO:
#   - kernel com "microsoft"/"wsl" (ambiente WSL2 deste projeto)
#   - systemd-detect-virt reportando wsl/docker
#   - presença do socket do Docker daemon

set -euo pipefail

log() { printf '%s\n' "$*" >&2; }

is_netkit_guest() {
    [[ -e /etc/vhostconfigured ]] && return 0
    [[ -e /etc/netkit/.vhostconfigured ]] && return 0
    grep -qiE 'user-mode linux|\buml\b' /proc/version 2>/dev/null && return 0
    return 1
}

is_host_environment() {
    grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null && return 0
    if command -v systemd-detect-virt >/dev/null 2>&1; then
        local virt
        virt="$(systemd-detect-virt 2>/dev/null || true)"
        [[ "$virt" == "wsl" || "$virt" == "docker" || "$virt" == "container-other" ]] && return 0
    fi
    [[ -S /var/run/docker.sock ]] && return 0
    return 1
}

mode="${1:-}"
case "$mode" in
    --require-guest)
        shift
        target_script="${1:-}"
        if [[ -z "$target_script" ]]; then
            log "uso: $0 --require-guest <script> [args...]"
            exit 2
        fi
        shift
        if is_netkit_guest; then
            exec "$target_script" "$@"
        elif is_host_environment; then
            log "ERRO DE SEGURANÇA: '$target_script' destina-se a uma máquina Netkit."
            log "Detectado ambiente hospedeiro. Execução bloqueada."
            exit 100
        else
            log "AVISO: marcadores de guest ausentes e hospedeiro não identificado."
            log "Executando '$target_script' em ambiente indeterminado."
            exec "$target_script" "$@"
        fi
        ;;
    --require-host)
        if is_netkit_guest; then
            log "ERRO: este script só pode executar no hospedeiro, não dentro de uma máquina Netkit."
            exit 101
        fi
        exit 0
        ;;
    *)
        log "uso: $0 --require-guest <script> [args...] | $0 --require-host"
        exit 2
        ;;
esac
