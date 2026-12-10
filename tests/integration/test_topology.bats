#!/usr/bin/env bash
# tests/integration/test_topology.bats — testes de integração da topologia.
# Requer a imagem construída e o Netkit-JH disponível (make install).
# NÃO requer o lab ativo: os testes iniciam e encerram o que precisam.

load ../test_helper

setup() {
    command -v docker >/dev/null 2>&1 || skip "docker ausente"
    docker image inspect netkit-firewall-lab:1.0.0 >/dev/null 2>&1 \
        || skip "imagem não construída (make install)"
}

inx() { # executa um comando dentro do contêiner de execução
    docker compose -f "$PROJECT_ROOT/container/docker-compose.yml" \
        exec -T lab bash -lc "$*"
}

@test "os comandos Netkit-JH estão disponíveis no contêiner" {
    run inx '/opt/netkit-jh/bin/vstart --version'
    assert_success
    assert_output --partial "Netkit version:            1.1.3"
    assert_output --partial "Netkit kernel version:     5.10.4"
    assert_output --partial "Netkit filesystem version: 1.1.3"
}

@test "uml_switch (hub virtual) está presente" {
    run inx 'command -v uml_switch'
    assert_success
}

@test "a configuração headless usa tmux (sem xterm)" {
    run inx 'grep -E "USE_TMUX|VM_CON0|TMUX_OPEN_TERMS" ~/.netkit/netkit.conf'
    assert_success
    assert_output --partial "USE_TMUX=TRUE"
    assert_output --partial "VM_CON0=pty"
    assert_output --partial "TMUX_OPEN_TERMS=FALSE"
}

@test "nenhuma capability é concedida ao contêiner (cap_drop ALL)" {
    run docker inspect netkit-firewall-lab \
        --format '{{.HostConfig.Privileged}}|{{.HostConfig.CapAdd}}|{{.HostConfig.CapDrop}}|{{.HostConfig.SecurityOpt}}'
    assert_success
    assert_output --partial "false|[]|[ALL]"
    assert_output --partial "no-new-privileges:true"
}

@test "nenhuma porta é publicada no hospedeiro" {
    run docker inspect netkit-firewall-lab --format '{{.HostConfig.PortBindings}}'
    assert_success
    assert_output --partial "map[]"
}

@test "o usuário do contêiner não é root" {
    run inx 'id -u'
    assert_success
    refute_output --partial "0"
    run inx 'id -un'
    assert_output --partial "labuser"
}

@test "o seccomp está em modo filtro (2) dentro do contêiner" {
    run inx 'grep Seccomp /proc/self/status'
    assert_success
    assert_output --regexp "Seccomp:[[:space:]]+2"
}

@test "um hub virtual (uml_switch) pode ser criado e destruído" {
    socket="/home/labuser/.netkit/hubs/vhub_test_bats.cnct"
    run inx "rm -f '$socket'; uml_switch -hub -unix '$socket' </dev/null >/dev/null 2>&1 & sleep 1; test -S '$socket' && echo OK; pkill -f uml_switch; true"
    assert_success
    assert_output --partial "OK"
}
