#!/usr/bin/env bash
# runner.sh — o mínimo de arcabouço dos testes da receita de empacotamento,
# publicação e aviso (tests/run-tests-pacote.sh). Source-ado; sem `set -e`.

TESTS_RUN=0
TESTS_FAILED=0
CURRENT_TEST=""
ALL_WORKDIRS=()

# Todo diretório temporário é registrado AQUI (no processo principal) e
# removido na saída, mesmo em falha — nada fica em /tmp.
novo_wd() {
  NOVO_WD="$(mktemp -d "${TMPDIR:-/tmp}/v3r-release-pacote.XXXXXX")"
  ALL_WORKDIRS+=("$NOVO_WD")
}
cleanup_all() {
  local d
  for d in "${ALL_WORKDIRS[@]:-}"; do
    [ -n "$d" ] && rm -rf -- "$d"
  done
}
trap cleanup_all EXIT

fail() { TESTS_FAILED=$((TESTS_FAILED + 1)); echo "FALHOU — $CURRENT_TEST: $1"; }
ok()   { echo "ok — $CURRENT_TEST"; }

run_test() {
  CURRENT_TEST="$1"
  TESTS_RUN=$((TESTS_RUN + 1))
  "$1"
}

# roda <comando...> — preenche RC e OUT (stdout+stderr).
RC=0
OUT=""
roda() {
  OUT="$("$@" 2>&1)"
  RC=$?
}

# espera_rc0 / espera_recusa <trecho>
espera_ok() {
  if [ "$RC" -ne 0 ]; then
    fail "esperava sucesso, veio $RC. Saída:
$OUT"
    return 1
  fi
  return 0
}
espera_recusa() {
  local trecho="$1"
  if [ "$RC" -eq 0 ]; then
    fail "esperava recusa, mas passou. Saída:
$OUT"
    return 1
  fi
  if ! grep -qF -- "$trecho" <<<"$OUT"; then
    fail "recusou, mas não pela razão esperada (\"$trecho\"). Saída:
$OUT"
    return 1
  fi
  return 0
}
