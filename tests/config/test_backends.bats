#!/usr/bin/env bats
# tests/config/test_backends.bats — contrato de backends intercambiáveis

load ../test_helper

setup() {
    cd "$PROJECT_ROOT"
}

@test "backend netkit implementa todas as funções do contrato" {
    run bash -c 'source backends/common.sh && for fn in name start stop status console exec pcap_start pcap_stop info; do
        declare -F "backend::$fn" >/dev/null || { echo "falta backend::$fn"; exit 1; }; done'
    [ "$status" -eq 0 ]
}

@test "backend inexistente é rejeitado com erro claro" {
    run env BACKEND=inexistente bash -c 'source backends/common.sh'
    [ "$status" -ne 0 ]
    echo "$output" | grep -q "inexistente"
}

@test "backend kathara existe como alternativa (sem substituir o netkit silenciosamente)" {
    [ -f backends/kathara/adapter.sh ]
    run bash -c 'source backends/common.sh'
    [ "$status" -eq 0 ]
}

@test "backend padrão é netkit (primário)" {
    run bash -c 'unset BACKEND; source backends/common.sh && backend::name'
    [ "$status" -eq 0 ]
    [ "$output" = "netkit" ]
}

@test "topologia lab/ é única e compartilhada (não há cópia por backend)" {
    # Os backends não podem manter topologias divergentes
    run find backends -name 'lab.conf' -o -name '*.startup'
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}
