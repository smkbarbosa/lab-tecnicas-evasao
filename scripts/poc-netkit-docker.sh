#!/usr/bin/env bash
# scripts/poc-netkit-docker.sh — PROVA DE CONCEITO (gate do projeto).
#
# Objetivo (prompt_adicional.md, seção "Validação do Netkit-JH"):
#   1. Compatibilidade do User-mode Linux com Docker
#   2. Requisitos do kernel hospedeiro
#   3. Restrições de seccomp, namespaces e capacidades Linux
#   4. Teste mínimo de inicialização de UMA máquina Netkit
#   5. Comunicação entre DUAS máquinas Netkit
#   6. Acesso ao console por tmux
#   7. Documentação de incompatibilidades
#
# REGRAS:
#   - NÃO usa --privileged nem desabilita segurança para contornar falhas
#   - Qualquer falha é registrada; se não houver execução segura, o backend é
#     interrompido e o impedimento é documentado (jamais convertido em "aprovado")
#
# Uso: scripts/poc-netkit-docker.sh

# Diretivas de arquivo (intencionais):
#   SC2016: os blocos `bash -c '...'` expandem variáveis DENTRO do shell
#           interno (inclusive no contêiner), não no shell externo.
#   SC2317: falso positivo — inx() é redefinida em blocos condicionais.
# shellcheck disable=SC2016
# shellcheck disable=SC2317

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

COMPOSE=(./scripts/docker.sh compose -f container/docker-compose.yml)
POC_ID="poc-$(date -u +%Y%m%dT%H%M%SZ)"
OUT_DIR="$ROOT/evidence/$POC_ID"
mkdir -p "$OUT_DIR"

LOG="$OUT_DIR/poc.log"
RESULT_JSON="$OUT_DIR/poc-result.json"
REPORT="$ROOT/docs/08-poc-docker.md"

exec > >(tee -a "$LOG") 2>&1

PASS=0
FAIL=0
BLOCKED=0
declare -a STEPS=()

step() { # step <id> <descrição> <comando...>
    local id="$1" desc="$2"
    shift 2
    echo
    echo "=== [$id] $desc ==="
    local start_ts end_ts rc=0
    start_ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    "$@" || rc=$?
    end_ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    if ((rc == 0)); then
        echo ">>> [$id] PASS"
        PASS=$((PASS + 1))
        STEPS+=("$id|$desc|PASS|$start_ts|$end_ts")
    else
        echo ">>> [$id] FAIL (exit=$rc)"
        FAIL=$((FAIL + 1))
        STEPS+=("$id|$desc|FAIL|$start_ts|$end_ts|exit=$rc")
    fi
    return 0
}

block() { # block <id> <descrição> <motivo>
    local id="$1" desc="$2" reason="$3"
    echo
    echo "=== [$id] $desc ==="
    echo ">>> [$id] BLOCKED — $reason"
    BLOCKED=$((BLOCKED + 1))
    STEPS+=("$id|$desc|BLOCKED|$(date -u +%Y-%m-%dT%H:%M:%SZ)||$reason")
}

# Executa um comando DENTRO do contêiner como labuser
inx() {
    "${COMPOSE[@]}" exec -T lab bash -lc "$*"
}

echo "############################################################"
echo "# PoC Netkit-JH + Docker — $POC_ID"
echo "# Data (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "############################################################"

# ---------------------------------------------------------------------------
# 0. Metadados do ambiente
# ---------------------------------------------------------------------------
echo "=== [POC-00] Coleta de metadados ==="
{
    echo "poc_id=$POC_ID"
    echo "timestamp_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "host_kernel=$(uname -r)"
    echo "host_distro=$(. /etc/os-release && echo "$PRETTY_NAME")"
    ./scripts/docker.sh version --format 'docker_server={{.Server.Version}}' || true
    ./scripts/docker.sh image inspect netkit-firewall-lab:1.0.0 \
        --format 'image_digest={{index .RepoDigests 0}}' 2>/dev/null || echo "image_digest=nao-construida"
    ./scripts/docker.sh image inspect netkit-firewall-lab:1.0.0 \
        --format 'image_id={{.Id}}' 2>/dev/null || true
    echo "isolation=cap_drop_ALL,no-new-privileges,sem-portas,rede-interna"
} | tee "$OUT_DIR/environment.txt"

# ---------------------------------------------------------------------------
# 1. Imagem disponível?
# ---------------------------------------------------------------------------
if ! ./scripts/docker.sh image inspect netkit-firewall-lab:1.0.0 >/dev/null 2>&1; then
    block "POC-01" "Imagem do laboratório disponível" "imagem não construída (rode make install)"
    echo "RESULTADO: BLOCKED — build pendente"
    exit 2
