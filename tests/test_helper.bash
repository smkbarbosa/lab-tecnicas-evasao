#!/usr/bin/env bash
# tests/test_helper.bash — utilitários comuns aos testes Bats
#
# Implementa asserções mínimas compatíveis com bats-assert, sem dependência
# externa (o pacote bats-assert não está disponível no repositório apt).

# Raiz do projeto derivada da localização DESTE arquivo (o `load` do Bats não
# altera BATS_TEST_DIRNAME, que aponta para o diretório do arquivo de teste).
HELPER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$HELPER_DIR/.." && pwd)"

# ---------------------------------------------------------------------------
# Asserções
# ---------------------------------------------------------------------------
fail() {
    echo "$1" >&2
    return 1
}

assert_success() {
    if [[ "${status:-1}" -ne 0 ]]; then
        fail "esperava exit 0, obteve ${status:-<ausente>} — saída: ${output:-<vazia>}"
    fi
}

assert_failure() {
    if [[ "${status:-0}" -eq 0 ]]; then
        fail "esperava exit != 0, obteve 0 — saída: ${output:-<vazia>}"
    fi
}

assert_output() {
    # suporta: assert_output "texto" | --partial "texto" | --regexp "regex"
    local mode="exact" expected
    if [[ "${1:-}" == "--partial" ]]; then
        mode="partial"
        shift
    elif [[ "${1:-}" == "--regexp" ]]; then
        mode="regexp"
        shift
    fi
    expected="$1"
    case "$mode" in
        exact)
            [[ "${output:-}" == "$expected" ]] \
                || fail "saída difere do esperado"$'\n'"esperado: $expected"$'\n'"obtido:  ${output:-<vazia>}"
            ;;
        partial)
            [[ "${output:-}" == *"$expected"* ]] \
                || fail "saída não contém o esperado"$'\n'"esperado (parcial): $expected"$'\n'"obtido: ${output:-<vazia>}"
            ;;
        regexp)
            [[ "${output:-}" =~ $expected ]] \
                || fail "saída não casa com a expressão"$'\n'"esperado (regex): $expected"$'\n'"obtido: ${output:-<vazia>}"
            ;;
    esac
}

refute_output() {
    local mode="exact" unexpected
    if [[ "${1:-}" == "--partial" ]]; then
        mode="partial"
        shift
    fi
    unexpected="$1"
    if [[ "$mode" == "exact" ]]; then
        [[ "${output:-}" != "$unexpected" ]] \
            || fail "saída não deveria ser igual a: $unexpected"
    else
        [[ "${output:-}" != *"$unexpected"* ]] \
            || fail "saída não deveria conter: $unexpected"
    fi
}

assert_equal() {
    [[ "$1" == "$2" ]] || fail "valores diferentes: '$1' != '$2'"
}

# ---------------------------------------------------------------------------
# Utilitários do projeto
# ---------------------------------------------------------------------------

# Classifica testes bloqueados por ambiente (NUNCA como aprovados)
skip_if_missing() {
    local tool="$1"
    if ! command -v "$tool" >/dev/null 2>&1; then
        skip "ferramenta ausente no ambiente: $tool"
    fi
}

# Verifica se um valor é endereço IPv4 privado/sintético de laboratório
is_lab_private_ip() {
    local ip="$1"
    case "$ip" in
        10.10.*|10.20.*|10.99.*) return 0 ;;
        192.168.*|172.1[6-9].*|172.2[0-9].*|172.3[0-1].*) return 0 ;;
        *) return 1 ;;
    esac
}
