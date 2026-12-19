#!/usr/bin/env bash
# publish-license.sh — envia o pacote ao servidor de licenças e confere o
# resumo (itens 18 e 19 do §5): o envio que os oito produtos já faziam igual,
# escrito uma vez só.
#
# Uso:
#   V3R_PUBLISH_URL=<endereço> V3R_PUBLISH_TOKEN=<token> \
#   bin/publish-license.sh --version <versão> --changelog-url <url> \
#       <pacote.zip> <release.config.sh>
#
# ⚠️ O endereço do servidor e o token NUNCA moram aqui: vêm do ambiente, e quem
# os põe lá é o repositório do produto (segredo do GitHub). O token não passa
# pela linha de comando (aparece em `ps`): vai ao curl por entrada padrão.
#
# Recusa (sai com 1) quando: o servidor não devolve HTTP 200 (item 18); a
# resposta não traz o resumo; o resumo do servidor difere do calculado sobre o
# pacote local (item 19 — prova que chegou inteiro o que saiu); o endereço não
# é https (exceto o da própria máquina, para testes).
#
# Não imprime o token. Não cria release no GitHub nem tag: isso é da ação.

set -euo pipefail

erro() { echo "RECUSADO — $*" >&2; exit 1; }
uso() { sed -n '2,19p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; }

VERSION=""
CHANGELOG_URL=""
ARGS=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --version) [ "$#" -ge 2 ] || { echo "erro: --version exige valor" >&2; exit 2; }; VERSION="$2"; shift 2 ;;
    --changelog-url) [ "$#" -ge 2 ] || { echo "erro: --changelog-url exige valor" >&2; exit 2; }; CHANGELOG_URL="$2"; shift 2 ;;
    -h|--help) uso; exit 0 ;;
    -*) echo "erro: argumento desconhecido: $1" >&2; uso; exit 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done

if [ "${#ARGS[@]}" -ne 2 ] || [ -z "$VERSION" ]; then
  echo "erro: informe --version, o pacote e a declaração" >&2
  uso
  exit 2
fi
ZIP="${ARGS[0]}"
CONFIG="${ARGS[1]}"
[ -f "$ZIP" ] || { echo "erro: pacote não encontrado: $ZIP" >&2; exit 2; }
[ -f "$CONFIG" ] || { echo "erro: declaração não encontrada: $CONFIG" >&2; exit 2; }

# O campo "changelog" do release nunca vai vazio (#14, item 3): o usuário vê o
# que mudou antes de atualizar.
[ -n "$CHANGELOG_URL" ] || erro "changelog-url vazio — o release não pode sair sem a URL de novidades do produto (#14)"
[ -n "${V3R_PUBLISH_URL:-}" ] || erro "V3R_PUBLISH_URL não definido — o endereço do servidor de licenças vem do repositório do produto"
[ -n "${V3R_PUBLISH_TOKEN:-}" ] || erro "V3R_PUBLISH_TOKEN não definido — o token de publicação vem do segredo do repositório do produto"

# Token em claro só vai por canal cifrado; a exceção é a própria máquina (teste).
case "$V3R_PUBLISH_URL" in
  https://*) ;;
  http://127.0.0.1[:/]*|http://localhost[:/]*) ;;
  *) erro "o endereço de publicação precisa ser https (o token viaja no cabeçalho)" ;;
esac

RELEASE_PRODUCT_SLUG=""
# shellcheck source=/dev/null
source "$CONFIG"
[ -n "$RELEASE_PRODUCT_SLUG" ] || erro "declaração sem RELEASE_PRODUCT_SLUG"

for b in curl php sha256sum; do
  command -v "$b" >/dev/null 2>&1 || erro "'$b' não encontrado no PATH"
done

RESPONSE_FILE="$(mktemp "${TMPDIR:-/tmp}/v3r-publish.XXXXXX")"
trap 'rm -f -- "$RESPONSE_FILE"' EXIT

# `-H @-` lê os cabeçalhos da entrada padrão: o token não aparece em argv.
HTTP_CODE="$(printf 'Authorization: Bearer %s\n' "$V3R_PUBLISH_TOKEN" | curl -sS -o "$RESPONSE_FILE" -w '%{http_code}' \
  -X POST "$V3R_PUBLISH_URL" \
  -H @- \
  -F "product_slug=$RELEASE_PRODUCT_SLUG" \
  -F "version=$VERSION" \
  -F "changelog_url=$CHANGELOG_URL" \
  -F "file=@${ZIP};type=application/zip")" || HTTP_CODE="000"

echo "HTTP status: $HTTP_CODE"

# shellcheck disable=SC2016  # aspas simples: é código PHP
campo() { php -r '$d=json_decode(file_get_contents($argv[1]),true); $v=$d; foreach (explode(".",$argv[2]) as $k) { $v = is_array($v) ? ($v[$k] ?? null) : null; } echo is_scalar($v) ? $v : "";' -- "$RESPONSE_FILE" "$1"; }

# Item 18 — o envio precisa ter devolvido sucesso.
if [ "$HTTP_CODE" != "200" ]; then
  CODE="$(campo code)"; MESSAGE="$(campo message)"
  erro "item 18 (envio ao servidor de licenças): HTTP $HTTP_CODE — code=${CODE:-desconhecido} message=${MESSAGE:-sem mensagem}"
fi

# Item 19 — o resumo que o servidor registrou precisa ser o do pacote local.
SERVER_CHECKSUM="$(campo release.checksum)"
LOCAL_CHECKSUM="$(sha256sum "$ZIP" | awk '{print $1}')"
[ -n "$SERVER_CHECKSUM" ] || erro "item 19 (resumo do pacote): a resposta do servidor não trouxe o resumo — não dá para conferir"
if [ "$SERVER_CHECKSUM" != "$LOCAL_CHECKSUM" ]; then
  erro "item 19 (resumo do pacote): divergente — local=$LOCAL_CHECKSUM servidor=$SERVER_CHECKSUM"
fi

echo "Publicado no servidor de licenças. Resumo conferido: $LOCAL_CHECKSUM"
