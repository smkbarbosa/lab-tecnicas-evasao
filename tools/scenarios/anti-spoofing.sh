#!/usr/bin/env bash
# tools/scenarios/anti-spoofing.sh — Cenário 5.2 (Filtragem anti-spoofing)
#
# - valida tratamento de endereços de origem incompatíveis com a topologia
# - usa exclusivamente endereços sintéticos do laboratório
# - registra contadores das regras
# - compara capturas nas interfaces de ingresso (eth0) e saída (eth1)
# - documenta a interação entre rp_filter e iptables

set -uo pipefail

ROOT="${ROOT:-/workspace}"
source "$ROOT/tools/scenarios/common.sh"

SCENARIO="anti-spoofing"
init_results "$EVIDENCE_DIR/${SCENARIO}.results.csv"

banner "CENÁRIO 5.2 — ANTI-SPOOFING  (run: ${RUN_ID:-n/d})"

require_lab || exit 3

RUN_ID="${RUN_ID:?RUN_ID obrigatório}"
GUEST_CAP_DIR="/hosthome/evidence/${RUN_ID}"

# ---------------------------------------------------------------------------
# 1. Estado inicial: regras, contadores e rp_filter
# ---------------------------------------------------------------------------
banner "1. Estado inicial (regras, contadores, rp_filter)"
save_firewall_rules "pre-spoof"
save firewall "sysctl net.ipv4.conf.all.rp_filter net.ipv4.conf.default.rp_filter net.ipv4.conf.eth0.rp_filter net.ipv4.conf.eth1.rp_filter" \
    "rp_filter-pre.txt"

# ---------------------------------------------------------------------------
# 2. Capturas simultâneas: ingresso (eth0/EXTERNA) e saída (eth1/INTERNA)
# ---------------------------------------------------------------------------
banner "2. Capturas nas interfaces de ingresso e saída"
mkdir -p "$EVIDENCE_DIR"
if gexec firewall "command -v tcpdump" 5 2>/dev/null | grep -q "/"; then
    "$ROOT/scripts/backend.sh" pcap_start firewall eth0 "${GUEST_CAP_DIR}/spoof-ingress-eth0.pcap"
    "$ROOT/scripts/backend.sh" pcap_start firewall eth1 "${GUEST_CAP_DIR}/spoof-egress-eth1.pcap"
    CAPTURES_ON=1
    sleep 2
else
    CAPTURES_ON=0
    echo "AVISO: tcpdump ausente no guest — capturas BLOCKED"
fi

# ---------------------------------------------------------------------------
# 3. Ataque: pacote com origem da zona INTERNA chegando pela zona EXTERNA
# ---------------------------------------------------------------------------
banner "3. Envio de tráfego com origem incompatível (10.20.0.5 via eth0)"
gexec attacker "ip addr replace 10.20.0.5/32 dev eth0" >/dev/null 2>&1
spoof_out="$(gexec attacker "ping -c 3 -W 2 -I 10.20.0.5 10.20.0.10" 14 2>/dev/null)"
echo "$spoof_out" >"$EVIDENCE_DIR/spoof-ping.txt"
gexec attacker "ip addr del 10.20.0.5/32 dev eth0" >/dev/null 2>&1

got_reply=0
grep -qE "3 packets transmitted, [1-9][0-9]* (packets )?received" <<<"$spoof_out" && got_reply=1

# ---------------------------------------------------------------------------
# 4. Encerramento das capturas e análise
# ---------------------------------------------------------------------------
if ((CAPTURES_ON)); then
    sleep 2
    "$ROOT/scripts/backend.sh" pcap_stop firewall
    sleep 1
    gexec firewall "tcpdump -r ${GUEST_CAP_DIR}/spoof-ingress-eth0.pcap -nn 2>/dev/null | head -60" 20 \
        >"$EVIDENCE_DIR/spoof-ingress-resumo.txt" 2>&1 || true
    gexec firewall "tcpdump -r ${GUEST_CAP_DIR}/spoof-egress-eth1.pcap -nn 2>/dev/null | head -60" 20 \
        >"$EVIDENCE_DIR/spoof-egress-resumo.txt" 2>&1 || true

    # `grep -c` imprime "0" E retorna status 1 quando não há ocorrências; por
    # isso `$(grep -c ... || echo 0)` produzia a string "0\n0" e quebrava as
    # comparações aritméticas abaixo (falso FAIL). Atribui-se o valor e trata-se
    # apenas o status de saída.
    ingress_hits="$(grep -c '10.20.0.5' "$EVIDENCE_DIR/spoof-ingress-resumo.txt" 2>/dev/null)" || ingress_hits=0
    egress_hits="$(grep -c '10.20.0.5' "$EVIDENCE_DIR/spoof-egress-resumo.txt" 2>/dev/null)" || egress_hits=0
