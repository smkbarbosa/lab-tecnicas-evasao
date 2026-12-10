#!/usr/bin/env bats
# tests/unit/test_preflight.bats — scripts/preflight.sh

load ../test_helper

setup() {
    cd "$PROJECT_ROOT"
}

@test "preflight termina com sucesso no hospedeiro" {
    run bash scripts/preflight.sh
    [ "$status" -eq 0 ]
}

@test "preflight reporta kernel, arquitetura, distribuição e WSL" {
    run bash scripts/preflight.sh
    echo "$output" | grep -q "Kernel hospedeiro"
    echo "$output" | grep -q "Arquitetura"
    echo "$output" | grep -q "Distribuição"
    echo "$output" | grep -q "WSL"
}

@test "preflight em modo JSON produz JSON válido com campos obrigatórios" {
    skip_if_missing jq
    run bash scripts/preflight.sh --json
    [ "$status" -eq 0 ]
    echo "$output" | jq -e '.timestamp_utc and .host.kernel and .docker and .netkit and .tools' >/dev/null
}

@test "preflight --strict falha quando há dependências essenciais ausentes" {
    # Simula dependência ausente alterando o PATH
    run env PATH="/usr/bin:/bin" bash -c \
        'command -v tcpdump >/dev/null 2>&1 && exit 3; bash scripts/preflight.sh --strict'
    # exit 3 = pré-condição não atendida (tcpdump existe); 1 = faltou essencial
    if [ "$status" -eq 3 ]; then
        skip "todas as dependências presentes — não é possível exercitar o caminho de falha"
    fi
    [ "$status" -eq 1 ]
}
