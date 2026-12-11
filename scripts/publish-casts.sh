#!/usr/bin/env bash
# scripts/publish-casts.sh — publica gravações Asciinema curadas em docs/casts/<run_id>.
#
# Uso: scripts/publish-casts.sh <run_id>
#
# As evidências brutas permanecem fora do Git. Este script é a ÚNICA forma
# permitida de levar gravações para o site: copia apenas *.cast, verifica o
# formato, aplica uma revisão de conteúdo (recusa padrões sensíveis) e registra
# os hashes no manifesto da publicação.
#
# Decisão editorial: publicar é uma escolha explícita do autor, nunca automática.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

RUN_ID="${1:?uso: scripts/publish-casts.sh <run_id>}"
SRC="$ROOT/evidence/$RUN_ID"
DST="$ROOT/docs/casts/$RUN_ID"

if [ ! -d "$SRC" ]; then
    echo "erro: evidência não encontrada: $SRC" >&2
    exit 1
fi

shopt -s nullglob
casts=("$SRC"/*.cast)
if [ "${#casts[@]}" -eq 0 ]; then
    echo "erro: nenhuma gravação (.cast) em $SRC" >&2
    exit 1
fi

mkdir -p "$DST"

echo "==> Publicando gravações de $RUN_ID em docs/casts/$RUN_ID"

# Padrões recusados: caminhos do hospedeiro, credenciais e conteúdo pessoal.
DENIED='(/home/|/root/|BEGIN [A-Z ]*PRIVATE KEY|password[[:space:]]*=|api[_-]?key|token[[:space:]]*=|[[:alnum:]._%+-]+@[[:alnum:].-]+\.[[:alpha:]]{2,})'

published=()
for f in "${casts[@]}"; do
    name="$(basename "$f")"

    # 1. formato Asciinema 2 (JSON Lines com cabeçalho)
    if ! python3 - "$f" <<'PY'
import json, sys
lines = open(sys.argv[1], encoding='utf-8').read().splitlines()
if not lines:
    sys.exit('arquivo vazio')
header = json.loads(lines[0])
if header.get('version') != 2:
    sys.exit('versão de cast inesperada')
for line in lines[1:]:
    t, kind, _ = json.loads(line)
    if kind not in ('o', 'i', 'r'):
        sys.exit('evento inválido')
PY
    then
        echo "erro: $name não é uma gravação Asciinema v2 válida" >&2
        exit 1
    fi

    # 2. revisão de conteúdo (recusa silenciosa? não: falha alto)
    if grep -qE "$DENIED" "$f"; then
        echo "erro: $name contém padrão sensível; revise antes de publicar:" >&2
        grep -nE "$DENIED" "$f" >&2
        exit 1
    fi

    cp -f "$f" "$DST/$name"
    published+=("$name")
    echo "    publicado: docs/casts/$RUN_ID/$name"
done

# 3. manifesto da publicação (hash + duração + título original)
{
    echo '{'
    printf '  "run_id": "%s",\n' "$RUN_ID"
    printf '  "published_utc": "%s",\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf '  "source": "evidence/%s",\n' "$RUN_ID"
    printf '  "note": "Gravação curada para o site. Evidências completas permanecem fora do Git.",\n'
    printf '  "casts": {\n'
    first=1
    for f in "${casts[@]}"; do
        name="$(basename "$f")"
        sha="$(sha256sum "$f" | awk '{print $1}')"
        dur="$(python3 - "$f" <<'PY'
import json, sys
lines = open(sys.argv[1], encoding='utf-8').read().splitlines()
events = [json.loads(l) for l in lines[1:]]
print(f"{events[-1][0]:.2f}" if events else "0")
PY
)"
        title="$(python3 - "$f" <<'PY'
import json, sys
print(json.loads(open(sys.argv[1], encoding='utf-8').readline()).get('title', ''))
PY
)"
        if [ "$first" -eq 0 ]; then echo ','; fi
        first=0
        printf '    "%s": {"sha256": "%s", "duration_s": %s, "title": "%s"}' \
            "$name" "$sha" "$dur" "$title"
    done
    printf '\n  }\n}\n'
} >"$DST/manifest.json"

echo "    manifesto: docs/casts/$RUN_ID/manifest.json"
echo "==> Publicação concluída (${#published[@]} gravações)."
