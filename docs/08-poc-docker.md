# PoC — Compatibilidade Netkit-JH com Docker

- **Identificador:** `poc-20261210T012123Z`
- **Data (UTC):** 2026-12-10T01:25:53Z
- **Kernel hospedeiro:** `6.6.114.1-microsoft-standard-WSL2`
- **Docker:** 29.1.3
- **Imagem:** `netkit-firewall-lab@sha256:7bc2bcc742e219e37c4ae84d5207064c72fb031c4ccbe9f8ed67aafcb69d63c8`
- **Isolamento:** `cap_drop=ALL`, `no-new-privileges`, sem portas publicadas, rede interna, **sem** `--privileged`

## Resultado por etapa

| ID | Etapa | Status | Início (UTC) | Fim (UTC) | Detalhe |
|---|---|---|---|---|---|
| POC-01 | Imagem do laboratório disponível | **PASS** | 2026-12-10T01:21:25Z | 2026-12-10T01:21:25Z | — |
| POC-02 | Verificação das restrições do contêiner (seccomp, caps, sem privileged) | **PASS** | 2026-12-10T01:21:28Z | 2026-12-10T01:21:29Z | — |
| POC-03 | Comandos Netkit-JH instalados e executáveis | **PASS** | 2026-12-10T01:21:29Z | 2026-12-10T01:21:30Z | — |
| POC-04 | Inicialização de UMA máquina Netkit (User-mode Linux) | **FAIL** | 2026-12-10T01:21:30Z | 2026-12-10T01:23:32Z | exit=1 |
| POC-05 | Comunicação entre DUAS máquinas Netkit (hub virtual + ping) | **FAIL** | 2026-12-10T01:23:32Z | 2026-12-10T01:25:46Z | exit=1 |
| POC-06 | Acesso ao console das máquinas por tmux (vconnect/vcommand) | **FAIL** | 2026-12-10T01:25:46Z | 2026-12-10T01:25:48Z | exit=1 |
| POC-07 | Encerramento controlado e limpeza de recursos experimentais | **FAIL** | 2026-12-10T01:25:48Z | 2026-12-10T01:25:53Z | exit=1 |

## Resumo

- PASS: 3 · FAIL: 4 · BLOCKED: 0

## Incompatibilidades / restrições observadas

Ver `poc.log` e `poc-result.json` neste diretório de evidência para
o detalhamento. Se a execução segura não for possível, o backend
Netkit-JH é interrompido (status BLOCKED) e a limitação é publicada
em `docs/09-impedimentos.md`.

Evidências: `evidence/poc-20261210T012123Z/`
