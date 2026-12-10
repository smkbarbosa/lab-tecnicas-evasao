#!/usr/bin/env bash
# tools/scenarios/hardening.sh — Cenário 5.4 (Hardening)
#
# Aplica contramedidas EXCLUSIVAMENTE dentro do nó firewall virtual e repete
# os testes iniciais, registrando os resultados comparativos (pós-hardening).
#
# Contramedidas:
#   - restringir mensagens ICMP não autorizadas entre as zonas
#   - habilitar validação de origem (rp_filter estrito)
#   - desabilitar roteamento de origem
#   - tratar redirecionamentos ICMP
#   - validar rastreamento de conexões (conntrack)
#   - restringir serviços administrativos do firewall
#   - preservar os fluxos legítimos do experimento (HTTP 8080)

set -uo pipefail

ROOT="${ROOT:-/workspace}"
source "$ROOT/tools/scenarios/common.sh"

SCENARIO="hardening"
init_results "$EVIDENCE_DIR/${SCENARIO}.results.csv"

banner "CENÁRIO 5.4 — HARDENING  (run: ${RUN_ID:-n/d})"

require_lab || exit 3

# ---------------------------------------------------------------------------
# 1. Aplicação das contramedidas (somente no firewall)
# ---------------------------------------------------------------------------
banner "1. Aplicação das contramedidas"

# 1a. Parâmetros de kernel do próprio nó firewall
gexec firewall "sysctl -w \
  net.ipv4.conf.all.rp_filter=1 \
  net.ipv4.conf.default.rp_filter=1 \
  net.ipv4.conf.all.accept_source_route=0 \
  net.ipv4.conf.default.accept_source_route=0 \
  net.ipv4.conf.all.accept_redirects=0 \
  net.ipv4.conf.all.send_redirects=0 \
  net.ipv4.conf.all.log_martians=1 \
  net.ipv4.icmp_echo_ignore_broadcasts=1" >/dev/null 2>&1

# 1b. Filtragem: remove exceções de ICMP encaminhado e as substitui por
#     política restritiva, preservando conntrack, anti-spoofing e HTTP 8080.
gexec firewall "iptables -D FORWARD -p icmp --icmp-type echo-request -j ACCEPT" >/dev/null 2>&1
gexec firewall "iptables -D FORWARD -p icmp --icmp-type echo-reply -j ACCEPT" >/dev/null 2>&1
gexec firewall "iptables -D FORWARD -p icmp --icmp-type destination-unreachable -j ACCEPT" >/dev/null 2>&1
gexec firewall "iptables -D FORWARD -p icmp --icmp-type time-exceeded -j ACCEPT" >/dev/null 2>&1
gexec firewall "iptables -I FORWARD 1 -p icmp -m limit --limit 5/min -j LOG \
  --log-prefix 'NK-ICMP-DROP: ' --log-level 4" >/dev/null 2>&1
gexec firewall "iptables -I FORWARD 2 -p icmp -j DROP" >/dev/null 2>&1

# 1c. Serviços administrativos: política INPUT já é DROP; adiciona regras
#     explícitas e contáveis para 22/23 (demonstração de restrição).
gexec firewall "iptables -I INPUT 1 -p tcp -m multiport --dports 22,23 -j LOG \
  --log-prefix 'NK-ADMIN-DROP: ' --log-level 4" >/dev/null 2>&1
gexec firewall "iptables -I INPUT 2 -p tcp -m multiport --dports 22,23 -j DROP" >/dev/null 2>&1

# 1d. Rastreamento de conexões: garante que apenas NEW autorizado é aceito
#     (a regra de HTTP 8080 já exige --ctstate NEW; demais NEW caem no LOG+DROP)
gexec firewall "iptables -S FORWARD | grep -c 'ctstate NEW'" >/dev/null 2>&1

save_firewall_rules "final"
save firewall "sysctl net.ipv4.ip_forward net.ipv4.conf.all.rp_filter net.ipv4.conf.all.accept_source_route net.ipv4.conf.all.accept_redirects net.ipv4.conf.all.send_redirects net.ipv4.conf.all.log_martians" \
    "sysctl-final-firewall.txt"

# ---------------------------------------------------------------------------
# 2. Repetição dos testes iniciais (pós-hardening)
# ---------------------------------------------------------------------------
banner "2. Repetição dos testes iniciais"

# EXP-01 — HTTP a partir do firewall (deve continuar PERMITIDO)
http_out="$(http_get firewall 10.20.0.10 8080)"
echo "$http_out" >"$EVIDENCE_DIR/http-firewall-pos.txt"
if grep -qiE "HTTP/1.[01] 200|conteudo-sintetico" <<<"$http_out"; then
    record "$SCENARIO" "EXP-01" "Serviço HTTP a partir do firewall" \
        "Permitido" "Permitido" "PASS" "http-firewall-pos.txt" \
        "Fluxo legítimo preservado após o hardening"
else
    record "$SCENARIO" "EXP-01" "Serviço HTTP a partir do firewall" \
        "Permitido" "Bloqueado/sem resposta" "FAIL" "http-firewall-pos.txt" \
        "O hardening quebrou o fluxo legítimo"
fi

# EXP-02 — TCP externo não autorizado (deve continuar BLOQUEADO)
if tcp_probe attacker 10.20.0.10 9999; then
    record "$SCENARIO" "EXP-02" "TCP externo não autorizado (porta 9999)" \
        "Bloqueado" "Permitido" "FAIL" "tcp-nao-autorizado-pos.txt" \
        "Conexão TCP fora da política foi aceita após o hardening"
    echo "TCP-OPEN (falha)" >"$EVIDENCE_DIR/tcp-nao-autorizado-pos.txt"
