#!/usr/bin/env bash
# check-release-state.sh — as duas comparações da V3RCore-Code#41, rodadas pela
# própria esteira de cada produto (nenhuma lista central de repositórios):
#
#   1. o ÚLTIMO RELEASE corresponde à ÚLTIMA TAG?
#      Onde não corresponder, há esteira falhando sem dono: a tag existe, o
#      release não, e quem instala continua recebendo a versão anterior sem
#      aviso nenhum.
#   2. a ÚLTIMA TAG corresponde à VERSÃO NO CÓDIGO (cabeçalho do checkout)?
#      Pega outra causa: versão subida sem tag, ou tag colocada num commit cujo
#      cabeçalho diz outra versão.
#
# São duas comparações, não uma: cada uma pega uma causa diferente.
#
# Uso:
#   GH_TOKEN=... bin/check-release-state.sh --repo <dono/nome>
#       [--resumo <arquivo>] <diretório-do-produto> [<release.config.sh>]
#
# Sai com 0 quando as duas conferem; com 1 quando alguma diverge (dizendo qual,
# numa linha cada); com 2 em erro de uso ou quando não consegue consultar o
# GitHub — nunca "passa" por não ter conseguido olhar. Com --resumo, escreve em
# markdown o retrato (últimas tag e release, versão no código e o resultado de
# cada comparação), que o aviso de falha cola na issue.
#
# Só lê (API do GitHub e o cabeçalho do checkout). Não cria nada.

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)"
BUILD="$SCRIPT_DIR/build-package.sh"

uso() { sed -n '2,25p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; }

REPO=""
RESUMO=""
ARGS=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --repo) [ "$#" -ge 2 ] || { echo "erro: --repo exige valor" >&2; exit 2; }; REPO="$2"; shift 2 ;;
    --resumo) [ "$#" -ge 2 ] || { echo "erro: --resumo exige valor" >&2; exit 2; }; RESUMO="$2"; shift 2 ;;
    -h|--help) uso; exit 0 ;;
    -*) echo "erro: argumento desconhecido: $1" >&2; uso; exit 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done
if [ -z "$REPO" ] || [ "${#ARGS[@]}" -lt 1 ] || [ "${#ARGS[@]}" -gt 2 ]; then
  echo "erro: informe --repo e o diretório do produto" >&2
  uso
  exit 2
fi
command -v gh >/dev/null 2>&1 || { echo "erro: 'gh' não encontrado no PATH" >&2; exit 2; }

# Versão no código: pela mesma leitura que a receita usa (a declaração diz onde
# mora o cabeçalho), sem reimplementar a extração aqui.
VERSAO_CODIGO="$("$BUILD" --print-version "${ARGS[@]}")" \
  || { echo "erro: não consegui ler a versão do código pela declaração" >&2; exit 2; }

# Tags: a maior por versão (não pela data) entre as que parecem versão.
TAGS="$(gh api --paginate "repos/$REPO/tags" --jq '.[].name')" \
  || { echo "erro: não consegui listar as tags de $REPO" >&2; exit 2; }
ULTIMA_TAG="$(grep -E '^v?[0-9]+\.[0-9]+\.[0-9]+' <<<"$TAGS" | sort -V | tail -1 || true)"

# Último release publicado (o "latest" do GitHub). Sem nenhum release, é vazio —
# e isso É divergência quando já existe tag.
ULTIMO_RELEASE=""
if SAIDA="$(gh api "repos/$REPO/releases/latest" --jq '.tag_name' 2>&1)"; then
  ULTIMO_RELEASE="$SAIDA"
elif ! grep -qiE 'not found|404' <<<"$SAIDA"; then
  echo "erro: não consegui consultar o último release de $REPO: $SAIDA" >&2
  exit 2
fi

DIVERGENCIAS=()
LINHAS=()

if [ -z "$ULTIMA_TAG" ]; then
  LINHAS+=("- Tags: nenhuma tag de versão em $REPO.")
else
  if [ "$ULTIMO_RELEASE" = "$ULTIMA_TAG" ]; then
    LINHAS+=("- O último release ($ULTIMO_RELEASE) corresponde à última tag ($ULTIMA_TAG): confere.")
  else
    MSG="o último release é '${ULTIMO_RELEASE:-nenhum}', mas a última tag é '$ULTIMA_TAG' — há esteira falhando sem dono: a tag existe e o release não"
    DIVERGENCIAS+=("comparação 1 (release x tag): $MSG")
    LINHAS+=("- **Diverge** — último release x última tag: $MSG.")
  fi
  if [ "${ULTIMA_TAG#v}" = "$VERSAO_CODIGO" ]; then
    LINHAS+=("- A última tag ($ULTIMA_TAG) corresponde à versão no código ($VERSAO_CODIGO): confere.")
  else
    MSG="a última tag é '$ULTIMA_TAG', mas o cabeçalho do código diz '$VERSAO_CODIGO'"
    DIVERGENCIAS+=("comparação 2 (tag x código): $MSG")
    LINHAS+=("- **Diverge** — última tag x versão no código: $MSG.")
  fi
fi

if [ -n "$RESUMO" ]; then
  {
    echo "### Retrato do repositório"
    echo
    echo "- Última tag de versão: ${ULTIMA_TAG:-nenhuma}"
    echo "- Último release publicado: ${ULTIMO_RELEASE:-nenhum}"
    echo "- Versão no código (cabeçalho do checkout): $VERSAO_CODIGO"
    echo
    echo "### As duas comparações"
    echo
    printf '%s\n' "${LINHAS[@]}"
  } > "$RESUMO"
fi

if [ "${#DIVERGENCIAS[@]}" -gt 0 ]; then
  printf 'DIVERGE — %s\n' "${DIVERGENCIAS[@]}" >&2
  exit 1
fi
echo "Estado da esteira conforme: release = tag = código (${ULTIMA_TAG:-sem tags})"
