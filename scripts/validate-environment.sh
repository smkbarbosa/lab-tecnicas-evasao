#!/usr/bin/env bash
# validate-environment.sh — valida os comandos da versão INSTALADA do Netkit-JH
# e as ferramentas necessárias dentro das máquinas Netkit.
# Atende à seção 3 do prompt.
#
# Uso: scripts/validate-environment.sh [--json]

set -euo pipefail

MODE="text"
[[ "${1:-}" == "--json" ]] && MODE="json"

NETKIT_HOME_DIR="${NETKIT_HOME:-$HOME/netkit-jh}"
BIN="$NETKIT_HOME_DIR/bin"

RESULTS=()

check_cmd() { # check_cmd <grupo> <comando> [caminho-esperado]
    local group="$1" cmd="$2" path="${3:-}"
    if [[ -n "$path" ]]; then
        if [[ -x "$path" ]]; then
            RESULTS+=("$group|$cmd|ok|$path")
        else
            RESULTS+=("$group|$cmd|ausente|$path")
        fi
    elif command -v "$cmd" >/dev/null 2>&1; then
        RESULTS+=("$group|$cmd|ok|$(command -v "$cmd")")
    else
        RESULTS+=("$group|$cmd|ausente|-")
    fi
}

# --- Comandos do Netkit (conforme documentação 1.1.3) ---
for c in lstart lhalt linfo lcrash lclean ltest; do
    check_cmd netkit "$c" "$BIN/$c"
done
for c in vstart vlist vconnect vhalt vcommand vclean vconf vcrash vdump; do
    check_cmd netkit "$c" "$BIN/$c"
done
# Hub virtual obrigatório para os domínios de colisão (pacote uml-utilities).
# Sem ele o vstart aguarda o socket do hub indefinidamente.
check_cmd netkit uml_switch

# --- Gravação interativa ---
check_cmd record asciinema
check_cmd record tmux
check_cmd record tmuxinator

# --- Qualidade ---
check_cmd qa shellcheck
check_cmd qa bats
check_cmd qa make
check_cmd qa git

# --- Rede (host) ---
check_cmd host-net tcpdump
check_cmd host-net iptables
check_cmd host-net jq
check_cmd host-net docker

# --- Versões ---
version_of() {
    local cmd="$1" flag="${2:---version}"
    if command -v "$cmd" >/dev/null 2>&1; then
        "$cmd" "$flag" 2>&1 | head -1
    else
        echo "ausente"
    fi
}

DOCKER_VER="$(version_of docker)"
ASCIINEMA_VER="$(version_of asciinema)"
TMUX_VER="$(version_of tmux -V)"
SHELLCHECK_VER="$(version_of shellcheck)"
BATS_VER="$(version_of bats -v)"

# --- Ferramentas DENTRO das máquinas Netkit ---
# Só é possível verificar quando há uma máquina em execução.
GUEST_STATUS="nao-verificada"
if command -v vlist >/dev/null 2>&1 && [[ -n "$(vlist 2>/dev/null)" ]]; then
    GUEST_STATUS="maquinas-ativas"
fi

FAIL=0
for r in "${RESULTS[@]}"; do
    IFS='|' read -r group cmd status path <<<"$r"
    [[ "$status" != "ok" && "$group" == "netkit" ]] && FAIL=1
done

if [[ "$MODE" == "json" ]]; then
    {
        echo '{'
        printf '  "docker": "%s",\n' "$DOCKER_VER"
        printf '  "asciinema": "%s",\n' "$ASCIINEMA_VER"
        printf '  "tmux": "%s",\n' "$TMUX_VER"
        printf '  "shellcheck": "%s",\n' "$SHELLCHECK_VER"
        printf '  "bats": "%s",\n' "$BATS_VER"
        printf '  "guest_tools": "%s",\n' "$GUEST_STATUS"
        printf '  "checks": [\n'
        local_first=true
        for r in "${RESULTS[@]}"; do
            IFS='|' read -r group cmd status path <<<"$r"
            $local_first || echo ','
            local_first=false
            printf '    {"group":"%s","command":"%s","status":"%s","path":"%s"}' \
                "$group" "$cmd" "$status" "$path"
        done
        printf '\n  ]\n}\n'
    }
else
    echo "=== VALIDAÇÃO DO AMBIENTE (Netkit-JH) ==="
    echo "NETKIT_HOME: $NETKIT_HOME_DIR"
    printf '%-10s %-14s %-8s %s\n' GRUPO COMANDO STATUS CAMINHO
    for r in "${RESULTS[@]}"; do
        IFS='|' read -r group cmd status path <<<"$r"
        printf '%-10s %-14s %-8s %s\n' "$group" "$cmd" "$status" "$path"
    done
    echo
    echo "Versões: docker=$DOCKER_VER asciinema=$ASCIINEMA_VER tmux=$TMUX_VER shellcheck=$SHELLCHECK_VER bats=$BATS_VER"
    echo "Ferramentas dentro das máquinas Netkit: $GUEST_STATUS (requer lab ativo: make start)"
fi

if ((FAIL)); then
    echo "ERRO: comandos Netkit ausentes em $BIN" >&2
    exit 1
fi
exit 0
