#!/usr/bin/env bash
# backends/common.sh — interface de backends intercambiáveis.
#
# Qualquer backend (netkit, kathara) DEVE implementar as funções abaixo com a
# mesma semântica, para que topologia, cenários e critérios de avaliação
# permaneçam compartilhados entre eles (requisito arquitetural §2 do
# prompt_adicional.md).
#
# Uso:
#   BACKEND=netkit source backends/common.sh
#   backend::start
#
# Contrato:
#   backend::name                 -> imprime o nome do backend ativo
#   backend::start                -> inicializa a topologia completa
#   backend::stop [--force]       -> encerramento controlado (não apaga evidências)
#   backend::status               -> lista máquinas ativas (1 por linha: nome estado)
#   backend::console <machine>    -> anexa ao console (stdout/stdin do chamador)
#   backend::exec <machine> <cmd> -> executa no guest e imprime a saída (exit do guest)
#   backend::pcap_start <machine> <iface> <arquivo-absoluto-no-guest>
#   backend::pcap_stop <machine>
#   backend::info --json          -> metadados do backend para o manifesto
# Todas retornam 0 em sucesso, !=0 em falha, e NUNCA silenciam erros.

set -euo pipefail

: "${BACKEND:=netkit}"
: "${LAB_DIR:=$(cd "$(dirname "${BASH_SOURCE[0]}")/../lab" && pwd)}"
: "${EVIDENCE_ROOT:=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/evidence}"

BACKEND_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/${BACKEND}"

if [[ ! -f "$BACKEND_DIR/adapter.sh" ]]; then
    echo "ERRO: backend '${BACKEND}' inexistente (esperado $BACKEND_DIR/adapter.sh)" >&2
    return 1 2>/dev/null || exit 1
fi

# shellcheck source=/dev/null
source "$BACKEND_DIR/adapter.sh"

# Sanidade: todas as funções do contrato precisam existir
for fn in name start stop status console exec pcap_start pcap_stop info; do
    if ! declare -F "backend::$fn" >/dev/null; then
        echo "ERRO: backend '${BACKEND}' não implementa backend::$fn" >&2
        return 1 2>/dev/null || exit 1
    fi
done
