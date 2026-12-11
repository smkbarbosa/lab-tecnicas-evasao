# 01 — Diagnóstico do ambiente (Fase 1)

Documento gerado a partir de `make preflight` (`scripts/preflight.sh`).
Reproduzível a qualquer momento; a saída JSON completa é coletada também em
`evidence/<RUN_ID>/ambiente-hospedeiro.json`.

## 1. Identificação do sistema

| Item | Valor observado |
|---|---|
| Distribuição | Ubuntu 24.04.1 LTS (Noble Numbat) |
| Arquitetura | x86_64 |
| Kernel hospedeiro | `6.6.114.1-microsoft-standard-WSL2` |
| Virtualização | `wsl` (detectado por `systemd-detect-virt`) |
| Ambiente WSL | **sim** (`/proc/version` contém `microsoft`) |
| Shell do usuário | `/usr/bin/zsh` |
| RAM total / disponível | 7769 MiB / 5795 MiB |
| Disco disponível | ≈ 945 GiB |
| Usuário | `samuel` (uid 1000), grupos incl. `sudo`, `netdev` — **sem execução como root** |

## 2. Requisitos de User-mode Linux

| Requisito | Status | Observação |
|---|---|---|
| `/dev/net/tun` | presente (`crw-rw-rw-`) | necessário apenas para domínios `tap` (não utilizados) |
| `max_user_namespaces` | 31037 | namespaces de usuário disponíveis |
| Seccomp no processo atual | modo 0 (disabled) | o contêiner sobe em **modo 2 (filtro)** — ver `docs/08-poc-docker.md` |
| Kernel do hospedeiro | 6.6.114 (WSL2) | o Netkit **não** usa o kernel do hospedeiro: o kernel UML embarcado (5.10.4) é distinto |

**Conclusão:** não há impedimento estrutural de kernel. O User-mode Linux do
Netkit é um processo de usuário comum; não exige módulos de kernel nem
virtualização aninhada.

## 3. Ferramentas

### Presentes (essenciais)
`bash`, `sh`, `make`, `git`, `curl`, `wget`, `sha256sum`, `tar`, `ip`, `ping`,
`tmux`, `python3`.

### Instaladas durante a preparação (via `apt`, executado pelo usuário)
`docker.io` 29.1.3, Docker Compose 2.40.3, `shellcheck` 0.9.0, `bats` 1.10.0,
`tcpdump` 4.99.4, `jq` 1.7.1, `asciinema` 2.4.0, `iptables` 1.8.10.

### Ausentes no hospedeiro (esperado no modelo containerizado)
`lstart`, `lhalt`, `linfo`, `vstart`, `vlist`, `vconnect`, `lrestart`,
`vclean`, `tmuxinator`.

> O Netkit-JH **não é instalado no hospedeiro**: ele vive dentro da imagem
> Docker (`/opt/netkit-jh`), o que elimina a necessidade de VM dedicada e
> mantém o hospedeiro limpo. O caminho nativo alternativo continua disponível
> em `scripts/install.sh` (`make install-native`).

## 4. Docker

| Item | Valor |
|---|---|
| Instalado | sim (`/usr/bin/docker`) |
| Versão do servidor | 29.1.3 |
| Compose | v2 (`docker compose` 2.40.3) |
| Acesso do usuário | grupo `docker` em `/etc/group`; a sessão atual não herda o grupo → wrapper `scripts/docker.sh` usa `sg docker` até o próximo login |
| Socket | `/var/run/docker.sock` |

## 5. WSL2 — implicações registradas

1. **Console gráfico indisponível** → Netkit configurado para tmux
   (`USE_TMUX=TRUE`, `TMUX_OPEN_TERMS=FALSE`, `VM_CON0=this`), sem `xterm`.
2. **`/dev/net/tun` disponível**, mas **não é utilizado**: o laboratório não
   declara domínios `tap`, então não há criação de interfaces TAP no
   hospedeiro nem regras `iptables` no hospedeiro.
3. **Nenhuma alteração de firewall do hospedeiro** é necessária ou realizada:
   todas as regras Netfilter existem **dentro** da máquina virtual firewall.
4. O wrapper `scripts/docker.sh` contorna a ausência de herança de grupo na
   sessão sem exigir relogin.

## 6. Decisões decorrentes do diagnóstico

| # | Decisão | Justificativa |
|---|---|---|
| D1 | Execução **containerizada** (Docker) como primária | elimina VM dedicada; hospedeiro WSL2 já suporta Docker |
| D2 | Netkit-JH **1.1.3** fixado | versão correspondente à documentação oficial versionada (docs/manpages/guia de tmux) |
| D3 | Instalação do Netkit **dentro da imagem**, com `--no-packages` | separa instalação de execução e evita `sudo` no build |
| D4 | Consoles via **tmux** (não xterm) | ambiente headless; evita dependência de X11 |
| D5 | Sem domínios `tap` | evita criação de TAP/iptables no hospedeiro (isenção de privilégio) |
| D6 | `cap_drop: ALL` + `no-new-privileges` + seccomp padrão | segurança por padrão; nenhuma capability é concedida |

## 7. Pendências conhecidas

- `tmuxinator` não instalado (opcional no enunciado).
- Instalação **nativa** do Netkit no hospedeiro não realizada por opção
  arquitetural (caminho alternativo mantido e documentado).
- Grupo `docker` só valerá em nova sessão de login (o wrapper cobre isso).
