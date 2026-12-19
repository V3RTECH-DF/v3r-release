#!/usr/bin/env bash
# open-failure-issue.sh — o aviso de falha da esteira (V3RCore-Code#41): abre
# uma issue no repositório do PRÓPRIO produto, com o NOME DA TAG no título.
#
# ⚠️ Por que a tag no título: nenhuma lista de execuções mostra o que nunca
# disparou. Nomeando a tag, quem lê compara com a lista de tags e enxerga
# também os buracos (uma versão que nunca virou tag).
#
# Uso:
#   GH_TOKEN=... bin/open-failure-issue.sh --repo <dono/nome> --tag <tag>
#       [--run-url <url da execução>] [--detalhes <arquivo markdown>]
#
# Se já houver issue ABERTA com o mesmo título (a esteira falhou de novo na
# mesma tag), comenta nela em vez de abrir outra. Não fecha nada: fechar é de
# quem corrige.

set -euo pipefail

uso() { sed -n '2,16p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; }

REPO=""; TAG=""; RUN_URL=""; DETALHES=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --repo) [ "$#" -ge 2 ] || { echo "erro: --repo exige valor" >&2; exit 2; }; REPO="$2"; shift 2 ;;
    --tag) [ "$#" -ge 2 ] || { echo "erro: --tag exige valor" >&2; exit 2; }; TAG="$2"; shift 2 ;;
    --run-url) [ "$#" -ge 2 ] || { echo "erro: --run-url exige valor" >&2; exit 2; }; RUN_URL="$2"; shift 2 ;;
    --detalhes) [ "$#" -ge 2 ] || { echo "erro: --detalhes exige valor" >&2; exit 2; }; DETALHES="$2"; shift 2 ;;
    -h|--help) uso; exit 0 ;;
    *) echo "erro: argumento desconhecido: $1" >&2; uso; exit 2 ;;
  esac
done
if [ -z "$REPO" ] || [ -z "$TAG" ]; then
  echo "erro: informe --repo e --tag" >&2
  uso
  exit 2
fi
command -v gh >/dev/null 2>&1 || { echo "erro: 'gh' não encontrado no PATH" >&2; exit 2; }

TITULO="Esteira de release falhou: $TAG"

CORPO="$(mktemp "${TMPDIR:-/tmp}/v3r-aviso.XXXXXX")"
trap 'rm -f -- "$CORPO"' EXIT
{
  echo "A esteira de publicação **falhou** para a tag \`$TAG\`."
  echo
  echo "O que isso quer dizer: a tag existe, mas o release dela pode não existir — quem instala pelo caminho normal continua recebendo a versão anterior, sem aviso nenhum. Nada foi publicado a partir desta execução até que ela passe."
  echo
  if [ -n "$RUN_URL" ]; then
    echo "- Execução que falhou: $RUN_URL"
    echo
  fi
  if [ -n "$DETALHES" ] && [ -f "$DETALHES" ]; then
    cat "$DETALHES"
    echo
  fi
  echo "### O que fazer"
  echo
  echo "1. Abra a execução acima e leia o passo que falhou."
  echo "2. Corrija a causa e publique de novo (a tag \`$TAG\` não se reaproveita se o código mudou: suba a versão e crie a tag seguinte)."
  echo "3. Compare esta tag com a lista de tags do repositório: uma versão que **nunca virou tag** não aparece em nenhuma lista de execuções."
  echo
  echo "_Aberta automaticamente pela esteira (v3r-release)._"
} > "$CORPO"

# Já existe uma aberta com este título? Comenta nela.
EXISTENTES="$(gh issue list -R "$REPO" --state open --search "\"$TITULO\" in:title" --json number,title --jq '.[] | "\(.number)\t\(.title)"')" \
  || { echo "erro: não consegui consultar as issues de $REPO" >&2; exit 2; }
NUMERO=""
while IFS=$'\t' read -r n t; do
  if [ "$t" = "$TITULO" ]; then NUMERO="$n"; break; fi
done <<<"$EXISTENTES"

if [ -n "$NUMERO" ]; then
  gh issue comment "$NUMERO" -R "$REPO" --body-file "$CORPO"
  echo "Issue #$NUMERO já estava aberta para $TAG — comentário acrescentado."
else
  gh issue create -R "$REPO" --title "$TITULO" --body-file "$CORPO"
fi
