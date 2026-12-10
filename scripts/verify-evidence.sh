#!/usr/bin/env bash
# scripts/verify-evidence.sh — verificação de integridade das evidências (§7/EXP-07).
#
# Uso: scripts/verify-evidence.sh <run_id>
#
# 1. Confere cada linha de SHA256SUMS (sha256sum -c)
# 2. Confere cada artefato do evidence-manifest.json contra o hash recalculado
# 3. Registra o resultado em integrity-check.txt (relatório derivado)

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN_ID="${1:?uso: verify-evidence.sh <run_id>}"
EV="$ROOT/evidence/$RUN_ID"

[[ -d "$EV" ]] || { echo "ERRO: evidência inexistente: evidence/$RUN_ID" >&2; exit 2; }
[[ -f "$EV/SHA256SUMS" ]] || { echo "ERRO: SHA256SUMS ausente (rode make collect)" >&2; exit 2; }

cd "$EV" || exit 1
STATUS=0
OUT="integrity-check.txt"

{
    echo "# Verificação de integridade — run $RUN_ID"
    echo
    echo "- Verificado em (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "- Método: SHA-256 (sha256sum -c) + recálculo independente do manifesto"
    echo
    echo "## sha256sum -c SHA256SUMS"
    echo
    echo '```'
    sha256sum -c SHA256SUMS 2>&1 || STATUS=1
    echo '```'
    echo
    echo "## Conferência do evidence-manifest.json"
    echo
    echo '```'
    if [[ -f evidence-manifest.json ]]; then
        mismatch=0
        while IFS=$'\t' read -r fname fhash; do
            if [[ ! -f "$fname" ]]; then
                echo "AUSENTE: $fname"
                mismatch=1
                continue
            fi
            actual="$(sha256sum "$fname" | awk '{print $1}')"
            if [[ "$actual" == "$fhash" ]]; then
                echo "OK: $fname"
            else
                echo "DIVERGENTE: $fname (manifesto=$fhash recalculado=$actual)"
                mismatch=1
            fi
        done < <(jq -r '.artifacts[] | [.filename, .sha256] | @tsv' evidence-manifest.json)
        ((mismatch)) && STATUS=1
    else
        echo "evidence-manifest.json ausente"
        STATUS=1
    fi
    echo '```'
    echo
    if ((STATUS == 0)); then
        echo "## Resultado: **PASS** — todos os artefatos íntegros."
    else
        echo "## Resultado: **FAIL** — artefatos ausentes ou com hash divergente."
    fi
} >"$OUT"

echo "Verificação: $(grep '^## Resultado' "$OUT")"
echo "Detalhes: evidence/$RUN_ID/$OUT"
exit "$STATUS"
