#!/usr/bin/env bash
# scripts/report.sh — gera report.md (relatório derivado) e a matriz experimental.
#
# Uso: scripts/report.sh <run_id>
#
# Regras:
#   - resultados ESPERADOS nunca são apresentados como OBSERVADOS
#   - status vêm exclusivamente de results.csv (gerado pelos cenários)
#   - EXP-07 deriva da verificação de integridade (integrity-check.txt)

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN_ID="${1:?uso: report.sh <run_id>}"
EV="$ROOT/evidence/$RUN_ID"

[[ -f "$EV/results.csv" ]] || { echo "ERRO: results.csv ausente em evidence/$RUN_ID" >&2; exit 2; }

python3 - "$EV" "$RUN_ID" <<'PY'
import csv, json, os, sys, datetime

ev, run_id = sys.argv[1], sys.argv[2]
rows = list(csv.DictReader(open(os.path.join(ev, "results.csv"), encoding="utf-8")))

env = {}
p = os.path.join(ev, "ambiente-manifest.json")
if os.path.exists(p):
    env = json.load(open(p, encoding="utf-8"))

integrity_path = os.path.join(ev, "integrity-check.txt")
integrity = None
if os.path.exists(integrity_path):
    txt = open(integrity_path, encoding="utf-8").read()
    integrity = "PASS" if "Resultado: **PASS**" in txt else "FAIL"

def find(id_, phases):
    for r in rows:
        if r["id"] == id_ and r["scenario"] in phases:
            return r
    return None

INITIAL = ("baseline", "anti-spoofing", "icmp-inspection")
POST = ("hardening",)

MATRIX = [
    ("EXP-01", "Serviço HTTP a partir do firewall"),
    ("EXP-02", "TCP externo não autorizado"),
    ("EXP-03", "Origem incompatível"),
    ("EXP-04", "ICMP externo convencional"),
    ("EXP-05", "ICMP com marcador sintético"),
    ("EXP-06", "Disponibilidade do serviço interno"),
    ("EXP-07", "Integridade das evidências"),
]

counts = {"PASS": 0, "FAIL": 0, "SKIP": 0, "BLOCKED": 0}
for r in rows:
    counts[r["status"]] = counts.get(r["status"], 0) + 1

lines = []
w = lines.append

w(f"# Relatório experimental — netkit-firewall-lab")
w("")
w(f"- **Execução (RUN_ID):** `{run_id}`")
w(f"- **Gerado em (UTC):** {datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')}")
w(f"- **Backend:** {env.get('backend', 'netkit')}")
w(f"- **Commit Git:** `{env.get('git_commit', 'n/d')}`"
  + (" *(há alterações não commitadas)*" if env.get("git_dirty_files") else ""))
w("")
w("## 1. Ambiente e versões")
w("")
w("| Item | Valor |")
w("|---|---|")
w(f"| Docker | {env.get('docker_version', 'n/d')} |")
w(f"| Imagem (digest) | `{env.get('image_digest', 'n/d')}` |")
w(f"| Kernel hospedeiro | `{env.get('host_kernel', 'n/d')}` |")
exp = env.get("experimental_kernel") or []
for line in exp:
    if ":" in line:
        k, v = line.split(":", 1)
        w(f"| {k.strip()} | {v.strip()} |")
boot = env.get("boot") or {}
if "boot_seconds" in boot:
    w(f"| Tempo de inicialização da topologia | {boot['boot_seconds']} s |")
w(f"| Consumo de memória do contêiner | {env.get('container_memory', 'n/d')} |")
w(f"| Isolamento | `{env.get('isolation_raw', 'n/d')}` |")
w("")
w("> O kernel experimental é o kernel **User-mode Linux** embarcado no Netkit-JH,")
w("> distinto do kernel do hospedeiro.")
w("")
w("## 2. Matriz experimental")
w("")
w("| ID | Teste | Inicial | Pós-hardening | Status final | Evidência |")
w("|---|---|---|---|---|---|")