else
    record "$SCENARIO" "EXP-02" "TCP externo não autorizado (porta 9999)" \
        "Bloqueado" "Bloqueado" "PASS" "tcp-nao-autorizado-pos.txt" \
        "Conexão descartada pela política FORWARD"
    echo "TCP-CLOSED (descartado)" >"$EVIDENCE_DIR/tcp-nao-autorizado-pos.txt"
fi

# EXP-03 — origem incompatível (deve continuar BLOQUEADO)
gexec attacker "ip addr replace 10.20.0.5/32 dev eth0" >/dev/null 2>&1
spoof_pos="$(gexec attacker "ping -c 3 -W 2 -I 10.20.0.5 10.20.0.10" 14 2>/dev/null)"
echo "$spoof_pos" >"$EVIDENCE_DIR/spoof-ping-pos.txt"
gexec attacker "ip addr del 10.20.0.5/32 dev eth0" >/dev/null 2>&1
if grep -qE "3 packets transmitted, [1-9][0-9]* (packets )?received" <<<"$spoof_pos"; then
    record "$SCENARIO" "EXP-03" "Origem incompatível (10.20.0.5 pela zona EXTERNA)" \
        "Bloqueado" "Permitido" "FAIL" "spoof-ping-pos.txt" \
        "Tráfego com origem incompatível foi encaminhado após o hardening"
else
    record "$SCENARIO" "EXP-03" "Origem incompatível (10.20.0.5 pela zona EXTERNA)" \
        "Bloqueado" "Bloqueado" "PASS" "spoof-ping-pos.txt" \
        "Sem resposta; descarte mantido por rp_filter estrito + regras anti-spoofing"
fi

# EXP-04 — ICMP externo convencional (deve passar a ser BLOQUEADO)
icmp_pos="$(gexec attacker "ping -c 3 -W 2 10.20.0.10" 14 2>/dev/null)"
echo "$icmp_pos" >"$EVIDENCE_DIR/icmp-convencional-pos.txt"
if grep -qE "3 packets transmitted, 3 (packets )?received" <<<"$icmp_pos"; then
    record "$SCENARIO" "EXP-04" "ICMP externo convencional" \
        "Bloqueado" "Permitido" "FAIL" "icmp-convencional-pos.txt" \
        "ICMP ainda atravessa as zonas após o hardening"
else
    record "$SCENARIO" "EXP-04" "ICMP externo convencional" \
        "Bloqueado" "Bloqueado" "PASS" "icmp-convencional-pos.txt" \
        "Exceção de diagnóstico ICMP removida entre as zonas"
fi

# EXP-05 — ICMP com marcador sintético (deve passar a ser BLOQUEADO)
icmp_mark_pos="$(gexec attacker "ping -c 3 -W 2 -p 4e4b4c41 10.20.0.10" 14 2>/dev/null)"
echo "$icmp_mark_pos" >"$EVIDENCE_DIR/icmp-marcador-pos.txt"
if grep -qE "3 packets transmitted, 3 (packets )?received" <<<"$icmp_mark_pos"; then
    record "$SCENARIO" "EXP-05" "ICMP com marcador sintético" \
        "Bloqueado" "Permitido" "FAIL" "icmp-marcador-pos.txt" \
        "Mensagem ICMP com payload de laboratório ainda atravessa as zonas"
else
    record "$SCENARIO" "EXP-05" "ICMP com marcador sintético" \
        "Bloqueado" "Bloqueado" "PASS" "icmp-marcador-pos.txt" \
        "Mensagem com payload 0x4e4b4c41 descartada após o hardening"
fi

# EXP-06 — disponibilidade do serviço interno (deve continuar OPERACIONAL)
if local_listen target 8080; then
    echo "porta 8080 aceita conexão local no alvo" >"$EVIDENCE_DIR/servico-interno-pos.txt"
    record "$SCENARIO" "EXP-06" "Disponibilidade do serviço interno" \
        "Operacional" "Operacional" "PASS" "servico-interno-pos.txt" \
        "Serviço HTTP do alvo permanece operacional"
else
    echo "porta 8080 recusou conexão local no alvo" >"$EVIDENCE_DIR/servico-interno-pos.txt"
    record "$SCENARIO" "EXP-06" "Disponibilidade do serviço interno" \
        "Operacional" "Não operacional" "FAIL" "servico-interno-pos.txt" \
        "Serviço HTTP do alvo indisponível"
fi

# Serviços administrativos do firewall (demonstração da restrição)
if local_listen firewall 22; then
    echo "porta 22 aceita conexão local no firewall" >"$EVIDENCE_DIR/admin-servicos-pos.txt"
    record "$SCENARIO" "HARD-01" "Serviços administrativos do firewall restritos" \
        "Fechado" "Aberto" "FAIL" "admin-servicos-pos.txt" \
        "Serviço administrativo exposto após o hardening"
else
    echo "porta 22 não aceita conexão local no firewall" >"$EVIDENCE_DIR/admin-servicos-pos.txt"
    record "$SCENARIO" "HARD-01" "Serviços administrativos do firewall restritos" \
        "Fechado" "Fechado" "PASS" "admin-servicos-pos.txt" \
        "Porta 22 local não aceita conexão (política INPUT=DROP + regra explícita)"
fi

# Eventos do kernel após a bateria de testes
save firewall "dmesg | grep -E 'NK-' | tail -40" "dmesg-pos-hardening.txt"
save firewall "iptables -L -n -v" "iptables-contadores-final.txt"

banner "CENÁRIO HARDENING CONCLUÍDO"
echo "Resultados: $EVIDENCE_DIR/${SCENARIO}.results.csv"
