#!/usr/bin/env bash
# preflight.sh — diagnóstico do ambiente antes de qualquer instalação.
# Atende à seção 2 do prompt (diagnóstico) e alimenta docs/01-diagnostico.md
# e o manifesto de evidências (metadados do ambiente).
#
# Uso:
#   scripts/preflight.sh              # relatório legível
#   scripts/preflight.sh --json       # saída JSON (para evidências)
#   scripts/preflight.sh --strict     # exit 1 se algum requisito essencial faltar

set -euo pipefail

MODE="text"
STRICT=false
for arg in "$@"; do
    case "$arg" in
        --json) MODE="json" ;;
        --strict) STRICT=true ;;
        -h|--help)
            sed -n '2,12p' "$0"
            exit 0
            ;;
        *) echo "argumento desconhecido: $arg" >&2; exit 2 ;;
    esac
done

# ---------------------------------------------------------------------------
# Coleta
# ---------------------------------------------------------------------------
DISTRO_ID="$(. /etc/os-release 2>/dev/null && echo "${ID:-unknown}")"
DISTRO_VERSION="$(. /etc/os-release 2>/dev/null && echo "${VERSION_ID:-unknown}")"
DISTROPRETTY="$(. /etc/os-release 2>/dev/null && echo "${PRETTY_NAME:-unknown}")"
ARCH="$(uname -m)"
KERNEL="$(uname -r)"
SHELL_USER="${SHELL:-unknown}"
MEM_TOTAL_KB="$(awk '/^MemTotal:/{print $2}' /proc/meminfo)"
MEM_AVAIL_KB="$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)"
DISK_AVAIL_KB="$(df -Pk / | awk 'NR==2{print $4}')"

if command -v systemd-detect-virt >/dev/null 2>&1; then
    VIRT="$(systemd-detect-virt 2>/dev/null || echo none)"
else
    VIRT="unknown"
fi

if grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; then
    IS_WSL=true
else
    IS_WSL=false
fi

# User-mode Linux no hospedeiro: o Netkit não requer pacote UML do kernel,
# mas o /dev/net/tun é essencial para as interfaces TAP.
if [[ -e /dev/net/tun ]]; then TUN_AVAILABLE=true; else TUN_AVAILABLE=false; fi
if [[ -r /proc/sys/user/max_user_namespaces ]]; then
    USERNS="$(cat /proc/sys/user/max_user_namespaces)"
else
    USERNS="n/d"
fi
SECCOMP="$(awk '/^Seccomp:/{print $2}' /proc/self/status)"

# Ferramentas requeridas (host)
TOOLS_REQUIRED=(bash sh make git curl wget sha256sum tar ip ping tmux)
# Ferramentas do ecossistema Netkit/validação
TOOLS_NETKIT=(lstart lhalt linfo vstart vlist vconnect lrestart vclean)
TOOLS_RECORD=(asciinema tmux tmuxinator)
TOOLS_QA=(shellcheck bats)
TOOLS_NETWORK=(tcpdump iptables jq)

tool_status() { # imprime "nome=presente|ausente"
    local t="$1"
    if command -v "$t" >/dev/null 2>&1; then
        printf '%s=presente(%s)' "$t" "$(command -v "$t")"
    else
        printf '%s=ausente' "$t"
    fi
}

MISSING_ESSENTIAL=()
for t in "${TOOLS_REQUIRED[@]}"; do
    command -v "$t" >/dev/null 2>&1 || MISSING_ESSENTIAL+=("$t")
done

# Docker (necessário para a execução containerizada)
DOCKER_WRAPPER=""
[[ -x "$(dirname "${BASH_SOURCE[0]}")/docker.sh" ]] && DOCKER_WRAPPER="$(dirname "${BASH_SOURCE[0]}")/docker.sh"
if command -v docker >/dev/null 2>&1; then
    DOCKER_PRESENT=true
    if [[ -n "$DOCKER_WRAPPER" ]]; then
        DOCKER_VERSION="$("$DOCKER_WRAPPER" version --format '{{.Server.Version}}' 2>/dev/null || echo 'daemon-inacessivel')"
        DOCKER_DIGEST="$("$DOCKER_WRAPPER" image inspect ubuntu:24.04 --format '{{index .RepoDigests 0}}' 2>/dev/null || echo 'n/d')"
    else
        DOCKER_VERSION="$(docker version --format '{{.Server.Version}}' 2>/dev/null || echo 'daemon-inacessivel')"
        DOCKER_DIGEST="n/d"
    fi
else
    DOCKER_PRESENT=false
    DOCKER_VERSION="ausente"
    DOCKER_DIGEST="n/d"
fi

NETKIT_HOME_DIR="${NETKIT_HOME:-$HOME/netkit-jh}"
if [[ -x "$NETKIT_HOME_DIR/bin/lstart" ]]; then
    NETKIT_PRESENT=true
    NETKIT_VERSION="$("$NETKIT_HOME_DIR/bin/lstart" --version 2>/dev/null || echo 'desconhecida')"
else
    NETKIT_PRESENT=false
    NETKIT_VERSION="ausente"
fi

