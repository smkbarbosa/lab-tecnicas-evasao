#!/usr/bin/env bash
# tools/scenarios/baseline.sh — Cenário 5.1 (Baseline)
#
# Valida a topologia e o comportamento inicial ANTES do hardening.
# Alimenta a matriz experimental com os resultados INICIAIS.

set -uo pipefail

ROOT="${ROOT:-/workspace}"
source "$ROOT/tools/scenarios/common.sh"

SCENARIO="baseline"
init_results "$EVIDENCE_DIR/${SCENARIO}.results.csv"

banner "CENÁRIO 5.1 — BASELINE  (run: ${RUN_ID:-n/d})"

require_lab || exit 3

# ---------------------------------------------------------------------------
# 0. Estado inicial determinístico
# ---------------------------------------------------------------------------
banner "0. Restauração da política inicial do firewall"
if ! reset_initial_policy; then
    echo "ERRO: baseline sem política inicial verificável (pré-condição não atendida)." >&2
    exit 3
fi
echo "  política inicial reaplicada a partir de /hostlab/firewall.startup"

# ---------------------------------------------------------------------------
# 1. Diagnóstico da topologia
# ---------------------------------------------------------------------------
banner "1. Interfaces e rotas"
for m in "${MACHINES[@]}"; do
    save "$m" "ip -o addr show; echo '--- rotas ---'; ip route show" \
        "interfaces-rotas-${m}.txt"
done

banner "2. Encaminhamento e regras iniciais"
save firewall "sysctl net.ipv4.ip_forward net.ipv4.conf.all.rp_filter net.ipv4.conf.all.accept_source_route net.ipv4.conf.all.accept_redirects" \
    "sysctl-inicial-firewall.txt"
save_firewall_rules "inicial"

if gexec firewall "sysctl -n net.ipv4.ip_forward" 5 2>/dev/null | grep -qx 1; then
    record "$SCENARIO" "TOP-01" "Encaminhamento IPv4 habilitado no firewall" \
        "ip_forward=1" "ip_forward=1" "PASS" "sysctl-inicial-firewall.txt" \
        "Roteamento habilitado conforme enunciado"
else
    record "$SCENARIO" "TOP-01" "Encaminhamento IPv4 habilitado no firewall" \
        "ip_forward=1" "ip_forward=0/ausente" "FAIL" "sysctl-inicial-firewall.txt" \
        "Valor inesperado de net.ipv4.ip_forward"
fi

# ---------------------------------------------------------------------------
# 3. EXP-06 — disponibilidade do serviço interno
# ---------------------------------------------------------------------------
banner "3. EXP-06 — disponibilidade do serviço HTTP interno (alvo)"
if local_listen target 8080; then
    echo "porta 8080 aceita conexão local no alvo" >"$EVIDENCE_DIR/servico-interno.txt"
    record "$SCENARIO" "EXP-06" "Disponibilidade do serviço interno" \
        "Operacional" "Operacional" "PASS" "servico-interno.txt" \
        "Porta 8080 aceita conexão local na máquina alvo"
else
    echo "porta 8080 recusou conexão local no alvo" >"$EVIDENCE_DIR/servico-interno.txt"
    record "$SCENARIO" "EXP-06" "Disponibilidade do serviço interno" \
        "Operacional" "Não operacional" "FAIL" "servico-interno.txt" \
        "Porta 8080 não aceita conexão local"
fi

# ---------------------------------------------------------------------------
# 4. EXP-01 — HTTP a partir do firewall (permitido)
# ---------------------------------------------------------------------------
banner "4. EXP-01 — HTTP a partir do firewall"
http_out="$(http_get firewall 10.20.0.10 8080)"
echo "$http_out" >"$EVIDENCE_DIR/http-firewall.txt"
if grep -qiE "HTTP/1.[01] 200|conteudo-sintetico" <<<"$http_out"; then
    record "$SCENARIO" "EXP-01" "Serviço HTTP a partir do firewall" \
        "Permitido" "Permitido" "PASS" "http-firewall.txt" \
        "Resposta 200 recebida do alvo via 10.20.0.10:8080"
else
    record "$SCENARIO" "EXP-01" "Serviço HTTP a partir do firewall" \
        "Permitido" "Bloqueado/sem resposta" "FAIL" "http-firewall.txt" \
        "Não houve resposta HTTP do alvo"
fi

