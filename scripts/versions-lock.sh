#!/usr/bin/env bash
# scripts/versions-lock.sh — fixa versões e digests em container/versions.lock.
#
# Uso: scripts/versions-lock.sh

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

OUT="$ROOT/container/versions.lock"

{
    echo "# versions.lock — netkit-firewall-lab"
    echo "# Gerado em (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo
    echo "[base-image]"
    echo "ubuntu_24_04=$(grep -oE 'ubuntu@sha256:[a-f0-9]+' container/Dockerfile | head -1)"
    echo
    echo "[netkit]"
    echo "version=$(grep -oE 'NETKIT_VERSION=[0-9.]+' container/Dockerfile | head -1 | cut -d= -f2)"
    # Versões e checksums registrados DENTRO da imagem construída (fonte
    # imutável: não depende de arquivos locais do processo de instalação).
    "$ROOT/scripts/docker.sh" run --rm --entrypoint cat netkit-firewall-lab:1.0.0 \
        /opt/netkit-jh/VERSIONS.lock 2>/dev/null | sed 's/^/image /' || true
    if [[ -f "$ROOT/logs/netkit-1.1.3.sha256" ]]; then
        echo "# checksums oficiais (release-1.1.3.sha256):"
        sed 's/^/official /' "$ROOT/logs/netkit-1.1.3.sha256"
    fi
    echo
    echo "[docker]"
    echo "server=$("$ROOT/scripts/docker.sh" version --format '{{.Server.Version}}' 2>/dev/null || echo ausente)"
    echo "compose=$("$ROOT/scripts/docker.sh" compose version --short 2>/dev/null || echo ausente)"
    echo "image_id=$("$ROOT/scripts/docker.sh" image inspect netkit-firewall-lab:1.0.0 --format '{{.Id}}' 2>/dev/null || echo 'não construída')"
    echo "image_digest=$("$ROOT/scripts/docker.sh" image inspect netkit-firewall-lab:1.0.0 --format '{{index .RepoDigests 0}}' 2>/dev/null || echo 'n/d')"
    echo
    echo "[host]"
    echo "kernel=$(uname -r)"
    echo "distro=$(. /etc/os-release && echo "$PRETTY_NAME")"
    echo
    echo "[tools]"
    for t in bash tmux asciinema shellcheck bats tcpdump jq git make python3; do
        case "$t" in
            python3) v="$(python3 --version 2>&1 || true)" ;;
            bash) v="$(bash --version 2>/dev/null | head -1 || true)" ;;
            tmux) v="$(tmux -V 2>&1 || true)" ;;
            *) v="$("$t" --version 2>&1 | head -1 || true)" ;;
        esac
        echo "$t=$v"
    done
} >"$OUT"

echo "versions.lock gerado: $OUT"
