#!/usr/bin/env bash
# scripts/demo.sh — orquestra uma execução experimental completa (§9).
#
# Uso: scripts/demo.sh [run_id]
#
# GARANTIA: preserva as evidências mesmo quando algum teste falha, e o
# encerramento é controlado (nunca remove evidências coletadas).

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

RUN_ID="${1:-$(date -u +%Y%m%dT%H%M%SZ)}"
EV="$ROOT/evidence/$RUN_ID"
mkdir -p "$EV"

declare -a SUMMARY=()
FAILED=0

step() { # step <nome> <comando...>
    local name="$1"
    shift
    echo
    echo "=============================================================="
    echo "==> $name"
    echo "=============================================================="
    local rc=0
    "$@" || rc=$?
    if ((rc == 0)); then
        SUMMARY+=("$name|OK|0")
        echo "==> $name: OK"
    else
        SUMMARY+=("$name|FALHA|$rc")
        echo "==> $name: FALHA (exit=$rc)" >&2
        FAILED=1
    fi
    return 0
}

echo "############################################################"
echo "# demo — netkit-firewall-lab"
echo "# RUN_ID: $RUN_ID"
echo "# Início (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "############################################################"

# 0. Ambiente limpo: descarta contêiner/VM de sessões anteriores.
#    As evidências ficam no bind mount e NÃO são afetadas. Isso garante que o
#    baseline seja executado sobre a política inicial recém-instalada, e não
#    sobre um firewall que já recebeu hardening em uma sessão anterior.
step "ambiente limpo (descarta contêiner anterior)" \
    ./scripts/docker.sh compose -f container/docker-compose.yml down --remove-orphans

# 1. Diagnóstico
step "preflight (diagnóstico do ambiente)" \
    bash -c "./scripts/preflight.sh | tee '$EV/preflight.txt'"

# 2. Imagem disponível? (etapa de instalação)
if ! ./scripts/docker.sh image inspect netkit-firewall-lab:1.0.0 >/dev/null 2>&1; then
    step "instalação (build da imagem com Netkit-JH)" \
        ./scripts/docker.sh compose -f container/docker-compose.yml build
fi

# 2b. Contêiner de execução no ar
step "container (up)" \
    ./scripts/docker.sh compose -f container/docker-compose.yml up -d

# 3. Validação dos comandos (dentro do contêiner)
step "validate (comandos Netkit no contêiner)" \
    ./scripts/docker.sh compose -f container/docker-compose.yml exec -T lab \
        ./scripts/validate-environment.sh

# 4. Análise estática
step "lint (ShellCheck)" \
    bash -c "shellcheck -x scripts/*.sh backends/common.sh backends/*/adapter.sh"

# 5. Testes que não requerem o lab
step "test (Bats unit + config)" \
    bash -c "bats tests/unit tests/config | tee '$EV/tests-unit-config.txt'"

# 6. Cenários experimentais (cada um com sua gravação .cast)
for scenario in baseline anti-spoofing icmp-inspection hardening; do
    step "cenário: $scenario" ./scripts/run-scenario.sh "$scenario" "$RUN_ID"
done

# 7. Testes de integração (requer lab ativo)
step "integration-test (Bats)" \
    bash -c "bats tests/integration | tee '$EV/tests-integration.txt'"

# 8. Coleta, verificação e relatório (nesta ordem)
step "collect (evidências + manifesto + SHA256SUMS)" ./scripts/collect-evidence.sh "$RUN_ID"
step "verify (integridade SHA-256)" ./scripts/verify-evidence.sh "$RUN_ID"
step "report (relatório + matriz experimental)" ./scripts/report.sh "$RUN_ID"

# 9. Layout de consoles: por último, para não interferir na injeção de
#    comandos dos cenários/coleta (anexar consoles deixa os painéis do tmux
#    em modo interativo).
step "console (layout das três máquinas)" ./scripts/console.sh

# 10. Encerramento controlado (NÃO remove evidências)
step "stop (encerramento controlado)" \
    bash -c "./scripts/docker.sh compose -f container/docker-compose.yml exec -T lab ./scripts/backend.sh stop; ./scripts/docker.sh compose -f container/docker-compose.yml down --remove-orphans"

# ---------------------------------------------------------------------------
# Resumo
# ---------------------------------------------------------------------------
echo
echo "############################################################"
echo "# RESUMO DA EXECUÇÃO — $RUN_ID"
echo "############################################################"
for s in "${SUMMARY[@]}"; do
    IFS='|' read -r name status rc <<<"$s"
    printf '  %-8s %s%s\n' "$status" "$name" "$([[ "$status" == "FALHA" ]] && echo " (exit=$rc)")"
done
echo
echo "Evidências preservadas em: evidence/$RUN_ID"
echo "Relatório:                 evidence/$RUN_ID/report.md"
echo "Verificação de integridade: make verify RUN_ID=$RUN_ID"
echo "Fim (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"

if ((FAILED)); then
    echo
    echo "ATENÇÃO: houve falhas. Elas estão registradas nos resultados e NÃO"
    echo "foram ocultadas (ver results.csv e report.md)."
    exit 1
fi
exit 0
