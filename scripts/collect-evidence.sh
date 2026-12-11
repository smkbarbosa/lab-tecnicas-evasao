#!/usr/bin/env bash
# scripts/collect-evidence.sh — coleta e preservação de evidências (§7).
#
# Uso: scripts/collect-evidence.sh <run_id>
#
# Ordem operacional (importante para a integridade):
#   1. encerra capturas pendentes (tcpdump) ANTES de calcular hashes
#   2. consolida metadados do ambiente (backend, Docker, digest, kernels,
#      isolamento, tempo de boot, memória, commit Git)
#   3. mescla resultados da matriz experimental (results.csv/results.json)
#   4. gera relatório derivado (report.md)
#   5. gera evidence-manifest.json (por artefato: máquina, cenário, data,
#      tamanho, SHA-256)
#   6. gera SHA256SUMS (cobre tudo, exceto ele mesmo)

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

RUN_ID="${1:?uso: collect-evidence.sh <run_id>}"
EV="$ROOT/evidence/$RUN_ID"
mkdir -p "$EV"

echo "==> Coletando evidências de $RUN_ID"

# ---------------------------------------------------------------------------
# 1. Finaliza capturas pendentes ANTES dos hashes
# ---------------------------------------------------------------------------
echo "    encerrando capturas pendentes (tcpdump)"
for m in attacker firewall target; do
    ./scripts/docker.sh compose -f container/docker-compose.yml exec -T lab \
        ./scripts/backend.sh pcap_stop "$m" >/dev/null 2>&1 || true
done

# ---------------------------------------------------------------------------
# 2. Metadados do ambiente
# ---------------------------------------------------------------------------
echo "    metadados do ambiente"
./scripts/preflight.sh --json >"$EV/ambiente-hospedeiro.json" 2>/dev/null || true

DOCKER_SERVER="$(./scripts/docker.sh version --format '{{.Server.Version}}' 2>/dev/null || echo 'ausente')"
IMAGE_ID="$(./scripts/docker.sh image inspect netkit-firewall-lab:1.0.0 --format '{{.Id}}' 2>/dev/null || echo 'n/d')"
IMAGE_DIGEST="$(./scripts/docker.sh image inspect netkit-firewall-lab:1.0.0 --format '{{index .RepoDigests 0}}' 2>/dev/null || echo 'n/d')"
COMPOSE_IMAGE="$(./scripts/docker.sh compose -f container/docker-compose.yml images -q lab 2>/dev/null || echo '')"

# Configuração de isolamento (lida do contêiner real em execução)
ISOLATION_JSON="$(./scripts/docker.sh inspect netkit-firewall-lab \
    --format '{{.HostConfig.Privileged}}|{{.HostConfig.CapAdd}}|{{.HostConfig.CapDrop}}|{{.HostConfig.SecurityOpt}}|{{.HostConfig.PortBindings}}' \
    2>/dev/null || echo 'não-iniciado|||')"

# Kernel experimental (UML) + versão do Netkit dentro do contêiner
NETKIT_INFO="$(./scripts/docker.sh compose -f container/docker-compose.yml exec -T lab \
    /opt/netkit-jh/bin/vstart --version 2>/dev/null || echo 'n/d')"

# Memória consumida pelo contêiner
MEM_USAGE="$(./scripts/docker.sh stats --no-stream --format '{{.MemUsage}}' netkit-firewall-lab 2>/dev/null || echo 'n/d')"

GIT_COMMIT="$(git rev-parse --verify HEAD 2>/dev/null || true)"
GIT_COMMIT="${GIT_COMMIT:-sem-commits}"
GIT_STATUS="$(git status --porcelain 2>/dev/null | wc -l | tr -d ' ')"

BOOT_JSON="{}"
[[ -f "$EV/boot-timing.json" ]] && BOOT_JSON="$(cat "$EV/boot-timing.json")"

jq -n \
    --arg run_id "$RUN_ID" \
    --arg collected_utc "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --arg backend "${BACKEND:-netkit}" \
    --arg docker_version "$DOCKER_SERVER" \
    --arg image_id "$IMAGE_ID" \
    --arg image_digest "$IMAGE_DIGEST" \
    --arg compose_image "$COMPOSE_IMAGE" \
    --arg host_kernel "$(uname -r)" \
    --arg netkit_info "$NETKIT_INFO" \
    --arg isolation_raw "$ISOLATION_JSON" \
    --arg mem_usage "$MEM_USAGE" \
    --arg git_commit "$GIT_COMMIT" \
    --argjson git_dirty "$GIT_STATUS" \
    --argjson boot "$BOOT_JSON" \
    '{
        run_id: $run_id,
        collected_utc: $collected_utc,
        backend: $backend,
        docker_version: $docker_version,
        image_id: $image_id,
        image_digest: $image_digest,
        host_kernel: $host_kernel,
        experimental_kernel: ($netkit_info | split("\n") | map(select(length>0))),
        isolation_raw: $isolation_raw,
        container_memory: $mem_usage,
        git_commit: $git_commit,
        git_dirty_files: $git_dirty,
        boot: $boot
    }' >"$EV/ambiente-manifest.json"

