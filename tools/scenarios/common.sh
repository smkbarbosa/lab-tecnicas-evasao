#!/usr/bin/env bash
# tools/scenarios/common.sh — pré-condições e utilitários dos cenários.
# É sourced por cada cenário (baseline, anti-spoofing, icmp-inspection, hardening).

set -uo pipefail

ROOT="${ROOT:-/workspace}"
source "$ROOT/tools/lib/guest.sh"

MACHINES=(attacker firewall target)

# Verifica que as três máquinas estão ativas; caso contrário, encerra com 3
# (código reservado para "pré-condição não atendida" — nunca vira PASS).
require_lab() {
    local running
    running="$("$ROOT/scripts/backend.sh" status 2>/dev/null | awk '{print $1}' | sort | tr '\n' ' ')"
    echo "máquinas ativas: ${running:-nenhuma}"
    for m in "${MACHINES[@]}"; do
        if ! grep -qw "$m" <<<"$running"; then
            echo "ERRO: máquina '$m' não está ativa. Rode 'make start' antes do cenário." >&2
            exit 3
        fi
    done
    for m in "${MACHINES[@]}"; do
        if ! gwait_boot "$m"; then
            echo "ERRO: shell da máquina '$m' não respondeu durante o boot." >&2
            exit 3
        fi
    done
}

# save <machine> <comando> <arquivo-relativo-ao-evidence-dir>
save() {
    local machine="$1" cmd="$2" outfile="$3"
    mkdir -p "$EVIDENCE_DIR"
    gexec "$machine" "$cmd" 20 >"$EVIDENCE_DIR/$outfile" 2>&1 || true
    echo "  evidência: $outfile"
}

# Reaplica a política inicial DENTRO do nó firewall (mesmo arquivo usado no
# boot da topologia). Torna o baseline determinístico mesmo quando o
# laboratório já recebeu hardening em uma execução anterior (por exemplo,
# `make baseline` isolado depois de `make hardening`).
reset_initial_policy() {
    local out rc
    out="$(gexec firewall "sh /hostlab/firewall.startup" 40 2>&1)"
    rc=$?
    printf '%s\n' "$out" >"$EVIDENCE_DIR/politica-inicial-reset.txt"
    if ((rc != 0)); then
        echo "AVISO: não foi possível reaplicar a política inicial (rc=$rc)." >&2
        echo "       Saída em politica-inicial-reset.txt" >&2
        return 1
    fi
    return 0
}

# Salva regras e contadores do firewall
save_firewall_rules() { # save_firewall_rules <sufixo>
    local suffix="$1"
    save firewall "iptables -S" "iptables-${suffix}.txt"
    save firewall "iptables -L -n -v --line-numbers" "iptables-contadores-${suffix}.txt"
    save firewall "iptables -t nat -S; iptables -t mangle -S" "iptables-tabelas-${suffix}.txt"
}

# Verifica disponibilidade de ferramentas essenciais nos guests
check_guest_tools() {
    local missing=0 tool
    for tool in ip ping iptables; do
        if ! gexec firewall "command -v $tool" 5 2>/dev/null | grep -q "/"; then
            echo "FERRAMENTA AUSENTE no guest: $tool"
            missing=1
        fi
    done
    # tcpdump é necessário para as capturas (pode estar ausente em fs minimal)
    if ! gexec firewall "command -v tcpdump" 5 2>/dev/null | grep -q "/"; then
        echo "FERRAMENTA AUSENTE no guest: tcpdump (capturas ficarão BLOCKED)"
    fi
    return $missing
}