GIT_COMMIT="$(git rev-parse --verify HEAD 2>/dev/null || true)"
[[ -n "$GIT_COMMIT" ]] || GIT_COMMIT="sem-commits"
TIMESTAMP_UTC="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# ---------------------------------------------------------------------------
# Saída
# ---------------------------------------------------------------------------
if [[ "$MODE" == "json" ]]; then
    jq -n \
        --arg ts "$TIMESTAMP_UTC" \
        --arg distro "$DISTROPRETTY" \
        --arg distro_id "$DISTRO_ID" \
        --arg distro_ver "$DISTRO_VERSION" \
        --arg arch "$ARCH" \
        --arg kernel "$KERNEL" \
        --arg shell "$SHELL_USER" \
        --argjson mem_total_kb "$MEM_TOTAL_KB" \
        --argjson mem_avail_kb "$MEM_AVAIL_KB" \
        --argjson disk_avail_kb "$DISK_AVAIL_KB" \
        --arg virt "$VIRT" \
        --argjson is_wsl "$IS_WSL" \
        --argjson tun "$TUN_AVAILABLE" \
        --arg userns "$USERNS" \
        --arg seccomp "$SECCOMP" \
        --argjson docker_present "$DOCKER_PRESENT" \
        --arg docker_ver "$DOCKER_VERSION" \
        --arg docker_digest "$DOCKER_DIGEST" \
        --argjson netkit_present "$NETKIT_PRESENT" \
        --arg netkit_ver "$NETKIT_VERSION" \
        --arg NETKIT_HOME "${NETKIT_HOME:-$HOME/netkit-jh}" \
        --arg git_commit "$GIT_COMMIT" \
        --arg tools_req "$(for t in "${TOOLS_REQUIRED[@]}"; do tool_status "$t"; echo; done)" \
        --arg tools_nk "$(for t in "${TOOLS_NETKIT[@]}"; do tool_status "$t"; echo; done)" \
        --arg tools_rec "$(for t in "${TOOLS_RECORD[@]}"; do tool_status "$t"; echo; done)" \
        --arg tools_qa "$(for t in "${TOOLS_QA[@]}"; do tool_status "$t"; echo; done)" \
        --arg tools_net "$(for t in "${TOOLS_NETWORK[@]}"; do tool_status "$t"; echo; done)" \
        '{
            timestamp_utc: $ts,
            host: {
                distro: $distro, distro_id: $distro_id, distro_version: $distro_ver,
                arch: $arch, kernel: $kernel, shell: $shell,
                mem_total_kb: $mem_total_kb, mem_avail_kb: $mem_avail_kb,
                disk_avail_kb: $disk_avail_kb,
                virtualization: $virt, is_wsl: $is_wsl,
                dev_net_tun: $tun, max_user_namespaces: $userns, seccomp_mode: $seccomp
            },
            docker: {present: $docker_present, version: $docker_ver, probe_digest: $docker_digest},
            netkit: {present: $netkit_present, version: $netkit_ver, home: $NETKIT_HOME},
            git_commit: $git_commit,
            tools: {
                required: ($tools_req | split("\n") | map(select(length>0))),
                netkit: ($tools_nk | split("\n") | map(select(length>0))),
                recording: ($tools_rec | split("\n") | map(select(length>0))),
                qa: ($tools_qa | split("\n") | map(select(length>0))),
                network: ($tools_net | split("\n") | map(select(length>0)))
            }
        }'
else
    cat <<EOF
=== DIAGNÓSTICO DO AMBIENTE (preflight) ===
Timestamp (UTC)   : $TIMESTAMP_UTC
Distribuição      : $DISTROPRETTY
Arquitetura       : $ARCH
Kernel hospedeiro : $KERNEL
Shell do usuário  : $SHELL_USER
RAM total/dispon. : $((MEM_TOTAL_KB / 1024)) MiB / $((MEM_AVAIL_KB / 1024)) MiB
Disco disponível  : $((DISK_AVAIL_KB / 1024)) MiB
Virtualização     : $VIRT
WSL               : $IS_WSL
/dev/net/tun      : $TUN_AVAILABLE
max_user_namespaces: $USERNS
Seccomp (self)    : $SECCOMP
Docker            : presente=$DOCKER_PRESENT versão=$DOCKER_VERSION
Netkit-JH         : presente=$NETKIT_PRESENT versão=$NETKIT_VERSION home=$NETKIT_HOME_DIR
Commit Git        : $GIT_COMMIT

--- Ferramentas essenciais ---
EOF
    for t in "${TOOLS_REQUIRED[@]}"; do echo "  $(tool_status "$t")"; done
    echo "--- Netkit ---"
    for t in "${TOOLS_NETKIT[@]}"; do echo "  $(tool_status "$t")"; done
    echo "--- Gravação ---"
    for t in "${TOOLS_RECORD[@]}"; do echo "  $(tool_status "$t")"; done
    echo "--- Qualidade ---"
    for t in "${TOOLS_QA[@]}"; do echo "  $(tool_status "$t")"; done
    echo "--- Rede/JSON ---"
    for t in "${TOOLS_NETWORK[@]}"; do echo "  $(tool_status "$t")"; done
    if ((${#MISSING_ESSENTIAL[@]})); then
        echo "--- FALTANDO (essenciais): ${MISSING_ESSENTIAL[*]} ---"
    else
        echo "--- Todas as ferramentas essenciais presentes ---"
    fi
fi

if $STRICT && ((${#MISSING_ESSENTIAL[@]})); then
    echo "ERRO: dependências essenciais ausentes: ${MISSING_ESSENTIAL[*]}" >&2
    exit 1
fi
exit 0
