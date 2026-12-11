# 03 — Instalação: fontes oficiais, inspeção e versões fixadas

## 1. Versão fixada

| Item | Valor |
|---|---|
| Netkit-JH | **1.1.3** (release `25 Jan`, tag `447d732`) |
| Fonte | `https://github.com/netkit-jh/netkit-jh-build/releases/download/1.1.3/` |
| Documentação correspondente | https://netkit-jh.github.io/docs/ (versionada em 1.1.3) |

> Justificativa da escolha: a documentação pública (manpages, guia de tmux,
> `lab.conf`) está sincronizada com a 1.1.3. A release 2.0.0 é uma refatoração
> ampla cujo próprio aviso reconhece maior propensão a bugs, e a documentação
> ainda não a acompanha.

## 2. Assets do release e checksums

| Arquivo | Tamanho | SHA-256 (oficial, `release-1.1.3.sha256`) |
|---|---|---|
| `netkit-core-1.1.3.tar.bz2` | 91 457 B | `28a5a25081b461afea3cc23a3047a6a8b9b344ca7069ef3eccae2d299f1e2613` |
| `netkit-fs-1.1.3.tar.bz2` | 598 803 840 B | `68f07432f7d8ce4eee2bc5d5dca788afcec42db40379a24295a7ec2c45d36663` |
| `netkit-kernel-1.1.3.tar.bz2` | 5 508 256 B | `400c8ef44b23027d1962c071e8902c404d6d05d08dcc7ce0d0e528f90927d5b9` |
| `install-netkit-jh-1.1.3.sh` | 8 012 B | **não publicado no manifesto oficial** → SHA-256 registrado por cálculo: `4ff80df431be3838890c3fd7b4e48659ca228d50603134cd3d02eea1bbd46f7a` |

Observação: o release **não** fornece checksum nem assinatura para o próprio
instalador. O manifesto oficial cobre apenas os três tarballs. Por isso:

- o instalador é **baixado para diretório temporário**, inspecionado e
  registrado (`scripts/install.sh` gera `logs/installer-inspection-*.md`);
- o instalador **valida por conta própria** os checksums dos tarballs com
  `sha256sum -c release-1.1.3.sha256` antes de extrair;
- **nunca** se usa `curl | bash`.

## 3. Inspeção do instalador (antes de executar)

Operações identificadas em `install-netkit-jh-1.1.3.sh`:

| # | Operação | Risco | Tratamento |
|---|---|---|---|
| 1 | `wget` de 4 arquivos para `--download-dir` | médio (execução remota indireta) | pré-baixamos por `curl` e apontamos `--download-dir`; checksums conferidos antes |
| 2 | `sha256sum -c release-VER.sha256` | — | **positivo**: validação oficial embutida |
| 3 | `tar -xj` dos 3 tarballs em `--target-dir` | baixo | alvo restrito a `/opt/netkit-jh` (imagem) |
| 4 | Alteração de `~/.bashrc` **e** `~/.zshrc` (com backup e marcadores idempotentes) | médio | no build só afeta `/root` dentro da imagem; no caminho nativo há backup automático |
| 5 | `sudo apt-get update && sudo apt-get install xterm make net-tools uml-utilities curl` | **alto** (privilégio) | **evitado** com `--no-packages`; dependências gerenciadas pelo Dockerfile |
| 6 | `setup_scripts/check_configuration.sh` | — | executado no build; falha interrompe a imagem |

### Anomalia registrada (bug upstream)

As linhas 42 e 46 do `case` de argumentos são idênticas (`--no-packages`),
pelo que a opção `--no-download` declarada na ajuda **nunca é reconhecida**.
Por isso os arquivos são sempre pré-baixados antes de chamar o instalador.

### Escopo de privilégio

- **Container:** nenhum `sudo` é executado (o instalador roda como root
  *dentro* do build, com `--no-packages`).
- **Caminho nativo (`scripts/install.sh`):** o `sudo` é usado **apenas** para
  instalar pacotes apt ausentes e **sempre** após confirmação explícita do
  usuário (`--yes` apenas para builds automatizados). O instalador oficial
  também exige privilégio parcial — por isso nunca é invocado via pipeline.

## 4. Como a instalação acontece no projeto

```bash
make install        # docker compose build → stage `install` do Dockerfile
```

Etapas do build (registradas em `container/versions.lock` via `make versions-lock`):

1. base `ubuntu@sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391`
2. download do manifesto + tarballs + instalador
3. `sha256sum -c release-1.1.3.sha256`
4. `./install-netkit-jh-1.1.3.sh --no-packages --download-dir=/tmp/netkit --target-dir=/opt/netkit-jh`
5. verificação de `lstart`/`vstart` executáveis
6. stage `runtime`: dependências de execução + `uml-utilities` (fornece
   `uml_switch`, o hub virtual — sem ele o `vstart` aguarda o socket do hub
   indefinidamente) + configuração headless

### Configuração headless (sem xterm)

`vstart` valida a existência do emulador de terminal (`VM_CON0=xterm`)
**antes** de aplicar o override de tmux (linha 735 do script). Por isso a
imagem grava `~/.netkit/netkit.conf` com:

```
USE_TMUX=TRUE
TMUX_OPEN_TERMS=FALSE
VM_CON0=this
```

> `VM_CON0=this` é obrigatório no modo headless: com `pty`, o console cai em um
> pseudo-terminal sem leitor e o boot do guest trava após as checagens do UML.

`~/.netkit/netkit.conf` é o mecanismo oficial de sobreposição do usuário
(tem precedência sobre `$NETKIT_HOME/netkit.conf`), o que mantém a instalação
intocada e idempotente.

## 5. Caminho nativo (alternativo)

```bash
make install-native          # scripts/install.sh
scripts/install.sh --dry-run # apenas inspeciona e planeja
```

O script detecta dependências, baixa para diretório temporário, valida
checksums, registra SHA-256, inspeciona o instalador, **pede autorização**
para operações privilegiadas, configura `NETKIT_HOME`/`PATH`/`MANPATH` em
Bash **e** Zsh de forma idempotente, integra tmux e grava logs em `logs/`.

## 6. Reprodução a partir de um clone

```bash
git clone <repositorio> && cd lab-seg
make install     # única etapa que excede rede: baixa artefatos oficiais
make demo        # tudo o mais é local e determinístico
```

Versões e digests ficam em `container/versions.lock` e nos metadados de cada
execução (`evidence/<RUN_ID>/ambiente-manifest.json`).
