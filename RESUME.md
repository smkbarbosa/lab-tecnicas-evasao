# RESUME — netkit-firewall-lab

Última atualização: 2026-12-10 (pausa para troca de rede/local).

## Estado geral

O caminho crítico **Netkit-JH 1.1.3 dentro do Docker está funcionando de ponta a
ponta**: a topologia sobe com as três máquinas, o `vcommand` é confiável, os
cenários rodam sob `asciinema` e as evidências são gravadas no volume do
projeto. Falta fechar dois resultados da matriz, os testes de integração, a
coleta/relatório completos, parte da documentação e o commit inicial.

## Como retomar

```bash
cd /home/samuel/workspace/lab-seg

# 1. Subir o contêiner (necessário após desligar a máquina)
./scripts/docker.sh compose -f container/docker-compose.yml up -d

# 2. Subir a topologia (leva ~80–90 s)
./scripts/docker.sh exec netkit-firewall-lab ./scripts/backend.sh start

# 3. Conferir
./scripts/docker.sh exec netkit-firewall-lab ./scripts/backend.sh status

# 4. Rodar um cenário (host → contêiner, com gravação)
./scripts/run-scenario.sh baseline dev2

# 5. Execução completa
./scripts/demo.sh dev2
```

Lembretes de ambiente:
- Docker sempre via `./scripts/docker.sh` (wrapper com `sg docker`).
- `~/lab-run` e `~/.nk-exec` vivem **dentro do contêiner** e somem ao recriá-lo;
  é estado efêmero de execução, não evidência.
- Evidências ficam em `evidence/<RUN_ID>/` no hospedeiro (bind mount) e
  sobrevivem ao desligamento.
- Nunca usar `pkill -f "<literal>"`: casar o próprio comando mata o shell.
  Usar padrão com classe, ex. `"netkit-ker[n]el"`.
- O usuário `labuser` tem UID/GID **1000** (igual ao do hospedeiro), necessário
  para gravar em `lab/` e `evidence/`.

## O que foi corrigido nesta sessão (validado)

1. **Boot do guest**: `~/.netkit/netkit.conf` agora usa `VM_CON0=this` (não
   `pty`). Com `pty` o console cai em um pty sem leitor e o boot trava depois
   das checagens do UML. `USE_TMUX=TRUE` + `TMUX_OPEN_TERMS=FALSE` mantidos.
2. **UID/GID**: imagem cria `labuser` como 1000/1000 (remove `ubuntu`). Sem isso
   o `.disk` e as evidências eram negados por permissão.
3. **`/dev/shm`**: tmpfs do compose aumentado de 64m para **512m**. Com 64m,
   duas/três VMs simultâneas esgotavam o espaço e o kernel UML panicsava
   ("Bus error ... /dev/shm ... ran out of space").
4. **Dockerfile sem `# syntax=...`**: a diretiva obrigava baixar a imagem de
   frontend do BuildKit e falhava por TLS. Não é necessária.
5. **`lab.conf` não é mais `source`ado** pelo adaptador: `attacker[mem]=64` é
   interpretado pelo bash como índice aritmético e quebra sob `set -u`. Leitura
   textual via `_netkit_lab_value` / `_netkit_lab_machines`.
6. **`done` era palavra reservada** usada como array na ordenação topológica;
   renomeado para `started` (erro de sintaxe do ShellCheck).
7. **`backend::exec` determinístico**: em vez de parsear o painel do tmux
   (que mistura eco e scrollback e já gerou falso positivo), o convidado grava
   saída e `$?` em `/hosthome/.nk-exec/<nonce>.out|.rc`; o adaptador lê o
   arquivo e devolve saída e código de retorno reais.
8. **Serviço HTTP do alvo**:
   - caminho correto é `/hostlab/target/http-server.py` (o arquivo está em
     `lab/target/`);
   - o script de startup roda no cgroup da unit `Netkit Startup`
     (KillMode=control-group), então `nohup ... &` era morto ao fim da unit;
     solução: `systemd-run --unit=target-http --collect ...` (com fallback
     `nohup`).
9. **Memória do alvo**: `target[mem]=128` (era 64). Com 64 MB o OOM killer do
   guest matava o `python3` no boot (confirmado em `dmesg`).
10. **`asciinema` 2.4**: CLI é `asciinema rec --title ... -c '<cmd>' <arquivo>`;
    não existe `--output`. Ajustado em `scripts/run-scenario.sh`; pacote
    adicionado ao stage runtime do Dockerfile.
11. **Orquestração no lugar certo**: `run-scenario.sh` e `demo.sh` executavam
    `scripts/backend.sh` no hospedeiro (sem Netkit). Agora rodam dentro do
    contêiner via `compose exec`.
12. **`.gitignore`**: `*.disk` e `*.disk.*` (COW de 4 GB criado em `lab/`).

## Testes e execuções já verdes