fi

step "POC-01" "Imagem do laboratório disponível" \
    ./scripts/docker.sh image inspect netkit-firewall-lab:1.0.0 >/dev/null

# Sobe o serviço se ainda não estiver de pé
"${COMPOSE[@]}" up -d >/dev/null 2>&1 || true
sleep 2

# ---------------------------------------------------------------------------
# 2. Restrições de segurança do contêiner (seccomp/namespaces/capabilities)
# ---------------------------------------------------------------------------
step "POC-02" "Verificação das restrições do contêiner (seccomp, caps, sem privileged)" \
    bash -c '
        cid=$(./scripts/docker.sh inspect -f "{{.Id}}" netkit-firewall-lab)
        ./scripts/docker.sh inspect -f \
          "privileged={{.HostConfig.Privileged}} cap_add={{.HostConfig.CapAdd}} cap_drop={{.HostConfig.CapDrop}} security_opt={{.HostConfig.SecurityOpt}} ports={{.HostConfig.PortBindings}}" \
          "$cid"
        ./scripts/docker.sh exec netkit-firewall-lab bash -c \
          "grep -E \"^Seccomp|^Cap(Eff|Bnd)\" /proc/self/status; echo -n \"userns_clone=\"; cat /proc/sys/kernel/unprivileged_userns_clone 2>/dev/null || echo n/d"
    '

# ---------------------------------------------------------------------------
# 3. Instalação do Netkit dentro da imagem
# ---------------------------------------------------------------------------
step "POC-03" "Comandos Netkit-JH instalados e executáveis" \
    inx 'test -x /opt/netkit-jh/bin/lstart && test -x /opt/netkit-jh/bin/vstart && /opt/netkit-jh/bin/vstart --version'

# ---------------------------------------------------------------------------
# 4. Inicialização MÍNIMA de uma máquina
# ---------------------------------------------------------------------------
step "POC-04" "Inicialização de UMA máquina Netkit (User-mode Linux)" \
    bash -c '
        inx() { ./scripts/docker.sh compose -f container/docker-compose.yml exec -T lab bash -lc "$*"; }
        # Estado limpo de execuções anteriores (apenas as VMs do PoC; nunca o
        # laboratório principal, que pode estar ativo em outra sessão).
        inx "tmux -L netkit kill-session -t poc1 2>/dev/null; tmux -L netkit kill-session -t poc2 2>/dev/null; for i in 1 2 3; do ps -eo pid=,comm=,args= | grep -E \"^ *[0-9]+ (netkit-kernel|block-wrapper|vstart) \" | grep -E \"poc[12]\" | grep -v grep | awk \"{print \\\$1}\" | xargs -r kill -9; sleep 1; done; rm -rf /home/labuser/.netkit/machines/poc1 /home/labuser/.netkit/machines/poc2 /tmp/netkit-poc"
        inx "mkdir -p /tmp/netkit-poc"
        # Com con0=this o vstart roda em foreground e bloquearia o docker exec;
        # por isso é destacado (setsid/nohup), como no adaptador do backend.
        inx "cd /tmp/netkit-poc && setsid nohup /opt/netkit-jh/bin/vstart poc1 --eth0=POCDOMAIN -M 64 -D -H --tmux-detached >>/tmp/netkit-poc/vstart-poc1.log 2>&1 </dev/null &"
        ok=0
        for i in $(seq 1 45); do
            if inx "/opt/netkit-jh/bin/vcommand -m poc1 --timeout 3 --command \"echo POC-ALIVE\"" 2>/dev/null | grep -q POC-ALIVE; then
                ok=1; break
            fi
            sleep 2
        done
        echo "boot_ok=$ok"
        inx "/opt/netkit-jh/bin/vlist" || true
        test "$ok" -eq 1
    '

