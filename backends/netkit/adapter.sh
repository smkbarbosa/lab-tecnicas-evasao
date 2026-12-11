#!/usr/bin/env bash
# backends/netkit/adapter.sh — backend primário: Netkit-JH 1.1.3 (User-mode Linux).
#
# Preserva o atendimento ao enunciado acadêmico: Netkit é o backend primário.
# Este arquivo só contém a tradução da interface comum para os comandos
# Netkit; a topologia (lab/) e os cenários são compartilhados com o Kathará.
#
# Assinaturas conforme manpages da versão 1.1.3:
#   vstart  MACHINE --ethN=DOMAIN ... [-M MEM] [--hostlab=DIR] [--hostwd=DIR]
#           [--filesystem=DISCO] [--tmux-detached]
#   vcommand -m MACHINE --timeout N --command "..."
#   vconnect -m MACHINE          vlist          vhalt -m MACHINE
#   vcrash  -m MACHINE           vclean

# shellcheck disable=SC2034
NETKIT_VERSION_PINNED="1.1.3"

_netkit_require() {
    if [[ -z "${NETKIT_HOME:-}" || ! -x "${NETKIT_HOME}/bin/vstart" ]]; then
        echo "ERRO: Netkit-JH não encontrado. Execute 'make install' (scripts/install.sh)." >&2
        return 1
    fi
}

_netkit_bin() { printf '%s/bin/%s' "$NETKIT_HOME" "$1"; }

# Diretório de execução: cópia da topologia DENTRO do sistema de arquivos do
# contêiner. Os arquivos .disk (camada copy-on-write do rootfs de cada VM) são
# criados aqui — nunca no bind mount do projeto, o que manteria o repositório
# limpo e evita I/O no sistema de arquivos do hospedeiro.
_netkit_rundir() { printf '%s' "${NK_RUN_DIR:-$HOME/lab-run}"; }

