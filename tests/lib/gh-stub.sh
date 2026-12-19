#!/usr/bin/env bash
# gh-stub.sh — substituto do `gh` para os testes de bin/check-release-state.sh e
# bin/open-failure-issue.sh. Não fala com rede nenhuma: responde com o que o
# teste deixou em $GH_STUB_DIR e registra em $GH_STUB_DIR/registro.log o que lhe
# pediram. Comando que o stub não conhece sai com 99 — para o teste falhar alto
# em vez de passar por um `gh` que aceitaria qualquer coisa.
#
#   tags.txt     uma tag por linha (resposta de `gh api repos/R/tags`)
#   latest.txt   a tag do último release; ausente = "Not Found" (404)
#   erro-api     se existir, toda chamada `gh api` falha com erro de servidor
#   issues.txt   "número<TAB>título" das issues abertas
set -u
D="${GH_STUB_DIR:?GH_STUB_DIR não definido}"

case "${1:-}" in
  api)
    shift
    if [ -e "$D/erro-api" ]; then echo "gh: Server Error (HTTP 500)" >&2; exit 1; fi
    for a in "$@"; do
      case "$a" in
        repos/*/tags) cat "$D/tags.txt"; exit 0 ;;
        repos/*/releases/latest)
          if [ -f "$D/latest.txt" ]; then cat "$D/latest.txt"; exit 0; fi
          echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
      esac
    done
    echo "gh-stub: api desconhecido: $*" >&2; exit 99 ;;
  issue)
    sub="${2:-}"
    case "$sub" in
      list) cat "$D/issues.txt" 2>/dev/null; exit 0 ;;
      create)
        shift 2
        titulo=""; corpo_arq=""
        while [ "$#" -gt 0 ]; do
          case "$1" in
            --title) titulo="$2"; shift 2 ;;
            --body-file) corpo_arq="$2"; shift 2 ;;
            *) shift ;;
          esac
        done
        { echo "CREATE title=$titulo"; sed 's/^/  | /' "$corpo_arq"; } >> "$D/registro.log"
        echo "https://exemplo.invalid/issues/1"; exit 0 ;;
      comment)
        n="$3"; shift 3
        corpo_arq=""
        while [ "$#" -gt 0 ]; do
          case "$1" in --body-file) corpo_arq="$2"; shift 2 ;; *) shift ;; esac
        done
        { echo "COMMENT numero=$n"; sed 's/^/  | /' "$corpo_arq"; } >> "$D/registro.log"
        exit 0 ;;
    esac
    echo "gh-stub: issue desconhecido: $*" >&2; exit 99 ;;
esac
echo "gh-stub: comando desconhecido: $*" >&2
exit 99
