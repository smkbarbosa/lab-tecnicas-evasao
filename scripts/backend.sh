#!/usr/bin/env bash
# scripts/backend.sh — despacha operações para o backend ativo (BACKEND=netkit|kathara).
#
# Uso: scripts/backend.sh {start|stop|status|console|exec|pcap_start|pcap_stop|info} [args...]

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export BACKEND="${BACKEND:-netkit}"
export LAB_DIR="${LAB_DIR:-$ROOT/lab}"
export EVIDENCE_ROOT="${EVIDENCE_ROOT:-$ROOT/evidence}"

# shellcheck source=../backends/common.sh
source "$ROOT/backends/common.sh"

action="${1:-}"
if [[ -z "$action" ]]; then
    echo "uso: $0 {start|stop|status|console|exec|pcap_start|pcap_stop|info} [args...]" >&2
    exit 2
fi
shift

case "$action" in
    start|stop|status|console|exec|pcap_start|pcap_stop|info)
        "backend::$action" "$@"
        ;;
    *)
        echo "ação desconhecida: $action" >&2
        exit 2
        ;;
esac