# ---------------------------------------------------------------------------
# 3. Resultados da matriz experimental
# ---------------------------------------------------------------------------
echo "    consolidando matriz experimental"
RESULTS_CSV="$EV/results.csv"
echo "scenario,id,test,expected,observed,status,evidence,justification,timestamp_utc" \
    >"$RESULTS_CSV"
for f in baseline anti-spoofing icmp-inspection hardening; do
    src="$EV/$f.results.csv"
    if [[ -f "$src" ]]; then
        tail -n +2 "$src" >>"$RESULTS_CSV"
    fi
done

python3 - "$RESULTS_CSV" "$EV/results.json" <<'PY'
import csv, json, sys
src, dst = sys.argv[1], sys.argv[2]
with open(src, newline="", encoding="utf-8") as fh:
    rows = list(csv.DictReader(fh))
with open(dst, "w", encoding="utf-8") as fh:
    json.dump({"run_id": dst.split("/")[-2], "results": rows}, fh, ensure_ascii=False, indent=2)
print(f"{len(rows)} linhas da matriz consolidadas")
PY

# ---------------------------------------------------------------------------
# 4. (Relatório derivado é gerado DEPOIS da verificação — ver scripts/report.sh)
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# 5. Manifesto (por artefato)
# ---------------------------------------------------------------------------
echo "    gerando evidence-manifest.json"

# Associação heurística máquina/cenário a partir do nome do arquivo
classify() { # classify <nome> -> "maquina|cenario"
    local f="$1" machine="host" scenario="compartilhado"
    # Cenário (padrões mais específicos primeiro)
    case "$f" in
        *.cast) scenario="gravacao" ;;
        spoof-*|rp_filter-*|dmesg-spoof*|analise-anti-spoofing*) scenario="anti-spoofing" ;;
        icmp-*|tcp-comparativo*|dmesg-descartes*|analise-icmp-conceitual*) scenario="icmp-inspection" ;;
        *-pos.txt|sysctl-final*|iptables-final*|dmesg-pos-hardening*|admin-servicos*) scenario="hardening" ;;
        iptables-inicial*|sysctl-inicial*|servico-interno*|http-firewall*|conectividade-legitima*|tcp-nao-autorizado.txt|interfaces-rotas-*) scenario="baseline" ;;
        *.pcap) scenario="captura" ;;
    esac
    # Máquina de origem
    case "$f" in
        *attacker*) machine="attacker" ;;
        *firewall*) machine="firewall" ;;
        *target*) machine="target" ;;
    esac
    printf '%s|%s' "$machine" "$scenario"
}

MANIFEST="$EV/evidence-manifest.json"
{
    echo '{'
    printf '  "run_id": "%s",\n' "$RUN_ID"
    printf '  "generated_utc": "%s",\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf '  "environment": '
    if [[ -f "$EV/ambiente-manifest.json" ]]; then
        cat "$EV/ambiente-manifest.json"
    else
        echo '{}'
    fi
    printf ',\n  "artifacts": [\n'
    first=1
    # shellcheck disable=SC2012
    while IFS= read -r file; do
        base="$(basename "$file")"
        # Relatórios derivados ficam SEPARADOS dos artefatos originais
        case "$base" in
            evidence-manifest.json|SHA256SUMS|report.md|integrity-check.txt) continue ;;
        esac
        size="$(stat -c %s "$file")"
        hash="$(sha256sum "$file" | awk '{print $1}')"
        mtime="$(date -u -r "$file" +%Y-%m-%dT%H:%M:%SZ)"
        IFS='|' read -r machine scenario <<<"$(classify "$base")"
        ((first)) || echo ','
        first=0
        printf '    {"filename": "%s", "run_id": "%s", "origin_machine": "%s", "scenario": "%s", "collected_utc": "%s", "size_bytes": %s, "sha256": "%s"}' \
            "$base" "$RUN_ID" "$machine" "$scenario" "$mtime" "$size" "$hash"
    done < <(find "$EV" -maxdepth 1 -type f | sort)
    printf '\n  ]\n}\n'
} >"$MANIFEST"

# ---------------------------------------------------------------------------
# 6. SHA256SUMS
# ---------------------------------------------------------------------------
echo "    gerando SHA256SUMS"
(
    cd "$EV"
    # SHA256SUMS cobre os artefatos originais + o manifesto, mas NÃO os
    # relatórios derivados (report.md, integrity-check.txt) nem ele mesmo
    find . -maxdepth 1 -type f \
        ! -name 'SHA256SUMS' \
        ! -name 'report.md' \
        ! -name 'integrity-check.txt' \
        -printf '%P\n' | sort | xargs sha256sum >SHA256SUMS
)

COUNT="$(find "$EV" -maxdepth 1 -type f | wc -l | tr -d ' ')"
echo "==> Coleta concluída: $COUNT arquivos em evidence/$RUN_ID"
echo "    manifest: evidence/$RUN_ID/evidence-manifest.json"
echo "    verificação: make verify RUN_ID=$RUN_ID"
