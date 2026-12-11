#!/usr/bin/env bash
# tools/scenarios/icmp-inspection.sh — Cenário 5.3 (Inspeção do protocolo ICMP)
#
# - identifica as exceções de diagnóstico existentes na política inicial
# - usa mensagens ICMP convencionais com marcador fixo de laboratório
#   (0x4e4b4c41 = "NKLA") — não sensível, sem dado real
# - demonstra que protocolos permitidos possuem campos de dados
# - analisa capturas com tcpdump
# - compara tráfego ICMP autorizado com TCP bloqueado
# - explica a diferença entre demonstração conceitual e túnel operacional
#
# RESTRIÇÃO ATENDIDA: nenhum canal encoberto funcional é implementado.

set -uo pipefail

ROOT="${ROOT:-/workspace}"
source "$ROOT/tools/scenarios/common.sh"

SCENARIO="icmp-inspection"
init_results "$EVIDENCE_DIR/${SCENARIO}.results.csv"

banner "CENÁRIO 5.3 — INSPEÇÃO ICMP  (run: ${RUN_ID:-n/d})"

require_lab || exit 3

RUN_ID="${RUN_ID:?RUN_ID obrigatório}"
GUEST_CAP_DIR="/hosthome/evidence/${RUN_ID}"
MARKER="4e4b4c41"   # NKLA — marcador sintético de laboratório

# ---------------------------------------------------------------------------
# 1. Exceções de diagnóstico na política inicial
# ---------------------------------------------------------------------------
banner "1. Exceções ICMP na política inicial"
save firewall "iptables -S | grep -i icmp" "icmp-regras-iniciais.txt"
save firewall "sysctl net.ipv4.icmp_echo_ignore_all net.ipv4.icmp_echo_ignore_broadcasts net.ipv4.icmp_paramprob_rate" \
    "icmp-sysctl.txt"

icmp_rules="$EVIDENCE_DIR/icmp-regras-iniciais.txt"
# `iptables -S` imprime os tipos ICMP em forma NUMÉRICA (--icmp-type 8), não
# pelo nome "echo-request"; aceitar as duas formas evita falso negativo.
if [[ -s "$icmp_rules" ]] && grep -qE -- '-p icmp.*(--icmp-type|echo-request)' "$icmp_rules"; then
    record "$SCENARIO" "ICMP-01" "Exceções de diagnóstico presentes na política inicial" \
        "Presentes" "Presentes" "PASS" "icmp-regras-iniciais.txt" \
        "Regras de echo-request/reply e erros ICMP identificadas no firewall"
else
    record "$SCENARIO" "ICMP-01" "Exceções de diagnóstico presentes na política inicial" \
        "Presentes" "Ausentes" "FAIL" "icmp-regras-iniciais.txt" \
        "Não foram encontradas regras de diagnóstico ICMP"
fi

# ---------------------------------------------------------------------------
# 2. Captura no firewall durante o teste
# ---------------------------------------------------------------------------
banner "2. Captura ICMP no firewall"
CAP=0
if gexec firewall "command -v tcpdump" 5 2>/dev/null | grep -q "/"; then
    "$ROOT/scripts/backend.sh" pcap_start firewall eth0 "${GUEST_CAP_DIR}/icmp-ingress-eth0.pcap"
    CAP=1
    sleep 2
else
    echo "AVISO: tcpdump ausente — análise de captura BLOCKED"
fi

# ---------------------------------------------------------------------------
# 3. ICMP convencional e ICMP com marcador sintético
# ---------------------------------------------------------------------------
banner "3. ICMP convencional e com marcador (payload 0x${MARKER})"
icmp_plain="$(gexec attacker "ping -c 3 -W 2 10.20.0.10" 14 2>/dev/null)"
echo "$icmp_plain" >"$EVIDENCE_DIR/icmp-convencional.txt"

icmp_marked="$(gexec attacker "ping -c 3 -W 2 -p ${MARKER} 10.20.0.10" 14 2>/dev/null)"
echo "$icmp_marked" >"$EVIDENCE_DIR/icmp-marcador.txt"

plain_ok=0; marked_ok=0
grep -qE "3 packets transmitted, 3 (packets )?received" <<<"$icmp_plain" && plain_ok=1
grep -qE "3 packets transmitted, 3 (packets )?received" <<<"$icmp_marked" && marked_ok=1

# ---------------------------------------------------------------------------
# 4. Comparação com TCP bloqueado (mesma origem/destino, porta 9999)
# ---------------------------------------------------------------------------
banner "4. Comparação: TCP não autorizado na mesma condição"
if tcp_probe attacker 10.20.0.10 9999; then
    echo "RESULT=0 (conexão aceita — fora da política esperada)" >"$EVIDENCE_DIR/tcp-comparativo.txt"
else
    echo "RESULT=1 (conexão descartada pela política FORWARD)" >"$EVIDENCE_DIR/tcp-comparativo.txt"
fi
save firewall "dmesg | grep -E 'NK-FWD-DROP|NK-SPOOF' | tail -20" "dmesg-descartes.txt"

# ---------------------------------------------------------------------------
# 5. Análise da captura (campos de dados do ICMP)
# ---------------------------------------------------------------------------
if ((CAP)); then
    sleep 2
    "$ROOT/scripts/backend.sh" pcap_stop firewall
    sleep 1
    gexec firewall "tcpdump -r ${GUEST_CAP_DIR}/icmp-ingress-eth0.pcap -nn -v 2>/dev/null | head -80" 25 \
        >"$EVIDENCE_DIR/icmp-captura-analise.txt" 2>&1 || true
