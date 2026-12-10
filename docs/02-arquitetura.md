# 02 — Arquitetura: backends intercambiáveis e containerização

## 1. Princípio

O **backend** é o mecanismo de execução das máquinas virtuais. A **topologia**,
os **cenários experimentais** e os **critérios de avaliação** são únicos e
compartilhados:

```
                 ┌──────────────────────────────────────────┐
                 │  lab/  (lab.conf, lab.dep, *.startup)    │  ← único
                 │  tools/scenarios/  (cenários + matriz)   │  ← único
                 └────────────────┬─────────────────────────┘
                                  │
                    backends/common.sh  (contrato)
                                  │
              ┌───────────────────┴───────────────────┐
              │                                       │
     backends/netkit/adapter.sh            backends/kathara/adapter.sh
     BACKEND=netkit  (PRIMÁRIO)            BACKEND=kathara (alternativo)
     Netkit-JH 1.1.3 + UML                 containers Docker
```

## 2. Contrato do backend

Definido em `backends/common.sh`, validado por `tests/config/test_backends.bats`:

| Função | Semântica |
|---|---|
| `backend::name` | nome do backend ativo |
| `backend::start` / `stop [--force]` | inicialização / encerramento controlado |
| `backend::status` | lista máquinas ativas |
| `backend::console <m>` | anexa ao console |
| `backend::exec <m> <cmd>` | executa no guest e retorna a saída real |
| `backend::pcap_start` / `pcap_stop` | captura de rede no guest |
| `backend::info --json` | metadados para o manifesto |

Seleção por variável `BACKEND` (padrão `netkit`). Um backend inexistente ou
incompleto é **rejeitado com erro** — nunca há substituição silenciosa.

## 3. Adaptador Netkit (primário)

- `lstart -d lab/ --tmux-detached` para a topologia completa.
- `vcommand -m <m> --timeout N --command "..."` para execução nos consoles
  (mecanismo oficial `tmux send-keys` — é literalmente o console da VM).
- `vconnect -m <m>` para anexação manual.
- `lhalt` / `lcrash` + `vclean` para encerramento e limpeza.
- Assinaturas conferidas nas **manpages 1.1.3** (a 2.0.0 as alterou:
  `vcommand` posicional, `LAB_MACHINES`, `conhost`).

## 4. Containerização

### Separação instalação ∥ execução

`container/Dockerfile` possui dois stages:

1. **`install`** — baixa os artefatos oficiais, valida `release-1.1.3.sha256`,
   executa o instalador com `--no-packages` e instala em `/opt/netkit-jh`.
2. **`runtime`** — copia `/opt/netkit-jh`, instala apenas as dependências de
   execução/coleta, cria o usuário **não-root** `labuser` e inicia em tmux.

### Isolamento (nenhuma exceção automática)

| Controle | Valor |
|---|---|
| `--privileged` | **não utilizado** |
| `cap_drop` | `ALL` (nenhuma capability concedida) |
| `security_opt` | `no-new-privileges:true` |
| seccomp | perfil padrão do Docker (**modo filtro ativo**) |
| Portas publicadas | **nenhuma** (`ports: []`) |
| Rede | `internal: true` (sem rota de saída para a internet) |
| Dispositivos | nenhum (`/dev/net/tun` não exposto — sem domínios `tap`) |
| Volumes | apenas `..:/workspace` (projeto) e `../evidence` (evidências) |
| Usuário | `labuser` (não-root) |

> Se o PoC comprovar a necessidade de alguma capability, ela será adicionada
> **individualmente** e documentada em `docs/08-poc-docker.md`. Jamás
> `--privileged` ou desativação automática de mecanismos de segurança.

### Limpeza

`make stop` executa `lhalt`/`lcrash`, `vclean` e `docker compose down`.
Os arquivos COW (`.disk`), sockets de hub e sessões tmux vivem **dentro** do
contêiner, que é removido. As evidências ficam no volume do projeto e
**sobrevivem** à remoção dos contêineres.

### Sem alteração do hospedeiro

- Nenhuma regra de firewall do hospedeiro é criada ou modificada.
- Nenhum pacote é instalado no hospedeiro pelas rotinas do laboratório.
- Nenhuma conectividade externa é usada durante os experimentos (a rede do
  contêiner é `internal`; downloads ocorrem apenas no **build** da imagem).

## 5. Gravação

- **Automatizado:** `scripts/run-scenario.sh` executa `asciinema rec` dentro
  do contêiner, envolvendo o script do cenário → uma gravação `.cast` por
  cenário, com a saída real dos comandos nos guests.
- **Interativo:** `scripts/record.sh interactive` grava a sessão tmux com os
  consoles das três máquinas (layout criado por `scripts/console.sh`).
- Nenhuma gravação é enviada automaticamente para fora do laboratório.

## 6. Evidências

Fluxo em `scripts/collect-evidence.sh` ( ordem importa para a integridade):

1. encerra capturas (`tcpdump`) **antes** de qualquer hash;
2. coleta metadados (backend, Docker, digest, kernels, isolamento, boot,
   memória, commit Git);
3. mescla `results.csv` e converte em `results.json`;
4. gera `evidence-manifest.json` (por artefato: nome, run_id, máquina,
   cenário, data, tamanho, SHA-256);
5. gera `SHA256SUMS`.

Depois: `verify-evidence.sh` (confere `sha256sum -c` **e** o manifesto) e
`report.md` (relatório **derivado**, mantido separado dos originais).

## 7. Backend alternativo (Kathará)

`backends/kathara/adapter.sh` implementa o mesmo contrato usando a integração
nativa do Kathará com Docker, reaproveitando `lab.conf` e os `.startup` quando
compatíveis. Diferenças metodológicas (inicialização, nomes de interfaces,
roteamento, sysctl) são registradas em `docs/07-diferencas-backends.md`.

O Kathará **não substitui** o Netkit: é opt-in explícito via `BACKEND=kathara`.
