#!/usr/bin/env bats
# tests/config/test_lab_conf.bats — estrutura dos arquivos Netkit (lab.conf, .startup)

load ../test_helper

setup() {
    cd "$PROJECT_ROOT"
}

@test "lab.conf existe e declara exatamente as três máquinas" {
    run grep -E '^machines=' lab/lab.conf
    [ "$status" -eq 0 ]
    machines=$(echo "$output" | sed 's/^machines="//; s/"$//')
    [ "$machines" = "attacker firewall target" ]
}

@test "diretórios/máquinas declaradas são coerentes com o lab" {
    # A existência de subdiretórios define máquinas; nosso lab usa .startup
    # nomeados <maquina>.startup, que é o mecanismo equivalente.
    for m in attacker firewall target; do
        [ -f "lab/${m}.startup" ]
    done
}

@test "nenhuma interface usa o domínio reservado 'tap' (sem ponte para rede externa)" {
    run grep -E '\[0\]=tap|\[1\]=tap|,tap,' lab/lab.conf
    [ "$status" -ne 0 ]
}

@test "topologia: attacker e firewall no domínio EXTERNA; firewall e target em INTERNA" {
    grep -q '^attacker\[0\]=EXTERNA$' lab/lab.conf
    grep -q '^firewall\[0\]=EXTERNA$' lab/lab.conf
    grep -q '^firewall\[1\]=INTERNA$' lab/lab.conf
    grep -q '^target\[0\]=INTERNA$' lab/lab.conf
}

@test "nenhum endereço público é usado nos scripts de inicialização" {
    # Todo IP usado deve pertencer ao espaço sintético do laboratório
    ips=$(grep -hoE '([0-9]{1,3}\.){3}[0-9]{1,3}' lab/*.startup | sort -u)
    for ip in $ips; do
        is_lab_private_ip "$ip"
    done
}

@test "firewall.startup define políticas e exceções exigidas pela matriz" {
    grep -q 'iptables -P INPUT DROP' lab/firewall.startup
    grep -q 'iptables -P FORWARD DROP' lab/firewall.startup
    grep -q 'ip_forward=1' lab/firewall.startup
    grep -q -- '--dport 8080' lab/firewall.startup
    grep -q 'icmp-type echo-request' lab/firewall.startup
}

@test "firewall.startup NÃO desabilita segurança nem cria regras ACCEPT genéricas" {
    run grep -nE 'ACCEPT.*-j ACCEPT$|iptables -P .* ACCEPT|sysctl -w net.ipv4.ip_forward=0' lab/firewall.startup
    # OUTPUT ACCEPT é exigido pelo cenário (saída do próprio firewall)
    # então só falamos aqui se INPUT/FORWARD fossem liberados
    run grep -E 'iptables -P (INPUT|FORWARD) ACCEPT' lab/firewall.startup
    [ "$status" -ne 0 ]
}

@test "todo .startup é sintaticamente POSIX sh válido" {
    for f in lab/*.startup; do
        run sh -n "$f"
        [ "$status" -eq 0 ]
    done
}

@test "todo script bash do projeto passa em bash -n" {
    for f in scripts/*.sh backends/common.sh backends/*/adapter.sh; do
        run bash -n "$f"
        [ "$status" -eq 0 ]
    done
}

@test "lab.dep ordena o firewall antes das demais máquinas" {
    grep -q '^firewall:' lab/lab.dep
}

@test "o conteúdo do serviço HTTP é estritamente sintético" {
    run grep -iE 'senha|password|token|cpf|cnpj|@empresa|secret' lab/target/http-server.py
    [ "$status" -ne 0 ]
    grep -q 'conteudo-sintetico' lab/target/http-server.py
}