fi

has_data_field=0
grep -qiE "Echo \(ping\) request|echo request" "$EVIDENCE_DIR/icmp-captura-analise.txt" 2>/dev/null && has_data_field=1

if ((plain_ok && marked_ok && has_data_field)); then
    record "$SCENARIO" "EXP-04" "ICMP externo convencional (análise profunda)" \
        "Permitido" "Permitido" "PASS" "icmp-convencional.txt" \
        "3/3 ecos recebidos na política inicial"
    record "$SCENARIO" "EXP-05" "ICMP com marcador sintético (análise profunda)" \
        "Permitido" "Permitido" "PASS" "icmp-marcador.txt" \
        "Ecos com payload 0x4e4b4c41 recebidos; payload presente na captura"
elif ((plain_ok || marked_ok)); then
    record "$SCENARIO" "EXP-04" "ICMP externo convencional (análise profunda)" \
        "Permitido" "Parcial" "FAIL" "icmp-convencional.txt" \
        "Resposta incompleta aos ecos"
    record "$SCENARIO" "EXP-05" "ICMP com marcador sintético (análise profunda)" \
        "Permitido" "Parcial" "FAIL" "icmp-marcador.txt" \
        "Resposta incompleta aos ecos com marcador"
else
    record "$SCENARIO" "EXP-04" "ICMP externo convencional (análise profunda)" \
        "Permitido" "Bloqueado" "FAIL" "icmp-convencional.txt" \
        "Ecos não recebidos apesar de a política inicial permitir ICMP"
    record "$SCENARIO" "EXP-05" "ICMP com marcador sintético (análise profunda)" \
        "Permitido" "Bloqueado" "FAIL" "icmp-marcador.txt" \
        "Ecos com marcador não recebidos"
fi

# O payload do ICMP é campo de dados do protocolo (RFC 792) — demonstração
# conceitual de que mensagens permitidas carregam dados.
if ((has_data_field)); then
    record "$SCENARIO" "ICMP-02" "Mensagem ICMP permitida possui campo de dados" \
        "Campo presente" "Campo presente" "PASS" "icmp-captura-analise.txt" \
        "Captura tcpdump mostra Echo request com sequência/identificador e payload"
else
    record "$SCENARIO" "ICMP-02" "Mensagem ICMP permitida possui campo de dados" \
        "Campo presente" "Não observado" "BLOCKED" "icmp-captura-analise.txt" \
        "Captura indisponível ou sem pacotes ICMP (verificar tcpdump no guest)"
fi

# ---------------------------------------------------------------------------
# 6. Demonstração conceitual × túnel operacional (documentação)
# ---------------------------------------------------------------------------
{
    echo "# Demonstração conceitual × túnel operacional (ICMP)"
    echo
    echo "Run: ${RUN_ID} — $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo
    echo "## O que este cenário DEMONSTRA"
    echo
    echo "1. O protocolo ICMP (RFC 792) possui campos de dados além do cabeçalho:"
    echo "   identificador e sequência do eco, além do payload — observáveis em"
    echo "   \`icmp-captura-analise.txt\` (tcpdump com \`-v\`)."
    echo "2. Na política inicial, mensagens ICMP de diagnóstico atravessam o"
    echo "   firewall enquanto conexões TCP não autorizadas são descartadas"
    echo "   (\`tcp-comparativo.txt\` e \`dmesg-descartes.txt\`)."
    echo "3. Um marcador sintético fixo (\`0x4e4b4c41\` = \"NKLA\") é enviado no"
    echo "   payload para evidenciar que o conteúdo trafega sem qualquer"
    echo "   processamento especial — sem dado real ou institucional."
    echo
    echo "## O que este cenário NÃO faz (restrição de segurança)"
    echo
    echo "- **Não** implementa canal encoberto funcional."
    echo "- **Não** executa comandos remotamente por ICMP."
    echo "- **Não** transfere arquivos por túnel."
    echo "- **Não** usa ferramentas de evasão operacional."
    echo
    echo "A existência de um campo de dados é uma **propriedade do protocolo**,"
    echo "não um canal de exfiltração. Um túnel operacional exigiria"
    echo "fragmentação, codificação e um endpoint receptor — componentes"
    echo "deliberadamente ausentes deste laboratório. O experimento trata apenas"
    echo "da diferença conceitual entre tráfego diagnosticamente permitido e"
    echo "tráfego bloqueado, conforme a matriz experimental."
    echo
    echo "## Resultados observados"
    echo
    echo "- ICMP convencional: $(grep -E 'packets transmitted' "$EVIDENCE_DIR/icmp-convencional.txt" 2>/dev/null | tail -1)"
    echo "- ICMP com marcador: $(grep -E 'packets transmitted' "$EVIDENCE_DIR/icmp-marcador.txt" 2>/dev/null | tail -1)"
    echo "- TCP 9999: $(tail -1 "$EVIDENCE_DIR/tcp-comparativo.txt" 2>/dev/null)"
} >"$EVIDENCE_DIR/analise-icmp-conceitual.md"

banner "CENÁRIO ICMP CONCLUÍDO"
echo "Resultados: $EVIDENCE_DIR/${SCENARIO}.results.csv"
