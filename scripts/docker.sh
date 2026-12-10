#!/usr/bin/env bash
# scripts/docker.sh — wrapper do Docker.
#
# O grupo `docker` só é reconhecido em uma nova sessão de login; este wrapper
# usa `sg docker` quando o usuário é membro do grupo mas a sessão atual não o
# herdou, mantendo as demais chamadas idênticas a `docker ...`.
#
# Uso: scripts/docker.sh compose -f container/docker-compose.yml up -d

set -euo pipefail

if docker info >/dev/null 2>&1; then
    exec docker "$@"
fi

# Membro do grupo em /etc/group mas sem herança na sessão atual?
if getent group docker 2>/dev/null | awk -F: '{print $4}' | tr ',' '\n' | grep -qx "${USER:-$(id -un)}"; then
    printf -v cmd '%q ' docker "$@"
    if sg docker -c "docker info" </dev/null >/dev/null 2>&1; then
        exec sg docker -c "$cmd"
    fi
fi

echo "ERRO: sem acesso ao daemon Docker." >&2
echo "      Execute: sudo usermod -aG docker \"\$USER\" e relogue." >&2
exit 1
