# container/Dockerfile — netkit-firewall-lab
#
# (Sem diretiva `# syntax=`: não há sintaxe estendida a usar e ela obrigaria o
#  build a baixar a imagem de frontend do Docker Hub — dependência que já
#  causou falha por instabilidade de rede e que não é necessária.)
#
# Separação obrigatória entre INSTALAÇÃO (stage `install`) e EXECUÇÃO
# (stage `runtime`), conforme requisito de containerização.
#
# Fixação de versões:
#   - Imagem base por digest (ubuntu@sha256:...)
#   - Netkit-JH 1.1.3 com verificação dos checksums oficiais (release-1.1.3.sha256)
#   - Dependências apt do Ubuntu 24.04 (noble) resolvidas no build e registradas
#     em container/versions.lock por `make versions-lock`
#
# Segurança:
#   - Sem --privileged; nenhum capability é adicionado neste arquivo
#   - Nenhuma porta publicada
#   - Usuário não-root na execução
#   - Sem xterm (ambiente headless; consoles via tmux)

ARG BASE_IMAGE=ubuntu@sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391

# ---------------------------------------------------------------------------
# STAGE 1 — INSTALAÇÃO
# ---------------------------------------------------------------------------
FROM ${BASE_IMAGE} AS install

ENV DEBIAN_FRONTEND=noninteractive \
    NETKIT_VERSION=1.1.3