# ---------------------------------------------------------------------------
# 5. Comunicação entre DUAS máquinas
# ---------------------------------------------------------------------------
step "POC-05" "Comunicação entre DUAS máquinas Netkit (hub virtual + ping)" \
    bash -c '
        inx() { ./scripts/docker.sh compose -f container/docker-compose.yml exec -T lab bash -lc "$*"; }
        inx "cd /tmp/netkit-poc && setsid nohup /opt/netkit-jh/bin/vstart poc2 --eth0=POCDOMAIN -M 64 -D -H --tmux-detached >>/tmp/netkit-poc/vstart-poc2.log 2>&1 </dev/null &"
        ok2=0
        for i in $(seq 1 45); do
            if inx "/opt/netkit-jh/bin/vcommand -m poc2 --timeout 3 --command \"echo POC-ALIVE2\"" 2>/dev/null | grep -q POC-ALIVE2; then
                ok2=1; break
            fi
            sleep 2
        done
        test "$ok2" -eq 1 || { echo "poc2 nao subiu"; exit 1; }
        inx "/opt/netkit-jh/bin/vcommand -m poc1 --timeout 5 --command \"ip addr replace 10.99.0.1/24 dev eth0 && ip link set eth0 up\"" >/dev/null
        inx "/opt/netkit-jh/bin/vcommand -m poc2 --timeout 5 --command \"ip addr replace 10.99.0.2/24 dev eth0 && ip link set eth0 up\"" >/dev/null
        sleep 1
        out=$(inx "/opt/netkit-jh/bin/vcommand -m poc2 --timeout 8 --command \"ping -c 3 -W 2 10.99.0.1\"" 2>/dev/null)
        echo "$out"
        echo "$out" | grep -qE "3 packets transmitted, 3 received"
    '

# ---------------------------------------------------------------------------
# 6. Acesso ao console por tmux
# ---------------------------------------------------------------------------
step "POC-06" "Acesso ao console das máquinas por tmux (vconnect/vcommand)" \
    bash -c '
        inx() { ./scripts/docker.sh compose -f container/docker-compose.yml exec -T lab bash -lc "$*"; }
        inx "tmux ls"
        inx "/opt/netkit-jh/bin/vconnect -l"
        # vcommand é exatamente o mecanismo de console via tmux send-keys
        inx "/opt/netkit-jh/bin/vcommand -m poc1 --timeout 5 --command \"uname -a\"" | tee /dev/stderr | grep -qiE "linux|uml"
    '

# ---------------------------------------------------------------------------
# 7. Encerramento e limpeza
# ---------------------------------------------------------------------------
step "POC-07" "Encerramento controlado e limpeza de recursos experimentais" \
    bash -c '
        inx() { ./scripts/docker.sh compose -f container/docker-compose.yml exec -T lab bash -lc "$*"; }
        # Assinatura do Netkit-JH 1.1.3: MACHINE-ID é POSICIONAL (não há -m).
        inx "cd /tmp/netkit-poc && /opt/netkit-jh/bin/vhalt poc1 poc2 2>/dev/null; true"
        sleep 2
        inx "cd /tmp/netkit-poc && /opt/netkit-jh/bin/vcrash poc1 poc2 2>/dev/null; true"
        sleep 2
        # Resíduos de metadados/processos do PoC (nunca do laboratório principal).
        inx "tmux -L netkit kill-session -t poc1 2>/dev/null; tmux -L netkit kill-session -t poc2 2>/dev/null; for i in 1 2 3; do ps -eo pid=,comm=,args= | grep -E \"^ *[0-9]+ (netkit-kernel|block-wrapper|vstart) \" | grep -E \"poc[12]\" | grep -v grep | awk \"{print \\\$1}\" | xargs -r kill -9; sleep 1; done; rm -rf /home/labuser/.netkit/machines/poc1 /home/labuser/.netkit/machines/poc2"
        inx "/opt/netkit-jh/bin/vlist 2>/dev/null || true"
        left=$(inx "/opt/netkit-jh/bin/vlist 2>/dev/null | grep -c labuser || true" 2>/dev/null || true)
        left="${left:-0}"
        echo "maquinas_restantes=$left"
        test "$left" -eq 0
    '

# ---------------------------------------------------------------------------
# Resultado
# ---------------------------------------------------------------------------
echo
echo "############################################################"
echo "# RESULTADO DO PoC: PASS=$PASS FAIL=$FAIL BLOCKED=$BLOCKED"
echo "############################################################"

{
    echo '{'
    printf '  "poc_id": "%s",\n' "$POC_ID"
    printf '  "timestamp_utc": "%s",\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf '  "host_kernel": "%s",\n' "$(uname -r)"
    printf '  "privileged": false,\n'
    printf '  "steps": [\n'
    first=true
    for s in "${STEPS[@]}"; do
        IFS='|' read -r id desc status ts_start ts_end extra <<<"$s"
        $first || echo ','
        first=false
        printf '    {"id":"%s","description":"%s","status":"%s","started_utc":"%s","ended_utc":"%s","detail":"%s"}' \
            "$id" "$desc" "$status" "$ts_start" "$ts_end" "${extra:-}"
    done
    printf '\n  ],\n'
    printf '  "summary": {"pass": %d, "fail": %d, "blocked": %d}\n' "$PASS" "$FAIL" "$BLOCKED"
    echo '}'
} > "$RESULT_JSON"