# Pré-requisitos de inicialização de uma máquina, lidos de lab.dep.
# Formato Netkit: "MAQUINA: pre_req1 pre_req2" — os pré-requisitos sobem ANTES.
_netkit_prereqs() { # <labdir> <machine>
    local labdir="$1" m="$2" line name
    [[ -f "$labdir/lab.dep" ]] || return 0
    while IFS= read -r line; do
        line="${line%%#*}"
        [[ "$line" == *:* ]] || continue
        name="${line%%:*}"
        name="${name//[[:space:]]/}"
        [[ "$name" == "$m" ]] || continue
        # shellcheck disable=SC2086
        printf '%s\n' ${line#*:}
        return 0
    done <"$labdir/lab.dep"
}

# leitura de lab.conf
#
# NÃO fazemos `source` de lab.conf: a sintaxe do Netkit inclui
# `maquina[mem]=64`, que o bash interpreta como acesso a array com índice
# aritmético (a palavra "mem" vira variável) e quebra sob `set -u`. Lemos o
# arquivo textualmente, aceitando apenas as chaves que o adaptador usa.
_netkit_lab_machines() { # <labdir>
    sed -n 's/^[[:space:]]*machines=//p' "$1/lab.conf" | head -1 \
        | sed 's/^"//; s/"$//; s/^'\''//; s/'\''$//'
}

_netkit_lab_value() { # <labdir> <chave literal, ex: attacker[mem]>
    awk -v k="$2" '
        { line=$0; sub(/#.*/, "", line) }
        index(line, k "=") == 1 {
            v = substr(line, length(k) + 2)
            gsub(/^[ \t"]+|[ \t"]+$/, "", v)
            print v
            exit
        }
    ' "$1/lab.conf"
}

_netkit_order() { # <labdir>
    local labdir="$1" m dep all out="" progress=1 ready
    local -A started=()
    all="$(_netkit_lab_machines "$labdir")"
    if [[ -z "$all" ]]; then
        echo "ERRO: lab.conf sem a chave 'machines=' em $labdir" >&2
        return 1
    fi
    while ((progress)); do
        progress=0
        for m in $all; do
            [[ -n "${started[$m]:-}" ]] && continue
            ready=1
            for dep in $(_netkit_prereqs "$labdir" "$m"); do
                [[ -n "${started[$dep]:-}" ]] || ready=0
            done
            if ((ready)); then
                out+="$m "
                started[$m]=1
                progress=1
            fi
        done
    done
    [[ -n "$out" ]] || return 1
    # SC2086 intencional: a lista de máquinas é separada em uma por linha.
    # shellcheck disable=SC2086
    printf '%s\n' $out
}

# Inicia uma máquina com tmux, em background (com con0=this o vstart roda em
# foreground e bloquearia o chamador — por isso o setsid/nohup).
_netkit_vstart() { # <rundir> <machine>
    local rundir="$1" m="$2" args=() i dom mem
    for i in $(seq 0 39); do
        dom="$(_netkit_lab_value "$rundir" "${m}[$i]")"
        [[ -z "$dom" ]] && continue
        args+=("--eth${i}=${dom}")
    done
    mem="$(_netkit_lab_value "$rundir" "${m}[mem]")"
    mem="${mem:-64}"
    setsid nohup "$(_netkit_bin vstart)" "$m" "${args[@]}" -M "$mem" \
        --hostlab="$rundir" --hostwd="$rundir" \
        --filesystem="$rundir/$m.disk" \
        --tmux-detached \
        >>"$rundir/vstart.log" 2>&1 </dev/null &
    return 0
}

# Aguarda a máquina responder no console (vcommand).
_netkit_wait_ready() { # <machine> [tentativas]
    local m="$1" tries="${2:-90}" i
    for ((i = 1; i <= tries; i++)); do
        if NK_EXEC_TIMEOUT=3 backend::exec "$m" "echo READY-$m" 2>/dev/null \
            | grep -q "READY-$m"; then
            return 0
        fi
        sleep 2
    done
    return 1
}

backend::name() { echo "netkit"; }

backend::start() {
    _netkit_require || return 1
    local rundir m
    rundir="$(_netkit_rundir)"

    # Já está tudo no ar? Então não reinicia (idempotência).
    local order ativas all_done=1
    if ! order="$(_netkit_order "$LAB_DIR")"; then
        echo "ERRO: não foi possível determinar a topologia a partir de $LAB_DIR" >&2
        return 1
    fi
    ativas="$(backend::status 2>/dev/null | awk '{print $1}' | sort | tr '\n' ' ')"
    for m in $order; do
        grep -qw -- "$m" <<<"$ativas" || all_done=0
    done
    if ((all_done)); then
        echo "topologia já está ativa"
        return 0
    fi

    # Prepara o diretório de execução (cópia limpa da topologia)
    rm -rf "$rundir"
    mkdir -p "$rundir"
    cp -a "$LAB_DIR"/. "$rundir"/
    rm -f "$rundir"/*.disk
    : >"$rundir/vstart.log"

    for m in $order; do
        echo "  iniciando $m..."
        _netkit_vstart "$rundir" "$m" || return 1
    done

    for m in $order; do
        if ! _netkit_wait_ready "$m"; then
            echo "ERRO: máquina '$m' não respondeu no console (timeout)." >&2
            echo "      log: $rundir/vstart.log" >&2
            return 1
        fi
        echo "  $m pronta"
    done
    return 0
}

backend::stop() {
    _netkit_require || return 1
    local m
    local machines_list
    machines_list="$(_netkit_order "$(_netkit_rundir)" 2>/dev/null || echo '')"
    [[ -z "$machines_list" ]] && machines_list="attacker firewall target"

    for m in $machines_list; do
        if [[ "${1:-}" == "--force" ]]; then
            "$(_netkit_bin vcrash)" -m "$m" >/dev/null 2>&1 || true
        else
            "$(_netkit_bin vhalt)" -m "$m" >/dev/null 2>&1 || true
        fi
    done
    # Encerra eventuais VMs remanescentes e remove hubs/sockets residuais.
    # Nunca toca em arquivos de evidência.
    "$(_netkit_bin vclean)" --remove-tunnels >/dev/null 2>&1 || true
    return 0
}

backend::status() {
    _netkit_require || return 1
    # vlist imprime uma tabela:
    #   USER   VHOST   PID   SIZE   INTERFACES
    # Filtramos linhas cujo usuário é o atual e cujo VHOST é uma máquina real.
    local user
    user="$(id -un)"
    "$(_netkit_bin vlist)" 2>/dev/null \
        | awk -v u="$user" 'NR>1 && $1==u && $2!="" {print $2, "ativa"}'
}

backend::console() {
    _netkit_require || return 1
    local machine="${1:?uso: backend::console <machine>}"
    # Sem --terminal: anexa ao terminal atual (headless/compatível com tmux)
    "$(_netkit_bin vconnect)" -m "$machine"
}

backend::exec() {
    _netkit_require || return 1
    local machine="${1:?uso: backend::exec <machine> <comando...>}"
    shift
    local cmd="$*"
    local timeout="${NK_EXEC_TIMEOUT:-10}"

    # Saída determinística — sem parsear o painel do tmux.
    #
    # O `vcommand` digita em um terminal tmux; sua saída é o CONTEÚDO VISÍVEL
    # do painel, que (a) inclui o eco do comando digitado e (b) pode conter
    # linhas de comandos ANTERIORES (scrollback). Isso já produziu falsos
    # positivos neste projeto.
    #
    # Solução: o próprio convidado grava a saída e o código de retorno em
    # arquivos sob /hosthome (o mecanismo de compartilhamento de arquivos do
    # Netkit, que corresponde ao $HOME do usuário DENTRO do contêiner onde este
    # adaptador roda). O adaptador então lê os arquivos localmente e devolve
    # exatamente a saída do comando, com o código de saída real.
    local nonce base guest_base rc_file
    nonce="nk-$$-${RANDOM}${RANDOM}-$(date +%s%N)"
    base="$HOME/.nk-exec"
    guest_base="/hosthome/.nk-exec"
    mkdir -p "$base"
    rc_file="$base/$nonce.rc"
    rm -f "$base/$nonce.out" "$rc_file"

    # Se o painel estiver em copy-mode (por exemplo após abrir os consoles
    # interativos com `make console`), as teclas enviadas por `vcommand` são
    # consumidas pelo modo de cópia e o comando NUNCA chega ao guest. Cancela
    # o modo antes de injetar; `-X cancel` é inofensivo fora do copy-mode.
    timeout 5 tmux -L netkit send-keys -t="$machine:netkit-vm.0" -X cancel \
        >/dev/null 2>&1 || true

    # O wrapper abaixo roda o comando do chamador entre chaves, redireciona
    # tudo para o arquivo de saída e só então grava o código de retorno
    # (garantindo que o .rc apareça depois de a saída estar completa).
    #
    # O `timeout` externo protege o harness contra um servidor tmux travado:
    # sem ele, um `send-keys` bloqueado congelaria a coleta de evidências.
    timeout --kill-after=2 $((timeout + 5)) "$(_netkit_bin vcommand)" \
        -m "$machine" --timeout 1 --command \
        "{ $cmd ; } >'$guest_base/$nonce.out' 2>&1; echo \$? >'$guest_base/$nonce.rc'" \
        >/dev/null 2>&1 || true

    # Espera o .rc aparecer (o comando pode demorar mais que o --timeout do
    # vcommand, que serve apenas para injetar o texto no terminal).
    local waited=0 step=1 max_tenths=$((timeout * 10))
    while [[ ! -f "$rc_file" ]]; do
        if ((waited >= max_tenths)); then
            echo "ERRO: comando não terminou em ${timeout}s na máquina '$machine'." >&2
            return 124
        fi
        sleep 0.1
        waited=$((waited + step))
    done

    [[ -f "$base/$nonce.out" ]] && cat "$base/$nonce.out"
    local rc
    rc="$(cat "$rc_file" 2>/dev/null || echo 1)"
    rm -f "$base/$nonce.out" "$rc_file"
    return "$rc"
}

backend::pcap_start() {
    _netkit_require || return 1
    local machine="${1:?}" iface="${2:?}" guest_file="${3:?}"
    # tcpdump roda DENTRO do guest; o arquivo é gravado em /hosthome, que
    # corresponde ao HOME do usuário no container (mecanismo de
    # compartilhamento de arquivos do Netkit), tornando-o visível no
    # diretório de evidências do projeto.
    backend::exec "$machine" \
        "nohup tcpdump -i $iface -s 0 -w $guest_file -U >/dev/null 2>&1 & echo started" \
        >/dev/null
}

backend::pcap_stop() {
    _netkit_require || return 1
    local machine="${1:?}"
    # Finaliza capturas ANTES de calcular hashes (requisito §7)
    backend::exec "$machine" "pkill -INT tcpdump; sleep 1; pgrep tcpdump || echo stopped" >/dev/null
}

backend::info() {
    _netkit_require
    local nk_ver host_kernel docker_ver image_digest
    nk_ver="$("$(_netkit_bin vstart)" --version 2>/dev/null | head -1 || echo 'desconhecida')"
    host_kernel="$(uname -r)"
    docker_ver="$(docker version --format '{{.Server.Version}}' 2>/dev/null || echo 'ausente')"
    image_digest="$(docker image inspect "${LAB_IMAGE:-netkit-firewall-lab:1.0.0}" \
        --format '{{index .RepoDigests 0}}' 2>/dev/null || echo 'n/d')"

    if [[ "${1:-}" == "--json" ]]; then
        jq -n \
            --arg backend "netkit" \
            --arg pinned "$NETKIT_VERSION_PINNED" \
            --arg detected "$nk_ver" \
            --arg host_kernel "$host_kernel" \
            --arg docker "$docker_ver" \
            --arg image_digest "$image_digest" \
            --arg netkit_home "${NETKIT_HOME:-n/d}" \
            --arg run_dir "$(_netkit_rundir)" \
            --arg con0 "${VM_CON0:-this}" \
            '{
                backend: $backend,
                netkit_version_pinned: $pinned,
                netkit_version_detected: $detected,
                netkit_home: $netkit_home,
                run_dir: $run_dir,
                console_mode: $con0,
                host_kernel: $host_kernel,
                docker_version: $docker,
                image_digest: $image_digest,
                isolation: {
                    privileged: false,
                    capabilities_added: [],
                    port_publishing: "none",
                    network: "bridge-interna-sem-egress"
                }
            }'
    else
        echo "backend=netkit pin=$NETKIT_VERSION_PINNED detectado=$nk_ver"
        echo "host_kernel=$host_kernel docker=$docker_ver image=$image_digest"
    fi
}
