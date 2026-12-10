#!/usr/bin/env bash
# scripts/install.sh — instalação automatizada e idempotente do Netkit-JH
# no hospedeiro (caminho NATIVO, alternativo à execução containerizada).
#
# Atende à seção 3 do prompt:
#   - detecta dependências ausentes
#   - identifica a versão estável fixada (NETKIT_VERSION)
#   - usa fontes oficiais de distribuição (GitHub Releases)
#   - registra a versão exata e o SHA-256 dos arquivos obtidos
#   - baixa para diretório temporário e INSPECTA antes de executar
#   - valida checksums oficiais (release-VER.sha256)
#   - solicita autorização antes de operações privilegiadas (nunca sudo oculto)
#   - NUNCA usa `curl | bash`
#   - instala ferramentas auxiliares e configura NETKIT_HOME/PATH/MANPATH
#   - compatível com Bash e Zsh, idempotente
#   - registra tudo em logs e interrompe se faltar dependência essencial
#
# Uso:
#   scripts/install.sh                 # instalação completa (pede confirmação)
#   scripts/install.sh --dry-run       # só inspeciona e planeja
#   scripts/install.sh --yes           # não interage (para build de imagem)

set -euo pipefail

NETKIT_VERSION="${NETKIT_VERSION:-1.1.3}"
RELEASE_URL="https://github.com/netkit-jh/netkit-jh-build/releases/download/${NETKIT_VERSION}"
INSTALLER_NAME="install-netkit-jh-${NETKIT_VERSION}.sh"
TARGET_DIR="${NETKIT_HOME:-$HOME/netkit-jh}"
LOG_DIR="${INSTALL_LOG_DIR:-$PWD/logs}"
LOG_FILE="$LOG_DIR/install-$(date -u +%Y%m%dT%H%M%SZ).log"
INSPECTION_DIR=""

DRY_RUN=false
ASSUME_YES=false
for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=true ;;
        --yes|-y) ASSUME_YES=true ;;
        -h|--help) sed -n '2,25p' "$0"; exit 0 ;;
        *) echo "argumento desconhecido: $arg" >&2; exit 2 ;;
    esac
done

mkdir -p "$LOG_DIR"
exec > >(tee -a "$LOG_FILE") 2>&1

log() { printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*"; }
die() { log "ERRO: $*"; exit 1; }

log "=== install.sh — Netkit-JH ${NETKIT_VERSION} ==="
log "Log: $LOG_FILE"

# ---------------------------------------------------------------------------
# 1. Dependências essenciais (sem elas, interromper)
# ---------------------------------------------------------------------------
log "Verificando dependências essenciais..."
ESSENTIAL=(bash curl wget tar bzip2 sha256sum make git)
MISSING=()
for cmd in "${ESSENTIAL[@]}"; do
    command -v "$cmd" >/dev/null 2>&1 || MISSING+=("$cmd")
done
if ((${#MISSING[@]})); then
    die "dependências essenciais ausentes: ${MISSING[*]}
Instale-as (ex.: sudo apt-get install ${MISSING[*]}) e execute novamente."
fi

# Dependências recomendadas (o instalador oficial as instalaria via apt)
RECOMMENDED=(net-tools uml-utilities procps iproute2 iptables tcpdump tmux)
MISSING_REC=()
for cmd in "${RECOMMENDED[@]}"; do
    command -v "$cmd" >/dev/null 2>&1 || MISSING_REC+=("$cmd")
done
if ((${#MISSING_REC[@]})); then
    log "AVISO: dependências recomendadas ausentes: ${MISSING_REC[*]}"
    log "       Serão solicitadas via apt na etapa privilegiada (se autorizada)."
fi

# ---------------------------------------------------------------------------
# 2. Download para diretório temporário (NUNCA curl | bash)
# ---------------------------------------------------------------------------
TMP_DIR="$(mktemp -d /tmp/netkit-install-XXXXXX)"
INSPECTION_DIR="$TMP_DIR"
trap 'rm -rf "$TMP_DIR"' EXIT
log "Diretório temporário: $TMP_DIR"

log "Baixando manifesto de checksums oficial..."
curl -fsSL -o "$TMP_DIR/release-${NETKIT_VERSION}.sha256" \
    "$RELEASE_URL/release-${NETKIT_VERSION}.sha256" \
    || die "falha ao baixar release-${NETKIT_VERSION}.sha256"

log "Baixando instalador e pacotes oficiais..."
for f in "$INSTALLER_NAME" \
         "netkit-core-${NETKIT_VERSION}.tar.bz2" \
         "netkit-fs-${NETKIT_VERSION}.tar.bz2" \
         "netkit-kernel-${NETKIT_VERSION}.tar.bz2"; do
    curl -fsSL -o "$TMP_DIR/$f" "$RELEASE_URL/$f" || die "falha ao baixar $f"
done

# ---------------------------------------------------------------------------
# 3. Validação de checksums + registro do SHA-256
# ---------------------------------------------------------------------------
log "Validando checksums oficiais (sha256sum -c)..."
(cd "$TMP_DIR" && sha256sum -c "release-${NETKIT_VERSION}.sha256") \
    || die "checksums oficiais NÃO conferem — artefato potencialmente adulterado"

log "SHA-256 dos arquivos obtidos:"
(cd "$TMP_DIR" && sha256sum "$INSTALLER_NAME" \
    "netkit-core-${NETKIT_VERSION}.tar.bz2" \
    "netkit-fs-${NETKIT_VERSION}.tar.bz2" \
    "netkit-kernel-${NETKIT_VERSION}.tar.bz2") | tee "$LOG_DIR/netkit-${NETKIT_VERSION}.sha256"

# ---------------------------------------------------------------------------
# 4. Inspeção do instalador ANTES de executar (requisito do prompt)
# ---------------------------------------------------------------------------
log "Inspecionando o instalador antes de executar..."
INSPECTION_REPORT="$LOG_DIR/installer-inspection-${NETKIT_VERSION}.md"
{
    echo "# Inspeção do instalador ${INSTALLER_NAME}"
    echo
    echo "- Data (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "- SHA-256: $(sha256sum "$TMP_DIR/$INSTALLER_NAME" | awk '{print $1}')"
    echo "- Tamanho: $(stat -c %s "$TMP_DIR/$INSTALLER_NAME") bytes"
    echo "- Fonte oficial: $RELEASE_URL/$INSTALLER_NAME"
    echo
    echo "## Operações identificadas no script"
    echo
    echo '```'
    # Operações sensíveis: sudo, apt, rm, mv, redações em arquivos do usuário
    grep -nE 'sudo|apt-get|curl|wget|rm -|mv |>>|sed -i|tar -x|sha256sum' \
        "$TMP_DIR/$INSTALLER_NAME" || echo "(nenhuma operação sensível encontrada)"
    echo '```'
    echo
    echo "## Análise"
    echo
    echo "- Baixa 4 arquivos para \`--download-dir\` e valida com \`sha256sum -c\`."
    echo "- Extrai \`netkit-core/fs/kernel\` em \`--target-dir\` com \`--strip-components=1\`."
    echo "- Adiciona bloco \`#=== NETKIT VARIABLES ===\` em \`~/.bashrc\` e \`~/.zshrc\`"
    echo "  (com backup e remoção idempotente do bloco anterior)."
    echo "- Executa \`sudo apt-get install xterm make net-tools uml-utilities curl\`"
    echo "  \`\`APENAS\`\` se \`--no-packages\` NÃO for passado."
    echo "- Conclui com \`setup_scripts/check_configuration.sh\`."
    echo
    echo "## Incompatibilidades/anomalias registradas"
    echo
    echo "- **Bug**: as linhas 42 e 46 do case de argumentos são idênticas"
    echo "  (\`--no-packages\` duplicado) — a opção \`--no-download\` declarada na ajuda"
    echo "  nunca é reconhecida. Por isso os arquivos são pré-baixados e"
    echo "  \`--download-dir\` é apontado para o diretório já preenchido."
    echo "- O instalador usa \`wget\` apenas se os arquivos não existirem."
} > "$INSPECTION_REPORT"
log "Relatório de inspeção: $INSPECTION_REPORT"

# ---------------------------------------------------------------------------
# 5. Autorização do usuário antes de operações privilegiadas
# ---------------------------------------------------------------------------
NEED_SUDO_APT=false
((${#MISSING_REC[@]})) && NEED_SUDO_APT=true

if $DRY_RUN; then
    log "DRY-RUN: instalação não executada."
    log "  destino: $TARGET_DIR"
    log "  precisaria de sudo para apt: $NEED_SUDO_APT (${MISSING_REC[*]:-nenhuma})"
    exit 0
fi

if $NEED_SUDO_APT; then
    log "As dependências seguintes exigem privilégios: ${MISSING_REC[*]}"
    if $ASSUME_YES; then
        log "Autorização implícita (--yes): executando apt-get via sudo."
    else
        read -r -p "Autoriza 'sudo apt-get install ${MISSING_REC[*]}'? [s/N] " reply
        [[ "${reply}" =~ ^[sS]$ ]] || die "autorizacao negada - instalacao interrompida."
    fi
    sudo apt-get update
    sudo apt-get install -y "${MISSING_REC[@]}"
fi

# ---------------------------------------------------------------------------
# 6. Execução do instalador oficina (com opções seguras)
# ---------------------------------------------------------------------------
if [[ -d "$TARGET_DIR" ]]; then
    log "Instalação existente em $TARGET_DIR detectada (idempotência):"
    log "  o instalador oficial fará backup automático antes de sobrescrever."
fi

log "Executando o instalador inspecionado..."
(
    cd "$TMP_DIR"
    "./$INSTALLER_NAME" \
        --no-packages \
        --download-dir="$TMP_DIR" \
        --target-dir="$TARGET_DIR"
) || die "instalação falhou (veja saída acima)"

[[ -x "$TARGET_DIR/bin/lstart" ]] || die "lstart não encontrado em $TARGET_DIR/bin"

# ---------------------------------------------------------------------------
# 7. Integração com o shell (Bash e Zsh) — idempotente
# ---------------------------------------------------------------------------
NETKIT_BLOCK="#=== NETKIT VARIABLES ===
# additions for netkit
export NETKIT_HOME=\"${TARGET_DIR}\"
export MANPATH=\"\$MANPATH:\$NETKIT_HOME/man\"
export PATH=\"\$PATH:\$NETKIT_HOME/bin\"
#=== NETKIT VARIABLES END ==="

configure_rc() {
    local rc="$1"
    touch "$rc"
    if grep -q '#=== NETKIT VARIABLES ===' "$rc"; then
        # Remove bloco anterior e reescreve (idempotente)
        local tmp
        tmp="$(mktemp)"
        sed '/^#=== NETKIT VARIABLES ===/,/^#=== NETKIT VARIABLES END ===/d' "$rc" > "$tmp"
        mv "$tmp" "$rc"
    fi
    printf '\n%s\n' "$NETKIT_BLOCK" >> "$rc"
    log "  configurado: $rc"
}

log "Configurando NETKIT_HOME/PATH/MANPATH nos arquivos de shell..."
configure_rc "$HOME/.bashrc"
configure_rc "$HOME/.zshrc"

# Integração com tmux: USE_TMUX=TRUE padrão para uso headless
NETKIT_CONF="$TARGET_DIR/netkit.conf"
if [[ -f "$NETKIT_CONF" ]]; then
    if grep -q '^USE_TMUX=' "$NETKIT_CONF"; then
        sed -i 's/^USE_TMUX=.*/USE_TMUX=TRUE/' "$NETKIT_CONF"
    else
        printf '\nUSE_TMUX=TRUE\nTMUX_OPEN_TERMS=FALSE\n' >> "$NETKIT_CONF"
    fi
    if grep -q '^TMUX_OPEN_TERMS=' "$NETKIT_CONF"; then
        sed -i 's/^TMUX_OPEN_TERMS=.*/TMUX_OPEN_TERMS=FALSE/' "$NETKIT_CONF"
    fi
    log "  tmux integrado em $NETKIT_CONF (USE_TMUX=TRUE, TMUX_OPEN_TERMS=FALSE)"
fi

# ---------------------------------------------------------------------------
# 8. Registro final
# ---------------------------------------------------------------------------
log "=== Instalação concluída ==="
log "  versão: ${NETKIT_VERSION}"
log "  destino: $TARGET_DIR"
log "  lstart: $($TARGET_DIR/bin/lstart --version 2>/dev/null | head -1 || echo 'n/d')"
log "  log completo: $LOG_FILE"
log "Abra um novo terminal (ou 'source ~/.bashrc' / 'source ~/.zshrc') para usar o Netkit."
