#!/usr/bin/env bash
# scripts/record.sh — gravação interativa com Asciinema (§6).
#
# Uso:
#   scripts/record.sh interactive <run_id>   # grava a sessão interativa do pesquisador
#   scripts/record.sh automated  <run_id>    # apenas informa (cenários já gravam sozinhos)
#
# A gravação ocorre DENTRO do contêiner (asciinema instalado na imagem).
# Nenhuma gravação é publicada automaticamente.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

MODE="${1:?uso: record.sh <interactive|automated> <run_id>}"
RUN_ID="${2:?uso: record.sh <interactive|automated> <run_id>}"
EV="$ROOT/evidence/$RUN_ID"
mkdir -p "$EV"

COMPOSE=(./scripts/docker.sh compose -f container/docker-compose.yml)

case "$MODE" in
    interactive)
        echo "==> Gravação interativa em evidence/$RUN_ID/interactive.cast"
        echo "    (encerra com: leader+q do tmux — padrão Ctrl+T, depois D para sair sem fechar)"
        # Garante container e consoles prontos
        "${COMPOSE[@]}" up -d >/dev/null
        "$ROOT/scripts/console.sh"
        # grava o que aparece na sessão tmux (console das três máquinas).
        # CLI do asciinema 2.4: o comando vai em -c e o arquivo é posicional.
        "${COMPOSE[@]}" exec -it lab bash -lc "
            asciinema rec \
                --title 'netkit-firewall-lab: sessão interativa ($RUN_ID)' \
                -c 'tmux attach -t lab' \
                '/workspace/evidence/$RUN_ID/interactive.cast'
        "
        echo "==> Gravação salva em evidence/$RUN_ID/interactive.cast"
        ;;
    automated)
        echo "==> Modo automatizado: cada cenário é gravado individualmente por"
        echo "    scripts/run-scenario.sh em evidence/$RUN_ID/<cenario>.cast"
        ;;
    *)
        echo "modo desconhecido: $MODE" >&2
        exit 2
        ;;
esac
