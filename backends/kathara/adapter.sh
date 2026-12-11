#!/usr/bin/env bash
# backends/kathara/adapter.sh — backend ALTERNATIVO: Kathará (contêineres Docker).
#
# IMPORTANTE — regra de não-substituição silenciosa:
#   Este adaptador só é carregado quando o usuário define BACKEND=kathara.
#   O backend primário continua sendo o Netkit-JH 1.1.3 (BACKEND=netkit).
#   Se o binário `kathara` não existir, a chamada FALHA com mensagem clara —
#   nunca recai silenciosamente para o Netkit nem é convertida em "aprovado".
#
# A topologia (lab/), os cenários experimentais (tools/) e os critérios de
# avaliação são COMPARTILHADOS com o Netkit — não há cópia por backend.
# NUNCA é utilizado `--privileged`.
#
# Assinaturas conforme manpages oficiais (kathara.org/man-pages, dez/2026):
#   kathara lstart  -d DIR --noterminals [--hosthome] [--no-shared]
#   kathara lclean  -d DIR
#   kathara linfo   -d DIR
#   kathara list
#   kathara exec    -d DIR DEVICE COMMAND [ARGS...]      (sem opção de timeout)
#   kathara connect -d DIR DEVICE
#   kathara wipe

# shellcheck disable=SC2034
KATHARA_VERSION_EXPECTED=">=3.5"

_kathara_bin() { printf '%s' "${KATHARA_BIN:-kathara}"; }

_kathara_require() {
    if ! command -v "$(_kathara_bin)" >/dev/null 2>&1; then
        cat >&2 <<'EOF'
ERRO: backend 'kathara' selecionado, mas o binário `kathara` não foi encontrado.

O Kathará é uma alternativa OPCIONAL e deve ser instalado explicitamente
(https://repo.kathara.org/). O Netkit-JH permanece como backend primário.

Este backend NÃO será substituído silenciosamente por outro.
EOF
        return 1
    fi
}

# Máquinas declaradas em lab.conf (fonte única da topologia).
# Leitura textual: `maquina[mem]=...` não pode ser `source`ado sob `set -u`
# (o bash interpreta "mem" como variável de índice aritmético).
_kathara_machines() {
    sed -n 's/^[[:space:]]*machines=//p' "$LAB_DIR/lab.conf" | head -1 \
        | tr -d '"' | tr ' ' '\n' | sed '/^$/d'
}

backend::name() { echo "kathara"; }

backend::start() {
    _kathara_require || return 1
    # --noterminals : headless (sem abrir emulador de terminal gráfico)
    # --hosthome    : expõe /home/labuser como /hosthome nos devices, para que
    #                 os caminhos de evidência (/hosthome/evidence/...) sejam
    #                 idênticos aos do backend Netkit
    # --no-shared   : sem diretório /shared (parity com o Netkit)
    # NÃO usar --privileged: exige root e viola a política de isolamento.
    "$(_kathara_bin)" lstart -d "$LAB_DIR" --noterminals --hosthome --no-shared
}

backend::stop() {
    _kathara_require || return 1
    if [[ "${1:-}" == "--force" ]]; then
        # --force: derruba os devices mesmo assimétricos; `wipe` remove
        # também os domínios de colisão residuais. Nunca toca em evidências.
        "$(_kathara_bin)" lclean -d "$LAB_DIR" || true
        "$(_kathara_bin)" wipe || true
    else
        "$(_kathara_bin)" lclean -d "$LAB_DIR"
    fi
}

backend::status() {
    _kathara_require || return 1
    local running m
    running="$("$(_kathara_bin)" list 2>/dev/null || true)"
    while IFS= read -r m; do
        [[ -z "$m" ]] && continue
        if grep -qw -- "$m" <<<"$running"; then
            echo "$m ativa"
        fi
    done < <(_kathara_machines)
}

backend::console() {
    _kathara_require || return 1
    local machine="${1:?uso: backend::console <machine>}"
    "$(_kathara_bin)" connect -d "$LAB_DIR" "$machine"
}

backend::exec() {
    _kathara_require || return 1
    local machine="${1:?uso: backend::exec <machine> <comando...>}"
    shift
    local cmd="$*"
    local timeout="${NK_EXEC_TIMEOUT:-10}"
    # `kathara exec` não possui opção de timeout: aplicamos `timeout(1)`
    # externamente para preservar a semântica do contrato (nunca pendurar).
    # `--wait` garante que o comando rode de fato e não seja engolido pelo
    # fluxo de startup do device.
    timeout "$timeout" "$(_kathara_bin)" exec -d "$LAB_DIR" --wait "$machine" \
        /bin/sh -c "$cmd"
}

backend::pcap_start() {
    _kathara_require || return 1
    local machine="${1:?}" iface="${2:?}" guest_file="${3:?}"
    # Mesma semântica do Netkit: tcpdump roda DENTRO do device e grava em
    # /hosthome (visível no volume de evidências do projeto).
    backend::exec "$machine" \
        "nohup tcpdump -i $iface -s 0 -w $guest_file -U >/dev/null 2>&1 & echo started" \
        >/dev/null
}

backend::pcap_stop() {
    _kathara_require || return 1
    local machine="${1:?}"
    # Finaliza capturas ANTES de calcular hashes (requisito §7)
    backend::exec "$machine" "pkill -INT tcpdump; sleep 1; pgrep tcpdump || echo stopped" >/dev/null
}

backend::info() {
    _kathara_require || return 1
    local kv host_kernel docker_ver
    kv="$("$(_kathara_bin)" --version 2>/dev/null | head -1 || echo 'desconhecida')"
    host_kernel="$(uname -r)"
    docker_ver="$(docker version --format '{{.Server.Version}}' 2>/dev/null || echo 'ausente')"

    if [[ "${1:-}" == "--json" ]]; then
        jq -n \
            --arg backend "kathara" \
            --arg expected "$KATHARA_VERSION_EXPECTED" \
            --arg detected "$kv" \
            --arg host_kernel "$host_kernel" \
            --arg docker "$docker_ver" \
            --arg lab_dir "$LAB_DIR" \
            '{
                backend: $backend,
                kathara_version_expected: $expected,
                kathara_version_detected: $detected,
                lab_dir: $lab_dir,
                host_kernel: $host_kernel,
                docker_version: $docker,
                primary_backend: "netkit",
                substituted_silently: false,
                isolation: {
                    privileged: false,
                    capabilities_added: [],
                    port_publishing: "none",
                    network: "bridge-interna-sem-egress"
                }
            }'
    else
        echo "backend=kathara (alternativo; primário=netkit) esperado=$KATHARA_VERSION_EXPECTED detectado=$kv"
        echo "host_kernel=$host_kernel docker=$docker_ver lab=$LAB_DIR"
    fi
}
