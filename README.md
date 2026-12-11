# netkit-firewall-lab

Laboratório isolado de segurança de firewalls — componente experimental de um
artigo acadêmico sobre técnicas de evasão de firewalls e respectivas
contramedidas.

Executado **em contêiner Docker** com **Netkit-JH 1.1.3** (User-mode Linux)
como backend primário e **Kathará** como backend alternativo opcional. A
topologia, os cenários experimentais e os critérios de avaliação são
**compartilhados** entre os backends.

> **Restrições de segurança:** todas as atividades permanecem nas redes
> privadas sintéticas `10.10.0.0/24` (EXTERNA) e `10.20.0.0/24` (INTERNA).
> Nenhum sistema real é testado, nenhuma porta é publicada no hospedeiro,
> nenhuma regra de firewall do hospedeiro é alterada e nenhuma evidência é
> publicada automaticamente.

## Requisitos

- Linux x86_64 (testado em Ubuntu 24.04 / WSL2)
- Docker + Docker Compose v2
- `make`, `git`, `shellcheck`, `bats`, `jq` (para testes e evidências)

```bash
sudo apt-get install -y docker.io docker-compose-v2 make git shellcheck bats jq tcpdump asciinema
sudo usermod -aG docker "$USER"   # relogue em seguida
```

## Início rápido

```bash
make help          # lista todos os alvos
make preflight     # diagnóstico do ambiente
make install       # constrói a imagem (instala Netkit-JH 1.1.3 com checksums oficiais)
make validate      # valida os comandos disponíveis
make demo          # execução experimental COMPLETA com coleta de evidências
```

`make demo` preserva as evidências mesmo quando algum teste falha. Ele
descarta o contêiner de execuções anteriores e sobe um novo, garantindo que o
baseline rode sobre a política inicial recém-instalada.

## Topologia

```
   attacker (10.10.0.10/24)         firewall                 target (10.20.0.10/24)
        eth0 ─────── EXTERNA ──────── eth0                                  eth0
                                        │
                                        eth1 ────── INTERNA ─────────────────┘
                                     10.20.0.1/24
```

| Máquina | Papel | Interfaces |
|---|---|---|
| `attacker` | origem de tráfego externo | `eth0` 10.10.0.10/24 → gw 10.10.0.1 |
| `firewall` | fronteira + Netfilter | `eth0` 10.10.0.1/24, `eth1` 10.20.0.1/24 |
| `target` | serviço HTTP sintético :8080 | `eth0` 10.20.0.10/24 → gw 10.20.0.1 |

## Cenários e matriz experimental

| Alvo | Cenário |
|---|---|
| `make baseline` | 5.1 — topologia, regras iniciais, conectividade |
| `make anti-spoofing` | 5.2 — origem incompatível, rp_filter × iptables, capturas |
| `make icmp-inspection` | 5.3 — exceções ICMP, marcador sintético, comparação TCP |
| `make hardening` | 5.4 — contramedidas e repetição dos testes |

Matriz `EXP-01…EXP-07` preenchida com **resultados observados** (nunca com
resultados esperados), em `evidence/<RUN_ID>/results.csv` e `report.md`.

## Evidências

Cada execução recebe um `RUN_ID` em UTC e um diretório próprio em
`evidence/`:

- gravações Asciinema (`.cast`) — uma por cenário + sessão interativa
- capturas de rede (`.pcap`), finalizadas **antes** dos hashes
- regras e contadores do iptables, interfaces, rotas, sysctl, logs do kernel
- metadados: backend, versão do Docker, digest da imagem, kernel hospedeiro e
  experimental, configuração de isolamento, tempo de boot, memória, commit Git
- `results.csv` / `results.json`, `evidence-manifest.json`, `SHA256SUMS`,
  `report.md`

Verificação de integridade: `make verify RUN_ID=<id>`.

## Estrutura

```
├── Makefile               # orquestração (ver `make help`)
├── lab/                   # topologia compartilhada (lab.conf + .startup)
├── backends/              # interface comum + adaptadores netkit/ kathara/
├── container/             # Dockerfile (instalação ∥ execução) + compose
├── scripts/               # preflight, install, cenários, evidências, demo
├── tools/                 # biblioteca dos cenários (rodam no contêiner)
├── tests/                 # Bats: unit/ config/ integration/
├── docs/                  # documentação técnica e científica (pt-BR)
└── evidence/<RUN_ID>/     # evidências por execução (fora do versionamento)
```

## Documentação

- `docs/01-diagnostico.md` — diagnóstico do ambiente
- `docs/02-arquitetura.md` — backends intercambiáveis e containerização
- `docs/03-instalacao.md` — inspeção do instalador e versões fixadas
- `docs/04-cenarios.md` — cenários, hipóteses, variáveis e critérios
- `docs/05-execucao.md` — procedimentos e diagnóstico de falhas
- `docs/06-evidencias.md` — coleta, integridade e preservação
- `docs/07-diferencas-backends.md` — Netkit-JH × Kathará
- `docs/08-poc-docker.md` — prova de conceito Netkit-JH + Docker
- `docs/09-impedimentos.md` — registro de incompatibilidades e bloqueios
- `docs/10-relatorio-cientifico.md` — objetivos, hipóteses, limitações, referências

## Página do projeto (GitHub Pages)

A apresentação dos resultados está em `docs/index.html`, pronta para o GitHub
Pages, com a documentação em Markdown publicada no mesmo site.

1. No GitHub, abra **Settings → Pages**.
2. Em **Build and deployment**, escolha **Deploy from a branch**.
3. Selecione a branch `master` e a pasta **`/docs`**; salve.
4. O site fica em `https://<usuario>.github.io/<repositorio>/`.

Pré-visualização local (a página principal não depende de Jekyll):

```bash
python3 -m http.server 8000 --directory docs
# abra http://localhost:8000/
```

Os links para `01-diagnostico.html` … `10-relatorio-cientifico.html` passam a
resolver no Pages, onde o Jekyll converte os arquivos `.md` em HTML. A página
ainda reproduz as gravações Asciinema dos quatro cenários (player próprio, sem
CDN). As gravações saem de `evidence/` apenas por decisão explícita:

```bash
./scripts/publish-casts.sh <RUN_ID>   # copia .cast para docs/casts/ com SHA-256
```

Capturas, regras e metadados permanecem fora do Git: `evidence/` nunca é
publicado automaticamente (ver `docs/06-evidencias.md`, §7.1).
