#!/usr/bin/env bats
# tests/unit/test_guard.bats — verificação de que scripts de VM não rodam no hospedeiro

load ../test_helper

setup() {
    cd "$PROJECT_ROOT"
}

@test "guard-host --require-host aceita no hospedeiro" {
    run bash scripts/guard-host.sh --require-host
    [ "$status" -eq 0 ]
}

@test "guard-host BLOQUEIA script de guest quando executado no hospedeiro" {
    run bash scripts/guard-host.sh --require-guest lab/attacker.startup
    [ "$status" -eq 100 ]
    echo "$output" | grep -q "Execução bloqueada"
}

@test "guard-host bloqueia firewall.startup no hospedeiro" {
    run bash scripts/guard-host.sh --require-guest lab/firewall.startup
    [ "$status" -eq 100 ]
}

@test "guard-host bloqueia target.startup no hospedeiro" {
    run bash scripts/guard-host.sh --require-guest lab/target.startup
    [ "$status" -eq 100 ]
}

@test "todo .startup contém a guarda anti-hospedeiro" {
    for f in lab/*.startup; do
        run grep -q "is_netkit_guest" "$f"
        [ "$status" -eq 0 ]
        run grep -q "ERRO.*hospedeiro" "$f"
        [ "$status" -eq 0 ]
    done
}

@test "guard-host sem argumentos retorna uso (exit 2)" {
    run bash scripts/guard-host.sh
    [ "$status" -eq 2 ]
}
