#!/usr/bin/env bash
# tools/lib/guest.sh — utilitários compartilhados pelos cenários experimentais.
#
# Estes scripts rodam DENTRO do contêiner (não no hospedeiro) e executam
# comandos nas máquinas Netkit por meio da interface comum de backends.
#
# Responsabilidades:
#   - executar/consultar comandos nos guests com esperas condicionadas
#   - registrar linhas da matriz experimental (esperado × observado × status)
#   - nunca fabricar resultado: status é derivado da saída real observada

set -uo pipefail

ROOT="${ROOT:-/workspace}"
EVIDENCE_DIR="${EVIDENCE_DIR:-}"
RESULTS_CSV="${RESULTS_CSV:-}"

# ---------------------------------------------------------------------------
# Execução nos guests
# ---------------------------------------------------------------------------
gexec() { # gexec <machine> <comando> [timeout_seg]
    local machine="$1" cmd="$2" timeout="${3:-10}"
    NK_EXEC_TIMEOUT="$timeout" "$ROOT/scripts/backend.sh" exec "$machine" "$cmd"
}

gwait() { # gwait <machine> <comando> <regex> [tentativas]
    local machine="$1" cmd="$2" pattern="$3" tries="${4:-30}"
    local i
    for ((i = 1; i <= tries; i++)); do
        if gexec "$machine" "$cmd" 5 2>/dev/null | grep -qE "$pattern"; then
            return 0
        fi
        sleep 2
    done
    return 1
}

# Espera o boot da máquina (shell respondendo)
gwait_boot() { # gwait_boot <machine>
    local machine="$1"
    gwait "$machine" "echo READY-\$HOSTNAME" "READY-" "${2:-60}"
}

# HTTP GET com as ferramentas disponíveis no guest (fallback encadeado)
http_get() { # http_get <machine> <host> <porta>
    local machine="$1" host="$2" port="$3"
    local out=""
    out="$(gexec "$machine" "curl -s -m 5 http://${host}:${port}/ || wget -q -O- -T 5 http://${host}:${port}/ || true" 12 2>/dev/null)"
    if [[ -z "$out" ]]; then
        # Fallback: bash /dev/tcp
        out="$(gexec "$machine" "exec 3<>/dev/tcp/${host}/${port} && printf 'GET / HTTP/1.0\\r\\nHost: ${host}\\r\\n\\r\\n' >&3 && head -c 200 <&3 || true" 12 2>/dev/null)"
    fi
    printf '%s' "$out"
}

# Teste TCP: tenta conectar e devolve 0 se ABERTA, 1 se fechada/bloqueada.
#
# O `timeout` interno (binário do convidado) é essencial: contra uma política
# DROP não há RST, então o connect ficaria pendurado até o timeout do kernel.
# Agora que backend::exec devolve a saída real do comando (sem eco/scrollback),
# o marcador RESULT= é confiável.
tcp_probe() { # tcp_probe <machine> <host> <porta>
    local machine="$1" host="$2" port="$3" out
    out="$(gexec "$machine" \
        "timeout 4 bash -c 'exec 3<>/dev/tcp/${host}/${port}' 2>/dev/null; echo RESULT=\$?" \
        10 2>/dev/null)"
    grep -qx 'RESULT=0' <<<"$out"
}

# Teste de porta em escuta LOCAL na máquina (0 = escutando, 1 = não)
local_listen() { # local_listen <machine> <porta>
    local machine="$1" port="$2" out
    out="$(gexec "$machine" \
        "timeout 4 bash -c 'exec 3<>/dev/tcp/127.0.0.1/${port}' 2>/dev/null; echo RESULT=\$?" \
        10 2>/dev/null)"
    grep -qx 'RESULT=0' <<<"$out"
}

# ---------------------------------------------------------------------------
# Matriz experimental
# ---------------------------------------------------------------------------
init_results() { # init_results <arquivo.csv>
    RESULTS_CSV="$1"
    mkdir -p "$(dirname "$RESULTS_CSV")"
    if [[ ! -f "$RESULTS_CSV" ]]; then
        echo "scenario,id,test,expected,observed,status,evidence,justification,timestamp_utc" \
            > "$RESULTS_CSV"
    fi
}

# record <cenario> <id> <teste> <esperado> <observado> <status> <evidencia> <justificativa>
# status ∈ PASS | FAIL | SKIP | BLOCKED
record() {
    local scenario="$1" id="$2" test="$3" expected="$4" observed="$5"
    local status="$6" evidence="$7" justification="$8"
    local ts
    ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

    # CSV com aspas nos campos livres
    printf '%s,"%s","%s","%s","%s",%s,"%s","%s",%s\n' \
        "$scenario" "$id" "$test" "$expected" "$observed" "$status" \
        "$evidence" "$justification" "$ts" >> "$RESULTS_CSV"

    printf '  %-7s %-6s esperado=%-12s observado=%s\n' \
        "[$id]" "$status" "$expected" "$observed"
}

banner() {
    echo
    echo "----------------------------------------------------------------"
    echo " $*"
    echo "----------------------------------------------------------------"
}
