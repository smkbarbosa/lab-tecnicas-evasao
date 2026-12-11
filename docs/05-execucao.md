# 05 — Procedimentos de execução

Este documento descreve como executar o laboratório nos modos **automatizado**
e **interativo**, o encadeamento do `make demo` e o diagnóstico de falhas
conhecidas do ambiente containerizado.

## 1. Pré-requisitos

- Linux com Docker Engine e Docker Compose v2 (testado em Ubuntu 24.04/WSL2).
- Usuário no grupo `docker` (ou o wrapper `scripts/docker.sh`, que usa
  `sg docker` quando o grupo ainda não foi herdado pela sessão).
- `make`, `git`, `python3`, `jq`, `shellcheck`, `bats`, `asciinema` no
  hospedeiro para as etapas de QA (o `demo` também valida dentro do contêiner).
- **Nenhum** `sudo` é usado pelo laboratório após a preparação do ambiente.

## 2. Instalação (separada da execução)

```bash
make preflight    # diagnóstico do hospedeiro (somente leitura)
make install      # constrói container/Dockerfile (stage runtime)
make validate     # verifica comandos Netkit e ferramentas de QA
make test         # Bats unitários + configuração (sem o lab ativo)
```

A imagem instala o Netkit-JH 1.1.3 a partir dos artefatos oficiais, validando
`release-1.1.3.sha256`. O instalador é executado com `--no-packages`; as
dependências apt são declaradas no Dockerfile. Versões e digests ficam em
`container/versions.lock` (`make versions-lock`).

## 3. Inicialização da topologia

```bash
make start
```

Equivale a `docker compose up -d` seguido de `./scripts/backend.sh start`
**dentro do contêiner**. O adaptador Netkit:

1. copia `lab/` para `$HOME/lab-run` (fora do bind mount, para o COW `.disk`);
2. respeita a ordem de `lab.dep` (`firewall` depois de `attacker` e `target`);
3. inicia cada máquina com `vstart ... --tmux-detached`;
4. aguarda cada máquina responder via `vcommand` (espera condicionada, não
   `sleep` fixo);
5. considera a topologia pronta quando as três respondem.

Tempo observado: **≈ 80–90 s** no ambiente de referência. O tempo real é
registrado em `evidence/<RUN_ID>/boot-timing.json`.

## 4. Modo automatizado

```bash
make demo                 # RUN_ID = timestamp UTC
make demo RUN_ID=meu-run  # identificador explícito
```

O `scripts/demo.sh` executa, em ordem:

| Etapa | Ação |
|---|---|
| 1 | encerra contêiner/VM de sessões anteriores (`compose down`); evidências são preservadas |
| 2 | `preflight` do hospedeiro |
| 3 | build da imagem, se ausente |
| 4 | `compose up -d` (contêiner de execução) |
| 5 | validação dos comandos Netkit dentro do contêiner |
| 6 | ShellCheck |
| 7 | Bats unitários + configuração |
| 8 | cenários `baseline`, `anti-spoofing`, `icmp-inspection`, `hardening` |
| 9 | layout de consoles (`scripts/console.sh`) |
| 8 | Bats de integração |
| 9 | coleta (`collect-evidence.sh`) |
| 10 | verificação de integridade (`verify-evidence.sh`) |
| 11 | relatório derivado (`report.sh`) |
| 12 | layout de consoles (`scripts/console.sh`) — por último, para não interferir na injeção de comandos |
| 13 | encerramento controlado (`backend.sh stop` + `compose down`) |

A etapa 1 garante que o **baseline** rode sobre a política inicial recém-instalada
e não sobre um firewall que já recebeu hardening em uma sessão anterior. O
próprio `baseline.sh` também reaplica `/hostlab/firewall.startup`, de modo que
`make baseline RUN_ID=...` isolado seja determinístico.

Cada cenário é gravado individualmente por `scripts/run-scenario.sh`:

```
asciinema rec -c 'bash tools/scenarios/<cenario>.sh; echo $? > ...exit' \
  evidence/<RUN_ID>/<cenario>.cast
```

O código de saída real é preservado em `<cenario>.exit` e `<cenario>.rc`.
Uma falha em qualquer cenário **não** apaga evidências e **não** é ocultada:
o `demo` termina com código ≠ 0 e o resumo lista as etapas com falha.

## 5. Modo interativo

```bash
make record               # grava a sessão interativa em interactive.cast
make console              # anexa ao layout com os três consoles
```

- `scripts/console.sh` cria a janela `machines` na sessão tmux `lab`, com três
  painéis (`vconnect -m attacker|firewall|target`).
- `scripts/record.sh interactive` grava a sessão tmux com asciinema.
- Para sair do tmux sem encerrar a gravação: `Ctrl-b`, depois `d`.
- A gravação é salva em `evidence/<RUN_ID>/interactive.cast` e **não** é
  enviada automaticamente para nenhum serviço.

## 6. Execução de um cenário isolado

```bash
make baseline RUN_ID=ensaio
make anti-spoofing RUN_ID=ensaio
make icmp-inspection RUN_ID=ensaio
make hardening RUN_ID=ensaio
```

Depois:

```bash
make collect RUN_ID=ensaio
make verify  RUN_ID=ensaio
make report  RUN_ID=ensaio
```

## 7. Códigos de saída

| Código | Significado |
|---|---|
| 0 | execução concluída; nenhum erro operacional |
| 1 | falha de execução ou etapa com erro (ver resumo) |
| 2 | uso incorreto de um script |
| 3 | pré-condição não atendida (topologia indisponível) — **nunca** vira PASS |
| 124 | timeout de uma operação de console/execução |

## 8. Diagnóstico de falhas conhecidas

| Sintoma | Causa | Correção |
|---|---|---|
| Boot do guest trava após as checagens do UML | `VM_CON0=pty` sem leitor de terminal | usar `VM_CON0=this` em `~/.netkit/netkit.conf` (padrão da imagem) |
| Kernel UML aborta com `/dev/shm must be not mounted noexec` | `/dev/shm` do Docker é `noexec` | montagem `tmpfs` do compose com `exec` (desvio documentado) |
| `Bus error ... /dev/shm ... ran out of space` | `/dev/shm` pequeno para 3 VMs | `size=512m` no `tmpfs` do compose |
| `.disk ... Permission denied` | UID do contêiner ≠ UID do hospedeiro | `labuser` com UID/GID 1000 na imagem |
| `python3` morto no alvo (log vazio) | OOM no guest ou `KillMode=control-group` | `target[mem]=128` e serviço via `systemd-run` |
| `vcommand` retorna saída antiga/eco | painel tmux tem scrollback | `backend::exec` grava saída em `/hosthome/.nk-exec` |
| `asciinema: unrecognized arguments` | CLI antiga (`--output`) | usar `-c` e arquivo posicional (asciinema 2.4) |

## 9. Encerramento e limpeza

```bash
make stop
```

Executa `backend.sh stop` (encerramento das VMs e `vclean`) e
`docker compose down --remove-orphans`. Os arquivos COW, sockets de hub e
sessões tmux vivem dentro do contêiner e são descartados com ele. As
evidências ficam no bind mount do projeto e **sobrevivem** ao encerramento.