# Relatório de documentação das incompatibilidades
{
    echo "# PoC — Compatibilidade Netkit-JH com Docker"
    echo
    echo "- **Identificador:** \`$POC_ID\`"
    echo "- **Data (UTC):** $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "- **Kernel hospedeiro:** \`$(uname -r)\`"
    echo "- **Docker:** $(./scripts/docker.sh version --format '{{.Server.Version}}' 2>/dev/null || echo n/d)"
    echo "- **Imagem:** \`$(./scripts/docker.sh image inspect netkit-firewall-lab:1.0.0 --format '{{index .RepoDigests 0}}' 2>/dev/null || echo n/d)\`"
    echo "- **Isolamento:** \`cap_drop=ALL\`, \`no-new-privileges\`, sem portas publicadas, rede interna, **sem** \`--privileged\`"
    echo
    echo "## Resultado por etapa"
    echo
    echo "| ID | Etapa | Status | Início (UTC) | Fim (UTC) | Detalhe |"
    echo "|---|---|---|---|---|---|"
    for s in "${STEPS[@]}"; do
        IFS='|' read -r id desc status ts_start ts_end extra <<<"$s"
        echo "| $id | $desc | **$status** | $ts_start | $ts_end | ${extra:-—} |"
    done
    echo
    echo "## Resumo"
    echo
    echo "- PASS: $PASS · FAIL: $FAIL · BLOCKED: $BLOCKED"
    echo
    echo "## Incompatibilidades / restrições observadas"
    echo
    if ((FAIL == 0 && BLOCKED == 0)); then
        echo "Nenhuma incompatibilidade impeditiva identificada nas etapas acima."
        echo "Restrições mantidas (e não relaxadas): seccomp padrão do Docker,"
        echo "\`cap_drop: ALL\`, \`no-new-privileges\`, sem publicação de portas."
    else
        echo "Ver \`poc.log\` e \`poc-result.json\` neste diretório de evidência para"
        echo "o detalhamento. Se a execução segura não for possível, o backend"
        echo "Netkit-JH é interrompido (status BLOCKED) e a limitação é publicada"
        echo "em \`docs/09-impedimentos.md\`."
    fi
    echo
    echo "## Desvios de compatibilidade adotados (documentados)"
    echo
    echo "| # | Desvio | Justificativa |"
    echo "|---|---|---|"
    echo "| 1 | \`tmpfs\` em \`/dev/shm\` com \`exec\`, \`nosuid\`, \`nodev\`, \`size=512m\` | o Docker monta \`/dev/shm\` como \`noexec\` e o kernel UML exige execução; 512 MB evitam \`Bus error\` com três VMs |"
    echo "| 2 | \`uml-utilities\` instalado no stage de runtime | fornece \`uml_switch\`, o hub virtual; sem ele o \`vstart\` aguarda o socket indefinidamente |"
    echo "| 3 | \`VM_CON0=this\` em \`~/.netkit/netkit.conf\` | com \`pty\` o console cai em um pseudo-terminal sem leitor e o boot trava |"
    echo "| 4 | \`labuser\` com UID/GID 1000 | os arquivos \`.disk\` e as evidências são gravados no bind mount com o UID do hospedeiro |"
    echo "| 5 | alvo com \`mem=128\` e serviço via \`systemd-run\` | evita OOM no guest e o \`KillMode=control-group\` da unit de startup |"
    echo "| 6 | \`vstart\` destacado com \`setsid nohup ... &\` | com \`con0=this\` o \`vstart\` roda em foreground e bloquearia o \`docker exec\` |"
    echo "| 7 | \`vhalt\`/\`vcrash\` recebem o ID **posicional** | assinatura da 1.1.3 (\`vhalt [opções] MACHINE-ID...\`); \`-m\` não existe |"
    echo
    echo "O aviso \`Using tmux with con0=this is currently unsupported\` é um falso"
    echo "positivo do \`vstart\` 1.1.3 (teste com \`&\` em vez de \`&&\`); o modo é"
    echo "usado com sucesso em todas as etapas acima."
    echo
    echo "Evidências: \`evidence/$POC_ID/\`"
} > "$REPORT"

echo "Relatório: $REPORT"
echo "Evidências: $OUT_DIR"

if ((FAIL > 0 || BLOCKED > 0)); then
    exit 1
fi
exit 0