- ShellCheck: limpo em `scripts/*.sh`, `backends/**`, `tools/**`.
- Bats unit + config: **26/26 PASS**.
- `backend.sh start`: três máquinas prontas em ~80–90 s; `status` lista
  `attacker`, `firewall`, `target`.
- Conectividade real verificada: `attacker → firewall → target:8080`
  **PERMITIDO** (conteúdo sintético recebido) e `target:9999` **BLOQUEADO**.
- `evidence/dev1/` (quatro cenários, cada um com `.cast`):

| Cenário | Resultado |
|---|---|
| baseline | **7/7 PASS** (TOP-01, TOP-02, EXP-01, EXP-02, EXP-04, EXP-05, EXP-06) |
| hardening | **7/7 PASS** (EXP-01..06, HARD-01) |
| icmp-inspection | 3/4 PASS — **ICMP-01 FAIL** (a investigar) |
| anti-spoofing | **EXP-03 FAIL** (bug de análise, ver abaixo) |

## Pendências imediatas (na ordem)

1. **Corrigir o falso negativo do anti-spoofing**
   (`tools/scenarios/anti-spoofing.sh`, por volta das linhas 72–73):
   `ingress_hits="$(grep -c ... || echo 0)"` — quando `grep -c` não encontra
   nada ele imprime `0` **e** sai com status 1, então o `|| echo 0` acrescenta
   outro `0`; a variável fica `"0\n0"` e as comparações aritméticas erram o
   ramo. Trocar por algo como:
   `ingress_hits="$(grep -c '10.20.0.5' arquivo 2>/dev/null)" || ingress_hits=0`.
   As evidências de `dev1` já mostram o comportamento correto: pacotes
   `10.20.0.5` no ingresso (`spoof-ingress-resumo.txt`) e **nenhum** no egress
   (`spoof-egress-resumo.txt` vazio), além de `NK-SPOOF-FWD` no `dmesg` do
   firewall. O resultado deveria ser PASS.
2. **Investigar ICMP-01 FAIL** em `icmp-inspection`
   (evidência: `evidence/dev1/icmp-regras-iniciais.txt`,
   `icmp-inspection.results.csv`).
3. Rodar `bats tests/integration` (inclui `test_topology.bats`, criado e ainda
   não executado) e `make integration-test`.
4. Rodar `scripts/collect-evidence.sh`, `verify-evidence.sh` e `report.sh`
   sobre um RUN_ID limpo; validar `make demo` de ponta a ponta.
5. Gerar `container/versions.lock` (`make versions-lock`).
6. Escrever a seção de desvios do PoC em `docs/08-poc-docker.md`:
   - tmpfs `/dev/shm` com `exec` e 512m;
   - `uml-utilities` no runtime (`uml_switch`);
   - `VM_CON0=this`;
   - aviso falso "Using tmux with con0=this is currently unsupported"
     (`vstart` usa `&` em vez de `&&` no teste, linha ~737);
   - UID 1000 / `systemd-run` / memória do alvo (se cabível).
7. Documentação restante: `docs/04-cenarios.md`, `05-*.md`, `06-evidencias.md`,
   `07-diferencas-backends.md`, `10-relatorio-cientifico.md`.
8. Commit Git inicial (repo ainda sem nenhum commit; tudo em `??`).

## Arquivos-chave alterados nesta sessão

- `container/Dockerfile` — `VM_CON0=this`, UID 1000, `asciinema`, sem `syntax=`.
- `container/docker-compose.yml` — tmpfs `/dev/shm` 512m (desvio documentado).
- `backends/netkit/adapter.sh` — reescrito: leitura textual do `lab.conf`,
  ordem topológica, `vstart` em background, espera por `vcommand`, `exec` via
  `/hosthome/.nk-exec`, `stop/status/console/info`.
- `lab/lab.conf` — `target[mem]=128`.
- `lab/target.startup` — `/hostlab/target/http-server.py` + `systemd-run`.
- `tools/lib/guest.sh` — `tcp_probe`/`local_listen` com `timeout 4` e
  `grep -qx 'RESULT=0'` (saída agora limpa).
- `tools/scenarios/*.sh` — uso de `RESULT=$?` em vez de casar texto ecoado.
- `scripts/run-scenario.sh` — backend dentro do contêiner; `asciinema -c`;
  caminho de `.exit`/`.rc`; gravação do código de saída.
- `scripts/demo.sh` — `stop` dentro do contêiner.
- `.gitignore` — `*.disk`.

## Observações para a retomada

- O `RESUME.md` anterior foi substituído por este (mantém o histórico útil só
  no Git, que ainda não tem commit — este arquivo é a fonte de verdade).
- `evidence/dev1/` é uma execução de desenvolvimento; para a entrega gerar um
  `RUN_ID` novo e limpo.
- O container precisa ser recriado após desligar; o rebuild só é necessário se
  `container/Dockerfile` mudar (a imagem `netkit-firewall-lab:1.0.0` já está
  construída localmente).