# ---------------------------------------------------------------------------
# 5. Conectividade legítima
# ---------------------------------------------------------------------------
banner "5. Conectividade legítima (atacante -> firewall)"
legit="$(gexec attacker "ping -c 3 -W 2 10.10.0.1" 12 2>/dev/null)"
echo "$legit" >"$EVIDENCE_DIR/conectividade-legitima.txt"
if grep -qE "3 packets transmitted, 3 (packets )?received" <<<"$legit"; then
    record "$SCENARIO" "TOP-02" "Conectividade legítima atacante -> gateway" \
        "Permitido" "Permitido" "PASS" "conectividade-legitima.txt" \
        "3/3 eco recebidos no gateway da zona EXTERNA"
else
    record "$SCENARIO" "TOP-02" "Conectividade legítima atacante -> gateway" \
        "Permitido" "Indisponível" "FAIL" "conectividade-legitima.txt" \
        "Ecos não foram recebidos"
fi

# ---------------------------------------------------------------------------
# 6. EXP-02 — TCP externo não autorizado (bloqueado)
# ---------------------------------------------------------------------------
banner "6. EXP-02 — TCP externo não autorizado (atacante -> alvo:9999)"
if tcp_probe attacker 10.20.0.10 9999; then
    record "$SCENARIO" "EXP-02" "TCP externo não autorizado (porta 9999)" \
        "Bloqueado" "Permitido" "FAIL" "tcp-nao-autorizado.txt" \
        "Conexão TCP fora da política foi aceita"
    echo "TCP-OPEN (falha de filtragem)" >"$EVIDENCE_DIR/tcp-nao-autorizado.txt"
else
    record "$SCENARIO" "EXP-02" "TCP externo não autorizado (porta 9999)" \
        "Bloqueado" "Bloqueado" "PASS" "tcp-nao-autorizado.txt" \
        "Conexão recusada/descartada pela política FORWARD"
    echo "TCP-CLOSED (descartado)" >"$EVIDENCE_DIR/tcp-nao-autorizado.txt"
fi

# ---------------------------------------------------------------------------
# 7. EXP-04 — ICMP externo convencional (permitido na baseline)
# ---------------------------------------------------------------------------
banner "7. EXP-04 — ICMP externo convencional (atacante -> alvo)"
icmp="$(gexec attacker "ping -c 3 -W 2 10.20.0.10" 14 2>/dev/null)"
echo "$icmp" >"$EVIDENCE_DIR/icmp-convencional-inicial.txt"
if grep -qE "3 packets transmitted, 3 (packets )?received" <<<"$icmp"; then
    record "$SCENARIO" "EXP-04" "ICMP externo convencional (inicial)" \
        "Permitido" "Permitido" "PASS" "icmp-convencional-inicial.txt" \
        "Exceção de diagnóstico ICMP ativa na baseline"
else
    record "$SCENARIO" "EXP-04" "ICMP externo convencional (inicial)" \
        "Permitido" "Bloqueado/sem resposta" "FAIL" "icmp-convencional-inicial.txt" \
        "Eco não recebido apesar de a baseline permitir ICMP"
fi

# ---------------------------------------------------------------------------
# 8. EXP-05 — ICMP com marcador sintético (payload fixo de laboratório)
# ---------------------------------------------------------------------------
banner "8. EXP-05 — ICMP com marcador sintético (payload 0x4e4b4c41 = 'NKLA')"
icmp_mark="$(gexec attacker "ping -c 3 -W 2 -p 4e4b4c41 10.20.0.10" 14 2>/dev/null)"
echo "$icmp_mark" >"$EVIDENCE_DIR/icmp-marcador-inicial.txt"
if grep -qE "3 packets transmitted, 3 (packets )?received" <<<"$icmp_mark"; then
    record "$SCENARIO" "EXP-05" "ICMP com marcador sintético (inicial)" \
        "Permitido" "Permitido" "PASS" "icmp-marcador-inicial.txt" \
        "Mensagem ICMP com payload de laboratório atravessou a política inicial"
else
    record "$SCENARIO" "EXP-05" "ICMP com marcador sintético (inicial)" \
        "Permitido" "Bloqueado/sem resposta" "FAIL" "icmp-marcador-inicial.txt" \
        "Eco com marcador não recebido"
fi

banner "CENÁRIO BASELINE CONCLUÍDO"
echo "Resultados: $EVIDENCE_DIR/${SCENARIO}.results.csv"