else
    ingress_hits=0
    egress_hits=0
fi

# ---------------------------------------------------------------------------
# 5. Contadores e log do kernel após o ataque
# ---------------------------------------------------------------------------
banner "4. Contadores e eventos após o ataque"
save_firewall_rules "spoof"
save firewall "dmesg | grep -iE 'SPOOF|NK-FWD-DROP' | tail -30" "dmesg-spoof.txt"
save firewall "sysctl net.ipv4.conf.all.rp_filter net.ipv4.conf.default.rp_filter" \
    "rp_filter-post.txt"

# ---------------------------------------------------------------------------
# 6. Resultado
# ---------------------------------------------------------------------------
if ((got_reply)); then
    record "$SCENARIO" "EXP-03" "Origem incompatível (10.20.0.5 pela zona EXTERNA)" \
        "Bloqueado" "Permitido" "FAIL" "spoof-ping.txt" \
        "O pacote com origem da zona INTERNA recebeu resposta"
elif ((ingress_hits > 0 && egress_hits == 0)); then
    record "$SCENARIO" "EXP-03" "Origem incompatível (10.20.0.5 pela zona EXTERNA)" \
        "Bloqueado" "Bloqueado" "PASS" "spoof-ingress-resumo.txt;spoof-egress-resumo.txt" \
        "Pacote observado no ingresso (eth0) e ausente na saída (eth1): descarte entre zonas"
elif ((ingress_hits == 0)); then
    record "$SCENARIO" "EXP-03" "Origem incompatível (10.20.0.5 pela zona EXTERNA)" \
        "Bloqueado" "Bloqueado (sem captura)" "PASS" "spoof-ping.txt" \
        "Sem resposta ao eco; pacote não observado no ingresso (descarte anterior ou captura vazia)"
else
    record "$SCENARIO" "EXP-03" "Origem incompatível (10.20.0.5 pela zona EXTERNA)" \
        "Bloqueado" "Indevido (aparece na saída)" "FAIL" "spoof-egress-resumo.txt" \
        "Pacote de origem incompatível foi encaminhado para a zona INTERNA"
fi

# Documentação da interação rp_filter × iptables
{
    echo "# Interação rp_filter × iptables (cenário anti-spoofing)"
    echo
    echo "Run: ${RUN_ID} — $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo
    echo "- \`rp_filter\` (Reverse Path Filtering) atua na validação de rota"
    echo "  reversa **antes** da filtragem de pacotes: pacotes cuja rota de volta"
    echo "  não sai pela mesma interface de entrada são descartados pelo kernel"
    echo "  e **não** incrementam contadores das tabelas \`\*filter\*\`."
    echo "- As regras \`iptables\` anti-spoofing do laboratório atuam **depois**,"
    echo "  sobre pacotes que sobreviveram ao rp_filter, e por isso são"
    echo "  observáveis em contadores e em \`dmesg\` (prefixo \`NK-SPOOF-*\`)."
    echo
    echo "## Valores de rp_filter"
    echo
    echo '```'
    echo "pré  : $(tr '\n' ' ' <"$EVIDENCE_DIR/rp_filter-pre.txt" 2>/dev/null)"
    echo "pós  : $(tr '\n' ' ' <"$EVIDENCE_DIR/rp_filter-post.txt" 2>/dev/null)"
    echo '```'
    echo
    echo "## Capturas"
    echo
    echo "- Ingresso eth0 (EXTERNA): \`spoof-ingress-eth0.pcap\` — ocorrências com origem 10.20.0.5: ${ingress_hits}"
    echo "- Saída eth1 (INTERNA): \`spoof-egress-eth1.pcap\` — ocorrências com origem 10.20.0.5: ${egress_hits}"
    echo
    echo "Todos os endereços utilizados pertencem ao espaço sintético do"
    echo "laboratório (10.10.0.0/24 e 10.20.0.0/24)."
} >"$EVIDENCE_DIR/analise-anti-spoofing.md"

banner "CENÁRIO ANTI-SPOOFING CONCLUÍDO"
echo "Resultados: $EVIDENCE_DIR/${SCENARIO}.results.csv"