RUN apt-get update && apt-get install -y --no-install-recommends \
        bash \
        bzip2 \
        ca-certificates \
        curl \
        make \
        net-tools \
        procps \
        uml-utilities \
        wget \
    && rm -rf /var/lib/apt/lists/*

# 1) Baixa PRIMEIRO o manifesto de checksums (camada pequena, cacheável)
RUN mkdir -p /tmp/netkit \
    && curl -fsSL -o /tmp/netkit/release-${NETKIT_VERSION}.sha256 \
        "https://github.com/netkit-jh/netkit-jh-build/releases/download/${NETKIT_VERSION}/release-${NETKIT_VERSION}.sha256" \
    && cat /tmp/netkit/release-${NETKIT_VERSION}.sha256

# 2) Baixa os pacotes e VALIDA com os checksums oficiais
#    (nunca `curl | bash`: o instalador é inspecionado antes de executar —
#     ver docs/03-instalacao.md)
RUN cd /tmp/netkit \
    && BASE_URL="https://github.com/netkit-jh/netkit-jh-build/releases/download/${NETKIT_VERSION}" \
    && curl -fsSL -O "${BASE_URL}/netkit-core-${NETKIT_VERSION}.tar.bz2" \
    && curl -fsSL -O "${BASE_URL}/netkit-fs-${NETKIT_VERSION}.tar.bz2" \
    && curl -fsSL -O "${BASE_URL}/netkit-kernel-${NETKIT_VERSION}.tar.bz2" \
    && curl -fsSL -O "${BASE_URL}/install-netkit-jh-${NETKIT_VERSION}.sh" \
    && sha256sum -c "release-${NETKIT_VERSION}.sha256" \
    && sha256sum "install-netkit-jh-${NETKIT_VERSION}.sh" | tee /tmp/netkit/installer.sha256 \
    && chmod +x "install-netkit-jh-${NETKIT_VERSION}.sh"

# 3) Executa o instalador OFICIAL já inspecionado.
#    --no-packages: as dependências apt são gerenciadas por este Dockerfile
#                   (o instalador chamaria `sudo apt-get`, indesejado no build)
RUN cd /tmp/netkit \
    && ./install-netkit-jh-${NETKIT_VERSION}.sh \
        --no-packages \
        --download-dir=/tmp/netkit \
        --target-dir=/opt/netkit-jh \
    && test -x /opt/netkit-jh/bin/lstart \
    && test -x /opt/netkit-jh/bin/vstart \
    && /opt/netkit-jh/bin/vstart --version || true

# Registra as versões obtidas para o versions.lock
RUN { \
      echo "base_image=ubuntu@sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391"; \
      echo "netkit_jh=${NETKIT_VERSION}"; \
      cat /tmp/netkit/release-${NETKIT_VERSION}.sha256; \
      cat /tmp/netkit/installer.sha256; \
    } > /opt/netkit-jh/VERSIONS.lock

# ---------------------------------------------------------------------------
# STAGE 2 — EXECUÇÃO
# ---------------------------------------------------------------------------
FROM ${BASE_IMAGE} AS runtime

ENV DEBIAN_FRONTEND=noninteractive

# Dependências de execução + coleta de evidências + testes
RUN apt-get update && apt-get install -y --no-install-recommends \
        asciinema \
        bats \
        binutils \
        bash \
        bzip2 \
        ca-certificates \
        file \
        iproute2 \
        iptables \
        iputils-ping \
        jq \
        lsof \
        make \
        net-tools \
        procps \
        python3 \
        shellcheck \
        tcpdump \
        tmux \
        uml-utilities \
        util-linux \
    && rm -rf /var/lib/apt/lists/*

# Usuário não-root para a execução dos experimentos.
#
# UID/GID = 1000 (o mesmo do usuário do hospedeiro) por necessidade prática dos
# volumes bind-mounted: o Netkit grava os arquivos .disk em lab/ e os convidados
# gravam evidências em /hosthome/evidence — ambos no sistema de arquivos do
# hospedeiro. Com labuser em 1001 (padrão) a gravação era NEGADA com
# "Permission denied" e as máquinas morriam ao criar o .disk.
# O usuário "ubuntu" (uid 1000 da imagem base) é removido para liberar o UID.
ARG LAB_UID=1000
ARG LAB_GID=1000
RUN (userdel -r ubuntu 2>/dev/null || true) \
    && (groupdel ubuntu 2>/dev/null || true) \
    && groupadd -g "${LAB_GID}" labuser \
    && useradd -u "${LAB_UID}" -g "${LAB_GID}" --create-home --shell /bin/bash labuser

# Configuração do Netkit para ambiente headless (mecanismo oficial de
# sobreposição: ~/.netkit/netkit.conf tem precedência sobre $NETKIT_HOME/netkit.conf)
#   - VM_CON0=this: o vstart traduz para "con0=fd:0,fd:1", ou seja, o console
#     primário é o stdin/stdout do processo — que no modo tmux É o painel da
#     sessão. É isso que permite ver o boot e usar vconnect/vcommand.
#     (Testado: com VM_CON0=pty o console cai em um pty sem leitor e o boot do
#      convidado TRAVA logo após os checagens do UML, nunca chegando ao shell.)
#     Efeito colateral documentado: com con0=this o vstart roda em foreground;
#     backends/netkit/adapter.sh por isso executa o lstart em background e
#     aguarda as máquinas ficarem prontas.
#   - USE_TMUX=TRUE + TMUX_OPEN_TERMS=FALSE: consoles em sessões tmux
#     acessíveis por vconnect/vcommand, sem abrir terminais gráficos
RUN mkdir -p /home/labuser/.netkit \
    && printf 'USE_TMUX=TRUE\nTMUX_OPEN_TERMS=FALSE\nVM_CON0=this\n' \
        > /home/labuser/.netkit/netkit.conf \
    && chown -R labuser:labuser /home/labuser

COPY --from=install /opt/netkit-jh /opt/netkit-jh

# Variáveis equivalentes às linhas "# additions for netkit" do instalador
ENV NETKIT_HOME=/opt/netkit-jh \
    MANPATH=/opt/netkit-jh/man \
    PATH=/opt/netkit-jh/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    BACKEND=netkit

LABEL org.opencontainers.image.title="netkit-firewall-lab" \
      org.opencontainers.image.description="Laboratório isolado de segurança de firewalls (Netkit-JH em contêiner)" \
      netkit.jh.version="1.1.3" \
      lab.backend.primary="netkit"

USER labuser
WORKDIR /workspace

# Sessão tmux persistente: consoles das três máquinas + shell do hospedeiro
# (container). Acessada por `make console` via docker exec — sem portas.
CMD ["tmux", "new-session", "-A", "-s", "lab", "bash", "-l"]
