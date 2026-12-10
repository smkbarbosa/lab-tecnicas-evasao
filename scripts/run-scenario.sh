#!/usr/bin/env bash
# scripts/run-scenario.sh — executa um cenário experimental DENTRO do contêiner,
# sob gravação Asciinema, e registra o código de saída real.
#
# Uso: scripts/run-scenario.sh <baseline|anti-spoofing|icmp-inspection|hardening> <run_id>

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

SCENARIO="${1:?uso: run-scenario.sh <cenario> <run_id>}"
RUN_ID="${2:?uso: run-scenario.sh <cenario> <run_id>}"

case "$SCENARIO" in
    baseline|anti-spoofing|icmp-inspection|hardening) ;;
    *) echo "cenário desconhecido: $SCENARIO" >&2; exit 2 ;;
esac

COMPOSE=(./scripts/docker.sh compose -f container/docker-compose.yml)
EVIDENCE_DIR="$ROOT/evidence/$RUN_ID"
mkdir -p "$EVIDENCE_DIR"

echo "==> Contêiner"
"${COMPOSE[@]}" up -d >/dev/null

# Todas as operações Netkit rodam DENTRO do contêiner (é lá que o Netkit-JH
# está instalado). O hospedeiro só orquestra Docker.
lab_exec() { "${COMPOSE[@]}" exec -T lab bash -lc "$*"; }

# ---------------------------------------------------------------------------
# Garante a topologia ativa (e mede o tempo de inicialização)
# ---------------------------------------------------------------------------
running="$(lab_exec ./scripts/backend.sh status 2>/dev/null | awk '{print $1}' | sort | tr '\n' ' ')"
need_start=0
for m in attacker firewall target; do
    grep -qw "$m" <<<"$running" || need_start=1
done

if ((need_start)); then
    echo "==> Inicializando topologia (Netkit vstart)"
    t0="$(date -u +%s)"
    lab_exec ./scripts/backend.sh start
    # Espera condicionada: as três máquinas respondem
    for m in attacker firewall target; do
        ok=0
        for _i in $(seq 1 60); do
            if lab_exec "./scripts/backend.sh exec $m 'echo READY'" 2>/dev/null | grep -q READY; then
                ok=1
                break
            fi
            sleep 2
        done
        if ((ok == 0)); then
            echo "ERRO: máquina '$m' não inicializou (timeout 120s)." >&2
            exit 3
        fi
    done
    t1="$(date -u +%s)"
    BOOT_SECONDS=$((t1 - t0))
    jq -n --argjson seconds "$BOOT_SECONDS" --arg start "$t0" --arg end "$t1" \
        '{boot_seconds: $seconds, start_epoch: $start, end_epoch: $end}' \
        >"$EVIDENCE_DIR/boot-timing.json"
    echo "    topologia pronta em ${BOOT_SECONDS}s"
fi

# ---------------------------------------------------------------------------
# Execução sob gravação Asciinema (dentro do contêiner)
# ---------------------------------------------------------------------------
echo "==> Cenário: $SCENARIO (gravação Asciinema)"
EXIT_FILE="$EVIDENCE_DIR/${SCENARIO}.exit"
rm -f "$EXIT_FILE"

set +e
"${COMPOSE[@]}" exec -T lab bash -lc "
    set -uo pipefail
    export RUN_ID='$RUN_ID'
    export EVIDENCE_DIR='/workspace/evidence/$RUN_ID'
    export ROOT='/workspace'
    mkdir -p \"\$EVIDENCE_DIR\"
    asciinema rec \
        --title 'netkit-firewall-lab: $SCENARIO ($RUN_ID)' \
        -c 'bash /workspace/tools/scenarios/$SCENARIO.sh; echo \$? > \$EVIDENCE_DIR/$SCENARIO.exit' \
        \"\$EVIDENCE_DIR/$SCENARIO.cast\"
    rc=\$?
    # Fallback: se o asciinema não gravar o arquivo de saída, registra o próprio
    # código de retorno do gravador.
    [ -f \"\$EVIDENCE_DIR/$SCENARIO.exit\" ] || echo \$rc > \"\$EVIDENCE_DIR/$SCENARIO.exit\"
"
rc=0
[[ -f "$EXIT_FILE" ]] && rc="$(cat "$EXIT_FILE")"
set -e

echo "==> Código de saída do cenário '$SCENARIO': $rc"
echo "$rc" >"$EVIDENCE_DIR/${SCENARIO}.rc"

if [[ "$rc" == "3" ]]; then
    echo "ERRO: pré-condição não atendida (topologia indisponível)." >&2
    exit 3
fi
exit "$rc"
