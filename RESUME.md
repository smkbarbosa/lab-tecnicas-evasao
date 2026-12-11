# RESUME — netkit-firewall-lab

Última atualização: 2026-12-11 (execução de referência e fechamento da documentação).

## Estado geral

O caminho crítico **Netkit-JH 1.1.3 dentro do Docker** está funcionando de ponta
a ponta: topologia com três máquinas, `vcommand` determinístico, quatro cenários
gravados com Asciinema, coleta com manifesto/SHA-256, verificação de integridade
e relatório derivado. A documentação científica em pt-BR está completa.

## Como retomar

```bash
cd /home/samuel/workspace/lab-seg

# Execução completa (faz down/up, cenários, coleta, verificação, relatório)
./scripts/demo.sh <RUN_ID>

# Ou passo a passo:
./scripts/docker.sh compose -f container/docker-compose.yml up -d
./scripts/docker.sh exec netkit-firewall-lab ./scripts/backend.sh start
./scripts/run-scenario.sh baseline <RUN_ID>
./scripts/collect-evidence.sh <RUN_ID>
./scripts/verify-evidence.sh <RUN_ID>
./scripts/report.sh <RUN_ID>
```

Lembretes de ambiente:
- Docker sempre via `./scripts/docker.sh` (wrapper com `sg docker`).
- `~/lab-run` e `~/.nk-exec` vivem **dentro do contêiner** e somem ao recriá-lo;
  é estado efêmero, não evidência.
- Evidências ficam em `evidence/<RUN_ID>/` (bind mount) e sobrevivem ao
  encerramento; `evidence/` está fora do Git.
- Nunca usar `pkill -f "<literal>"`: casar o próprio comando mata o shell.
  Usar padrão com classe, ex. `"netkit-ker[n]el"`.
- `labuser` tem UID/GID **1000** (igual ao do hospedeiro).

## Correções acumuladas (validadas)

1. `VM_CON0=this` (com `pty` o boot travava), `USE_TMUX=TRUE`,
   `TMUX_OPEN_TERMS=FALSE`.
2. UID/GID 1000; tmpfs `/dev/shm` com `exec` e `size=512m`.
3. Leitura textual de `lab.conf` (não `source`).
4. `backend::exec` grava saída/`$?` em `/hosthome/.nk-exec` (sem parsear tmux).
5. Serviço HTTP do alvo via `systemd-run`; `target[mem]=128`.
6. Asciinema 2.4: `-c` + arquivo posicional; backend executado no contêiner.
7. `asciinema`, `uml-utilities`, tcpdump, shellcheck/bats na imagem.
8. `grep -c ... || echo 0` corrigido no anti-spoofing (produzia `"0\n0"`).
9. `ICMP-01`: `iptables -S` imprime `--icmp-type 8` (numérico), não
   `echo-request`.
10. **Baseline determinístico**: `demo` descarta o contêiner anterior e
    `baseline.sh` reaplica `/hostlab/firewall.startup`.
11. **Exec resiliente**: cancela copy-mode do tmux (`send-keys -X cancel`) e
    limita `vcommand` com `timeout` (não congela a coleta).
12. Testes de integração: wrapper Docker e asserções de `VM_CON0`/seccomp.
13. ShellCheck limpo (diretivas justificadas para padrões intencionais).

## Documentação

- `docs/01-diagnostico.md` … `docs/08-poc-docker.md`
- `docs/04-cenarios.md`, `docs/05-execucao.md`, `docs/06-evidencias.md`,
  `docs/07-diferencas-backends.md`, `docs/10-relatorio-cientifico.md`
- `container/versions.lock` (versões, digests e checksums oficiais).

## Pendências

Nenhuma pendência bloqueante. O escopo "plano completo + PoC" está fechado:

- PoC `poc-20261211T010817Z`: **7/7 PASS** (`docs/08-poc-docker.md`).
- Execução de referência `20261211T0130Z`: **19/19 PASS**, integridade PASS,
  árvore limpa (`git_dirty_files=0`); resultados em
  `docs/10-relatorio-cientifico.md` §10.

## Observações

- `evidence/20261211T0045Z/` foi uma execução válida anterior (19 PASS), mas com
  documentação em edição durante a coleta; a referência canônica é
  `evidence/20261211T0130Z/`.
- `evidence/dev1/` e `evidence/20261211T0030Z/` são execuções de
  desenvolvimento (a segunda foi interrompida por edição concorrente do
  script).
- O rebuild da imagem só é necessário se `container/Dockerfile` mudar.
