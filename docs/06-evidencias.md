# 06 — Coleta e preservação de evidências

## 1. Princípios

1. **Nada é fabricado.** Todo artefato é produzido pela execução real dos
   comandos nos guests; esperado e observado são registrados em colunas
   distintas.
2. **Original ≠ derivado.** Capturas, regras, contadores, logs e metadados são
   originais. `report.md` e `integrity-check.txt` são derivados e ficam
   separados dos originais.
3. **Integridade verificável.** Todo artefato é coberto por SHA-256, tanto no
   manifesto quanto em `SHA256SUMS`.
4. **Preservação.** As evidências ficam no bind mount `evidence/`, fora do
   versionamento Git, e sobrevivem à remoção dos contêineres e das VMs.

## 2. Identificador da execução

Cada execução recebe um `RUN_ID` UTC (por exemplo
`20261211T003000Z`) e um diretório próprio:

```
evidence/<RUN_ID>/
```

O `RUN_ID` aparece em todos os artefatos derivados e no manifesto.

## 3. Conteúdo típico do diretório

| Arquivo | Origem | Descrição |
|---|---|---|
| `<cenario>.cast` | host → contêiner | gravação Asciinema do cenário |
| `<cenario>.exit` / `.rc` | contêiner | código de saída real do cenário |
| `<cenario>.results.csv` | cenário | linhas da matriz daquele cenário |
| `interfaces-rotas-<maquina>.txt` | guest | endereços e rotas |
| `politica-inicial-reset.txt` | firewall | saída da reaplicação determinística da política inicial |
| `iptables-*.txt` | firewall | regras, contadores e tabelas `nat`/`mangle` |
| `sysctl-*.txt` | firewall | parâmetros de kernel relevantes |
| `*.pcap` | firewall | capturas de rede |
| `*-resumo.txt`, `icmp-captura-analise.txt` | firewall | leitura das capturas |
| `dmesg-*.txt` | firewall | eventos `NK-*` do kernel do guest |
| `spoof-ping*.txt`, `icmp-*.txt`, `tcp-*.txt` | attacker | resultados dos testes |
| `http-*.txt`, `servico-interno*.txt` | firewall/target | serviço demonstrativo |
| `analise-*.md` | cenário | análise textual derivada |
| `boot-timing.json` | host | tempos de inicialização |
| `ambiente-hospedeiro.json` | host | diagnóstico do hospedeiro |
| `ambiente-manifest.json` | host | backend, Docker, digest, kernels, isolamento, commit |
| `results.csv` / `results.json` | host | matriz consolidada |
| `evidence-manifest.json` | host | manifesto por artefato |
| `SHA256SUMS` | host | hashes de todos os artefatos originais |
| `report.md` | host | relatório derivado |
| `integrity-check.txt` | host | resultado da verificação (EXP-07) |

## 4. Ordem operacional (integridade)

A ordem em `scripts/collect-evidence.sh` é deliberada:

1. **encerrar capturas** (`tcpdump`) antes de qualquer hash — evita arquivos
   `.pcap` ainda em escrita;
2. coletar metadados do ambiente;
3. consolidar `results.csv` e gerar `results.json`;
4. gerar `evidence-manifest.json` com tamanho e SHA-256 de cada artefato;
5. gerar `SHA256SUMS` (cobre tudo, exceto ele mesmo e os derivados).

Depois:

6. `verify-evidence.sh` recalcula os hashes e confere o manifesto;
7. `report.sh` gera o relatório **a partir** de `results.csv` e do
   `integrity-check.txt`.

## 5. Manifesto

`evidence-manifest.json` contém, para cada artefato:

| Campo | Significado |
|---|---|
| `filename` | nome do arquivo |
| `run_id` | identificador da execução |
| `origin_machine` | máquina de origem (`attacker`, `firewall`, `target` ou `host`) |
| `scenario` | cenário associado |
| `collected_utc` | data/hora da coleta |
| `size_bytes` | tamanho em bytes |
| `sha256` | hash SHA-256 |

O bloco `environment` registra backend, versão/digest da imagem, versão do
Docker, kernel do hospedeiro, kernel experimental (UML) e o **commit Git** da
execução (ou `sem-commits`).

## 6. Verificação (EXP-07)

`scripts/verify-evidence.sh` executa duas conferências independentes:

1. `sha256sum -c SHA256SUMS`;
2. recálculo do SHA-256 de cada arquivo listado no manifesto.

O resultado é gravado em `integrity-check.txt`:

- **PASS** — todos os arquivos existem e conferem;
- **FAIL** — arquivo ausente ou hash divergente.

O `report.sh` lê esse arquivo para preencher `EXP-07`. Se a verificação não foi
executada, o relatório registra **não verificado** (nunca PASS).

## 7. Versionamento e retenção

- `evidence/` está no `.gitignore`: evidências não vão para o repositório.
- O vínculo com o código é feito pelo **commit Git** registrado no manifesto.
- O encerramento (`make stop`) **não** remove `evidence/`.
- Nenhuma evidência é enviada automaticamente para serviços externos.
- Para entregar uma execução, preserve o diretório `evidence/<RUN_ID>/`
  inteiro e o commit correspondente.

## 8. Reprodutibilidade

Para reproduzir uma execução a partir do commit registrado:

```bash
git checkout <commit>
make install
make demo RUN_ID=<novo-id>
make verify RUN_ID=<novo-id>
```

Hashtags de evidências de execuções distintas não são comparáveis entre si
(tempos, PIDs e endereços MAC variam); a integridade é sempre verificada
**dentro** de cada execução.