for id_, test in MATRIX:
    if id_ == "EXP-07":
        st = integrity or "não verificado"
        w(f"| {id_} | {test} | Verificável | Verificável | **{st}** | `SHA256SUMS`, `integrity-check.txt` |")
        continue
    ini = find(id_, INITIAL)
    post = find(id_, POST)
    def cell(r):
        if not r:
            return "—"
        return f"{r['observed']} ({r['status']})"
    final = post["status"] if post else (ini["status"] if ini else "—")
    evid = "; ".join(sorted({
        x for x in [ini and ini["evidence"], post and post["evidence"]] if x
    }))
    w(f"| {id_} | {test} | {cell(ini)} | {cell(post)} | **{final}** | {evid or '—'} |")

w("")
w("### Resultados detalhados")
w("")
w("| Cenário | ID | Esperado | Observado | Status | Justificativa | Horário (UTC) |")
w("|---|---|---|---|---|---|---|")
for r in rows:
    w(f"| {r['scenario']} | {r['id']} | {r['expected']} | {r['observed']} | "
      f"**{r['status']}** | {r['justification']} | {r['timestamp_utc']} |")

w("")
w(f"**Totais:** PASS={counts.get('PASS',0)} · FAIL={counts.get('FAIL',0)} · "
  f"SKIP={counts.get('SKIP',0)} · BLOCKED={counts.get('BLOCKED',0)}")
w("")
w("> Status `BLOCKED` indica incompatibilidade ambiental e **nunca** é")
w("> considerado aprovação. `FAIL` indica resultado observado divergente do")
w("> esperado. Nenhum resultado foi fabricado.")
w("")
w("## 3. Limitações e ameaças à validade")
w("")
w("- **Ambiente containerizado:** o Netkit-JH executa User-mode Linux dentro")
w("  de um contêiner com `cap_drop: ALL` e seccomp em modo filtro; restrições")
w("  observadas estão documentadas em `docs/08-poc-docker.md`.")
w("- **Escala:** uma única topologia com três máquinas e um conjunto de")
w("  cenários — resultados não são generalizáveis a outras configurações.")
w("- **Ferramentas de medição:** tempos de boot e consumo de memória variam")
w("  conforme a carga do hospedeiro (WSL2).")
w("- **Ataque simulado:** apenas tráfego sintético dentro dos espaços")
w("  10.10.0.0/24 e 10.20.0.0/24; nenhum sistema real foi testado.")
w("")
w("## 4. Reprodução")
w("")
w("```bash")
w("git clone <repositorio> && cd lab-seg")
w("make install        # constroi a imagem (instala Netkit-JH 1.1.3 com checksums)")
w("make demo           # executa todos os cenários e coleta evidências")
w("make verify RUN_ID=<id>")
w("```")
w("")
w("Cada execução gera `evidence/<RUN_ID>/` com gravações `.cast`, capturas")
w("`.pcap`, regras, contadores, metadados, `results.csv/json`,")
w("`evidence-manifest.json` e `SHA256SUMS`.")
w("")
w("## 5. Referências")
w("")
w("- Netkit-JH Docs 1.1.3 — https://netkit-jh.github.io/docs/")
w("- RFC 792 (ICMP) — https://www.rfc-editor.org/info/rfc792")
w("- RFC 3704 (BCP 38, anti-spoofing) — https://www.rfc-editor.org/info/rfc3704")
w("- RFC 9293 (TCP) — https://www.rfc-editor.org/info/rfc9293")
w("- NIST SP 800-41r1 — https://doi.org/10.6028/NIST.SP.800-41r1")
w("- MITRE ATT&CK T1572 (Protocol Tunneling) — https://attack.mitre.org/techniques/T1572/")
w("- ip-sysctl — https://docs.kernel.org/networking/ip-sysctl.html")
w("- Asciinema — https://docs.asciinema.org/")
w("")
w("## 6. Integridade das evidências")
w("")
if integrity == "PASS":
    w("- **EXP-07: PASS** — todos os artefatos conferem com `SHA256SUMS` e com")
    w("  `evidence-manifest.json` (ver `integrity-check.txt`).")
elif integrity == "FAIL":
    w("- **EXP-07: FAIL** — há artefatos ausentes ou divergentes.")
    w("  Detalhes em `integrity-check.txt`.")
else:
    w("- **EXP-07: não verificado** — execute `make verify RUN_ID=<id>`.")

open(os.path.join(ev, "report.md"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
print(f"report.md gerado ({len(rows)} resultados)")
PY
