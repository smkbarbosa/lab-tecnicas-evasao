# PoC — Compatibilidade Netkit-JH com Docker

- **Identificador:** `poc-20261211T010817Z`
- **Data (UTC):** 2026-12-11T01:12:11Z
- **Kernel hospedeiro:** `6.6.114.1-microsoft-standard-WSL2`
- **Docker:** 29.1.3
- **Imagem:** `netkit-firewall-lab@sha256:741ff98f23222fdaf471eadb1fe9dca7df085a7a6bfeb8c05e81f5fbe5facfe7`
- **Isolamento:** `cap_drop=ALL`, `no-new-privileges`, sem portas publicadas, rede interna, **sem** `--privileged`

## Resultado por etapa

| ID | Etapa | Status | Início (UTC) | Fim (UTC) | Detalhe |
|---|---|---|---|---|---|
| POC-01 | Imagem do laboratório disponível | **PASS** | 2026-12-11T01:08:19Z | 2026-12-11T01:08:19Z | — |
| POC-02 | Verificação das restrições do contêiner (seccomp, caps, sem privileged) | **PASS** | 2026-12-11T01:08:22Z | 2026-12-11T01:08:23Z | — |
| POC-03 | Comandos Netkit-JH instalados e executáveis | **PASS** | 2026-12-11T01:08:23Z | 2026-12-11T01:08:24Z | — |
| POC-04 | Inicialização de UMA máquina Netkit (User-mode Linux) | **PASS** | 2026-12-11T01:08:24Z | 2026-12-11T01:09:23Z | — |
| POC-05 | Comunicação entre DUAS máquinas Netkit (hub virtual + ping) | **PASS** | 2026-12-11T01:09:23Z | 2026-12-11T01:10:28Z | — |
| POC-06 | Acesso ao console das máquinas por tmux (vconnect/vcommand) | **PASS** | 2026-12-11T01:10:28Z | 2026-12-11T01:10:35Z | — |
| POC-07 | Encerramento controlado e limpeza de recursos experimentais | **PASS** | 2026-12-11T01:10:35Z | 2026-12-11T01:12:11Z | — |

## Resumo

- PASS: 7 · FAIL: 0 · BLOCKED: 0

## Incompatibilidades / restrições observadas

Nenhuma incompatibilidade impeditiva identificada nas etapas acima.
Restrições mantidas (e não relaxadas): seccomp padrão do Docker,
`cap_drop: ALL`, `no-new-privileges`, sem publicação de portas.

Evidências: `evidence/poc-20261211T010817Z/`

## Desvios de compatibilidade adotados (documentados)

| # | Desvio | Justificativa |
|---|---|---|
| 1 | `tmpfs` em `/dev/shm` com `exec`, `nosuid`, `nodev`, `size=512m` | o Docker monta `/dev/shm` como `noexec` e o kernel UML exige execução; 512 MB evitam `Bus error` com três VMs |
| 2 | `uml-utilities` instalado no stage de runtime | fornece `uml_switch`, o hub virtual; sem ele o `vstart` aguarda o socket indefinidamente |
| 3 | `VM_CON0=this` em `~/.netkit/netkit.conf` | com `pty` o console cai em um pseudo-terminal sem leitor e o boot trava |
| 4 | `labuser` com UID/GID 1000 | os arquivos `.disk` e as evidências são gravados no bind mount com o UID do hospedeiro |
| 5 | alvo com `mem=128` e serviço via `systemd-run` | evita OOM no guest e o `KillMode=control-group` da unit de startup |
| 6 | `vstart` destacado com `setsid nohup ... &` | com `con0=this` o `vstart` roda em foreground e bloquearia o `docker exec` |
| 7 | `vhalt`/`vcrash` recebem o ID **posicional** | assinatura da 1.1.3 (`vhalt [opções] MACHINE-ID...`); `-m` não existe |

O aviso `Using tmux with con0=this is currently unsupported` é um falso
positivo do `vstart` 1.1.3 (teste com `&` em vez de `&&`); o modo é usado com
sucesso em todas as etapas acima.
