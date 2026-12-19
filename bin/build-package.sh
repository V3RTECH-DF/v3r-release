#!/usr/bin/env bash
# build-package.sh — a receita de empacotar (passos 1 a 6 do §8 do contrato):
# monta o pacote .zip de um produto a partir da DECLARAÇÃO dele e entrega o
# pacote DESEMPACOTADO à conferência (bin/verify-package.sh), a mesma que se
# roda sobre qualquer pacote. É esta receita — e nenhuma outra — que o robô do
# GitHub e a máquina de quem empacota chamam.
#
# Uso:
#   bin/build-package.sh [--tag <vX.Y.Z>] [--out <diretório>] [--com-testes]
#                        [--all] <diretório-do-produto> [<release.config.sh>]
#   bin/build-package.sh --print-version|--print-zip-name <produto> [<declaração>]
#
#   <diretório-do-produto>  raiz do repositório de CÓDIGO do produto.
#   <release.config.sh>     a declaração; padrão: <produto>/release.config.sh.
#   --tag <vX.Y.Z>          a tag que se pretende publicar. Sem ela, a versão
#                           esperada é a do cabeçalho do próprio produto (uso
#                           na máquina, antes de existir tag); com ela, o
#                           cabeçalho precisa ser igual à tag (falha barata,
#                           antes de compilar qualquer coisa — §8, passo 1).
#   --out <diretório>       onde o pacote é gerado (padrão: <produto>/dist).
#   --com-testes            roda RELEASE_TEST_CMD e RELEASE_LINT_CMD (itens 16
#                           e 17 do §5) depois de montar as dependências, que é
#                           quando a suíte do produto tem o que ela usa.
#   --all                   repassa à conferência: lista todas as recusas.
#
# Ordem (contrato §8, com um ajuste explicado no contrato): conferir a
# declaração e a versão -> compilar o front -> composer + Strauss -> [testes e
# análise] -> montar a árvore -> empacotar -> conferir o pacote aberto.
#
# Recusa (sai com 1) — e diz o motivo numa linha — quando:
#   - a cópia local do v3r-release não é a versão que o produto declara (§3);
#   - o cabeçalho de versão do código não é a tag;
#   - um caminho obrigatório de RELEASE_PACKAGE_COPY não existe;
#   - qualquer passo de build falha;
#   - a conferência recusa o pacote.
#
# Não cria tag, não commita, não publica e não envia nada a ninguém. Nunca
# escreve fora de --out e do diretório de trabalho do próprio produto
# (vendor/, node_modules/ e .tooling/, que o build de qualquer plugin já usa).

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd -P)"
TOOLING_ROOT="$(cd -- "$SCRIPT_DIR/.." >/dev/null 2>&1 && pwd -P)"
VERIFY="$SCRIPT_DIR/verify-package.sh"

etapa() { echo "=== $* ===" >&2; }
ok()    { echo "$*" >&2; }
morrer() { echo "RECUSADO — $*" >&2; exit 1; }
uso() { sed -n '2,36p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2; }

# ---------------------------------------------------------------------------
# Argumentos
# ---------------------------------------------------------------------------

TAG=""
OUT_DIR=""
COM_TESTES=false
VERIFY_ALL=()
PRINT=""
ARGS=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --tag)
      [ "$#" -ge 2 ] || { echo "erro: --tag exige um valor" >&2; exit 2; }
      TAG="$2"; shift 2 ;;
    --out)
      [ "$#" -ge 2 ] || { echo "erro: --out exige um valor" >&2; exit 2; }
      OUT_DIR="$2"; shift 2 ;;
    --com-testes) COM_TESTES=true; shift ;;
    --all) VERIFY_ALL=(--all); shift ;;
    --print-version) PRINT="version"; shift ;;
    --print-zip-name) PRINT="zip"; shift ;;
    -h|--help) uso; exit 0 ;;
    -*) echo "erro: argumento desconhecido: $1" >&2; uso; exit 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done

if [ "${#ARGS[@]}" -lt 1 ] || [ "${#ARGS[@]}" -gt 2 ]; then
  echo "erro: informe o diretório do produto (e, opcionalmente, a declaração)" >&2
  uso
  exit 2
fi

PRODUCT_DIR="$(cd -- "${ARGS[0]}" >/dev/null 2>&1 && pwd -P)" \
  || { echo "erro: diretório do produto não encontrado: ${ARGS[0]}" >&2; exit 2; }
CONFIG="${ARGS[1]:-$PRODUCT_DIR/release.config.sh}"
[ -f "$CONFIG" ] || { echo "erro: declaração não encontrada: $CONFIG" >&2; exit 2; }
CONFIG="$(cd -- "$(dirname -- "$CONFIG")" && pwd -P)/$(basename -- "$CONFIG")"
[ -n "$OUT_DIR" ] || OUT_DIR="$PRODUCT_DIR/dist"

# ---------------------------------------------------------------------------
# Valores de fábrica — o `source` sobrescreve só o que o produto declara
# ---------------------------------------------------------------------------

RELEASE_PRODUCT_SLUG=""
RELEASE_TOOLING_VERSION=""
RELEASE_VERSION_HEADER_FILE=""
RELEASE_VERSION_HEADER_REGEX=""
RELEASE_TEST_CMD=""
RELEASE_LINT_CMD=""

# Montagem (declarados em docs/declaracao.md, "Montagem do pacote")
RELEASE_PACKAGE_COPY=()                  # "origem|destino[|opcional]"
RELEASE_PACKAGE_ZIP_VERSION_PREFIX="v"   # slug-v1.2.3.zip ; "" -> slug-1.2.3.zip
RELEASE_FRONT_BUILD_DIRS=()              # diretórios com package.json (npm ci + build)
RELEASE_FRONT_BUILD_NODE_ENV="production"
RELEASE_NPM_ALLOW_GIT=false              # true = o front tem dependência por git (npm 12 a recusa por padrão)
RELEASE_COMPOSER_DIR=""                  # vazio = sem Composer/Strauss
RELEASE_COMPOSER_EXTRA_FLAGS=()
RELEASE_STRAUSS_VERSION=""               # vazio = não baixa o Strauss
RELEASE_STRAUSS_SHA256=""                # opcional: resumo esperado do .phar
RELEASE_PREFIX_CMD="composer run prefix"
RELEASE_PREFIXED_TREE="vendor-prefixed"
RELEASE_PACKAGE_COMPOSER_REWRITE=""      # "de|para" aplicado ao composer.json do pacote
RELEASE_LIBRARY_LOCK_NAMES=()            # "slug|vendor/pacote" -> versão esperada do composer.lock
RELEASE_EXTRA_GUARD_CMD=""               # comando do produto; recebe a raiz do pacote montado

# shellcheck source=/dev/null
source "$CONFIG"

[ -n "$RELEASE_PRODUCT_SLUG" ] || morrer "declaração incompleta — RELEASE_PRODUCT_SLUG vazio em $CONFIG"
[ -n "$RELEASE_VERSION_HEADER_FILE" ] && [ -n "$RELEASE_VERSION_HEADER_REGEX" ] \
  || morrer "declaração incompleta — RELEASE_VERSION_HEADER_FILE e RELEASE_VERSION_HEADER_REGEX são obrigatórios"
[ "${#RELEASE_PACKAGE_COPY[@]}" -gt 0 ] \
  || morrer "declaração sem RELEASE_PACKAGE_COPY — não há o que montar (docs/declaracao.md, 'Montagem do pacote')"

# ---------------------------------------------------------------------------
# Versão: lida do cabeçalho do CÓDIGO, antes de compilar qualquer coisa
# ---------------------------------------------------------------------------
# (--print-version e --print-zip-name só leem: respondem mesmo quando a cópia
# local da peça não é a que o produto declara — é o que permite à esteira
# nomear a tag e a versão no aviso de falha. Empacotar, não.)

# Onde, no código, mora o arquivo que vira RELEASE_VERSION_HEADER_FILE no
# pacote: a entrada de RELEASE_PACKAGE_COPY cujo destino é esse arquivo.
HEADER_SOURCE=""
for _e in "${RELEASE_PACKAGE_COPY[@]}"; do
  IFS='|' read -r _orig _dest _resto <<<"$_e"
  if [ "$_dest" = "$RELEASE_VERSION_HEADER_FILE" ]; then
    HEADER_SOURCE="$_orig"
    break
  fi
done
[ -n "$HEADER_SOURCE" ] \
  || morrer "RELEASE_VERSION_HEADER_FILE ($RELEASE_VERSION_HEADER_FILE) não é destino de nenhuma entrada de RELEASE_PACKAGE_COPY"
[ -f "$PRODUCT_DIR/$HEADER_SOURCE" ] \
  || morrer "item 1 (versão do cabeçalho): $HEADER_SOURCE não existe no código do produto"

VERSION="$(grep -oP -m1 -- "$RELEASE_VERSION_HEADER_REGEX" "$PRODUCT_DIR/$HEADER_SOURCE" 2>/dev/null || true)"
[ -n "$VERSION" ] \
  || morrer "item 1 (versão do cabeçalho): $HEADER_SOURCE não tem versão legível (regex declarada não casou)"

if [ -n "$TAG" ]; then
  TAG_VERSION="${TAG#v}"
  if [ "$VERSION" != "$TAG_VERSION" ]; then
    morrer "item 2 (versão do cabeçalho x tag): o cabeçalho diz $VERSION, mas a tag $TAG pede $TAG_VERSION — nada foi compilado"
  fi
fi

ZIP_NAME="${RELEASE_PRODUCT_SLUG}-${RELEASE_PACKAGE_ZIP_VERSION_PREFIX}${VERSION}.zip"

case "$PRINT" in
  version) printf '%s\n' "$VERSION"; exit 0 ;;
  zip) printf '%s\n' "$ZIP_NAME"; exit 0 ;;
esac

# ---------------------------------------------------------------------------
# §3 — a cópia local da peça precisa ser a versão que o produto declara
# ---------------------------------------------------------------------------
# Diferente da conferência (que tolera declaração sem o campo), AQUI o campo é
# obrigatório: empacotar com receita de versão não declarada é exatamente o
# que o §3 proíbe.

LOCAL_TOOLING_VERSION="$(tr -d '[:space:]' < "$TOOLING_ROOT/VERSION" 2>/dev/null || true)"
[ -n "$RELEASE_TOOLING_VERSION" ] \
  || morrer "versão do v3r-release (§3): $RELEASE_PRODUCT_SLUG não declara RELEASE_TOOLING_VERSION — sem ela não há como saber se esta receita é a que o produto espera"
if [ "$RELEASE_TOOLING_VERSION" != "$LOCAL_TOOLING_VERSION" ]; then
  morrer "versão do v3r-release (§3): a cópia local é $LOCAL_TOOLING_VERSION, mas $RELEASE_PRODUCT_SLUG espera $RELEASE_TOOLING_VERSION — atualize o v3r-release antes de empacotar"
fi

# ---------------------------------------------------------------------------
# Ferramentas necessárias (só as que a declaração usa) — falha cedo
# ---------------------------------------------------------------------------

precisa() {
  command -v "$1" >/dev/null 2>&1 || morrer "'$1' não encontrado no PATH — a declaração de $RELEASE_PRODUCT_SLUG precisa dele"
}
for _b in zip unzip php; do precisa "$_b"; done
[ -z "$RELEASE_COMPOSER_DIR" ] || precisa composer
[ "${#RELEASE_FRONT_BUILD_DIRS[@]}" -eq 0 ] || { precisa node; precisa npm; }
[ -z "$RELEASE_STRAUSS_VERSION" ] || precisa curl

# Cada entrada de RELEASE_PACKAGE_COPY precisa estar bem formada e a origem
# precisa existir — a menos que seja "opcional". Ausência de obrigatório falha
# AGORA, não depois do build: pacote incompleto nunca sai em silêncio.
check_copy_entries() {
  local e orig dest flag
  for e in "${RELEASE_PACKAGE_COPY[@]}"; do
    IFS='|' read -r orig dest flag <<<"$e"
    [ -n "$orig" ] && [ -n "$dest" ] || morrer "RELEASE_PACKAGE_COPY: entrada malformada '$e' (esperado origem|destino[|opcional])"
    case "$flag" in ""|opcional) ;; *) morrer "RELEASE_PACKAGE_COPY: marcador desconhecido '$flag' em '$e' (só 'opcional')" ;; esac
    # A saída de um build de front (src/admin/dist...) só existe DEPOIS de
    # compilar: essas entradas são conferidas na hora de copiar, não aqui.
    if [ "$flag" != "opcional" ] && ! produzido_pelo_build "$orig" && [ ! -e "$PRODUCT_DIR/$orig" ]; then
      morrer "caminho obrigatório do pacote não existe no código do produto: $orig (RELEASE_PACKAGE_COPY)"
    fi
  done
}

# produzido_pelo_build <origem> — a origem fica dentro de um diretório de build
# de front declarado.
produzido_pelo_build() {
  local d
  for d in ${RELEASE_FRONT_BUILD_DIRS[@]+"${RELEASE_FRONT_BUILD_DIRS[@]}"}; do
    case "$1" in "$d"/*) return 0 ;; esac
  done
  return 1
}
check_copy_entries

STAGE_DIR="$OUT_DIR/.stage"
PKG="$STAGE_DIR/$RELEASE_PRODUCT_SLUG"
ZIP_FILE="$OUT_DIR/$ZIP_NAME"
ok "Versão detectada: $VERSION -> $ZIP_FILE"

# ---------------------------------------------------------------------------
# Passo 3 do §8 — compilar o front
# ---------------------------------------------------------------------------

for d in ${RELEASE_FRONT_BUILD_DIRS[@]+"${RELEASE_FRONT_BUILD_DIRS[@]}"}; do
  etapa "Build do front em $d"
  [ -f "$PRODUCT_DIR/$d/package.json" ] || morrer "$d/package.json não encontrado — declarado em RELEASE_FRONT_BUILD_DIRS"
  # ⚠️ `( ... ) || morrer` DESLIGA o `set -e` dentro do subshell (o shell ignora
  # -e onde o status é testado): um `npm ci` que falha deixaria o build seguir e
  # empacotar com dependência velha ou ausente. Por isso o bloco roda como
  # comando simples (com o -e do próprio subshell ligado) e o status é lido
  # depois — nunca com `|| ...` ou `if !` em volta.
  set +e
  (
    set -e
    cd "$PRODUCT_DIR/$d"
    # Dependência por git (ex.: o pacote de tela da família) é decisão do
    # produto; o npm 12 passou a recusá-la por padrão.
    if [ "$RELEASE_NPM_ALLOW_GIT" = "true" ]; then export npm_config_allow_git=all; fi
    # Sem auditoria nem patrocínio: chamadas de rede depois de instalar, que
    # já penduraram build por minutos.
    npm ci --no-audit --no-fund
    if [ -n "$RELEASE_FRONT_BUILD_NODE_ENV" ]; then
      NODE_ENV="$RELEASE_FRONT_BUILD_NODE_ENV" npm run build
    else
      npm run build
    fi
  ) >&2
  _st=$?
  set -e
  [ "$_st" -eq 0 ] || morrer "o build do front em $d falhou"
done

# ---------------------------------------------------------------------------
# Passo 4 do §8 — Composer (com dev) e Strauss
# ---------------------------------------------------------------------------

if [ -n "$RELEASE_COMPOSER_DIR" ]; then
  etapa "Composer (com dev)${RELEASE_STRAUSS_VERSION:+ e Strauss $RELEASE_STRAUSS_VERSION}"
  set +e
  (
    set -e
    cd "$PRODUCT_DIR/$RELEASE_COMPOSER_DIR"
    # extra.strauss.delete_vendor_packages=true APAGA o pacote-fonte de vendor/
    # depois de prefixar. Sem reinstalar antes, um build repetido "sucede" sem
    # copiar nada e a árvore prefixada sai vazia em silêncio.
    composer install --no-interaction --no-progress \
      ${RELEASE_COMPOSER_EXTRA_FLAGS[@]+"${RELEASE_COMPOSER_EXTRA_FLAGS[@]}"}

    if [ -n "$RELEASE_STRAUSS_VERSION" ]; then
      # Strauss como .phar standalone: como require-dev ele quebra. O marcador
      # de versão evita reaproveitar um .phar antigo.
      if [ ! -f .tooling/strauss.phar ] || [ "$(cat .tooling/strauss.version 2>/dev/null || true)" != "$RELEASE_STRAUSS_VERSION" ]; then
        mkdir -p .tooling
        curl -fsSL --retry 5 --retry-delay 5 --retry-all-errors -o .tooling/strauss.phar.tmp \
          "https://github.com/BrianHenryIE/strauss/releases/download/${RELEASE_STRAUSS_VERSION}/strauss.phar"
        if [ -n "$RELEASE_STRAUSS_SHA256" ]; then
          got="$(sha256sum .tooling/strauss.phar.tmp | awk '{print $1}')"
          if [ "$got" != "$RELEASE_STRAUSS_SHA256" ]; then
            rm -f .tooling/strauss.phar.tmp
            echo "o .phar do Strauss baixado tem resumo $got, mas a declaração espera $RELEASE_STRAUSS_SHA256" >&2
            exit 1
          fi
        fi
        mv .tooling/strauss.phar.tmp .tooling/strauss.phar
        printf '%s\n' "$RELEASE_STRAUSS_VERSION" > .tooling/strauss.version
      fi
    fi

    if [ -n "$RELEASE_PREFIX_CMD" ]; then
      # O Strauss valida a config do Composer mais estritamente que o `composer
      # install` e recusa o github-oauth que o runner injeta. Só no GitHub
      # Actions: isto mexe na config GLOBAL do Composer, descartável no runner.
      if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
        composer config -g --unset github-oauth.github.com || true
        COMPOSER_AUTH='{}' bash -c "$RELEASE_PREFIX_CMD"
      else
        bash -c "$RELEASE_PREFIX_CMD"
      fi
    fi
  ) >&2
  _st=$?
  set -e
  [ "$_st" -eq 0 ] || morrer "Composer/Strauss falhou"
fi

# ---------------------------------------------------------------------------
# Passo 2 do §8 — testes e análise (itens 16 e 17), só com --com-testes
# ---------------------------------------------------------------------------
# ⚠️ Ajuste de ordem frente ao §8 original (teste antes de compilar): a suíte
# de um plugin precisa do front compilado e da árvore prefixada (PHPUnit
# carrega a v3r-core prefixada; testes de JS leem o CSS construído). Por isso
# rodam depois do passo 4, e ainda antes de montar e publicar qualquer coisa.

if [ "$COM_TESTES" = true ]; then
  if [ -n "$RELEASE_TEST_CMD" ]; then
    etapa "Testes: $RELEASE_TEST_CMD"
    ( cd "$PRODUCT_DIR" && bash -c "$RELEASE_TEST_CMD" ) >&2 || morrer "item 16 (suíte de testes): '$RELEASE_TEST_CMD' saiu com falha"
  fi
  if [ -n "$RELEASE_LINT_CMD" ]; then
    etapa "Análise: $RELEASE_LINT_CMD"
    ( cd "$PRODUCT_DIR" && bash -c "$RELEASE_LINT_CMD" ) >&2 || morrer "item 17 (análise estática e estilo): '$RELEASE_LINT_CMD' saiu com falha"
  fi
fi

# ---------------------------------------------------------------------------
# Passo 4 do §8 (cont.) — a árvore do pacote
# ---------------------------------------------------------------------------

etapa "Montando a árvore do pacote"
mkdir -p "$OUT_DIR"
# Só se apaga o que esta receita criou: o palco e o pacote anterior de MESMO nome.
rm -rf "$STAGE_DIR"
rm -f "$ZIP_FILE"
mkdir -p "$PKG"

for e in "${RELEASE_PACKAGE_COPY[@]}"; do
  IFS='|' read -r orig dest flag <<<"$e"
  if [ ! -e "$PRODUCT_DIR/$orig" ]; then
    [ "$flag" = "opcional" ] && continue
    # Falha ALTO: pacote incompleto nunca sai em silêncio (o front não gerou
    # o que a declaração diz que gera, por exemplo).
    morrer "caminho obrigatório do pacote não existe no código do produto: $orig (RELEASE_PACKAGE_COPY) — depois do build"
  fi
  mkdir -p "$PKG/$(dirname -- "$dest")"
  cp -R "$PRODUCT_DIR/$orig" "$PKG/$dest"
done

if [ -n "$RELEASE_COMPOSER_DIR" ]; then
  etapa "Vendor de produção e autoloader do pacote"
  set +e
  (
    set -e
    cd "$PRODUCT_DIR/$RELEASE_COMPOSER_DIR"
    COMPOSER_VENDOR_DIR="$PKG/vendor" composer install \
      --no-dev --optimize-autoloader --no-interaction --no-progress \
      ${RELEASE_COMPOSER_EXTRA_FLAGS[@]+"${RELEASE_COMPOSER_EXTRA_FLAGS[@]}"}
    if [ -d "$RELEASE_PREFIXED_TREE" ]; then
      cp -R "$RELEASE_PREFIXED_TREE" "$PKG/"
    fi
    # O autoloader é regerado com cwd no pacote: é esse passo que recalcula os
    # caminhos do classmap para dentro dele.
    if [ -n "$RELEASE_PACKAGE_COMPOSER_REWRITE" ]; then
      sed "s#${RELEASE_PACKAGE_COMPOSER_REWRITE%%|*}#${RELEASE_PACKAGE_COMPOSER_REWRITE#*|}#" composer.json > "$PKG/composer.json"
    else
      cp composer.json "$PKG/composer.json"
    fi
    ( cd "$PKG" && composer dump-autoload --no-dev --optimize --no-interaction \
        ${RELEASE_COMPOSER_EXTRA_FLAGS[@]+"${RELEASE_COMPOSER_EXTRA_FLAGS[@]}"} )
    rm -f "$PKG/composer.json"
  ) >&2
  _st=$?
  set -e
  [ "$_st" -eq 0 ] || morrer "montagem do vendor de produção falhou"
fi

if [ -n "$RELEASE_EXTRA_GUARD_CMD" ]; then
  etapa "Guarda própria do produto: $RELEASE_EXTRA_GUARD_CMD"
  ( cd "$PRODUCT_DIR" && bash -c "$RELEASE_EXTRA_GUARD_CMD" -- "$PKG" ) >&2 \
    || morrer "a guarda própria do produto (RELEASE_EXTRA_GUARD_CMD) recusou o pacote"
fi

# ---------------------------------------------------------------------------
# Passo 5 do §8 — empacotar
# ---------------------------------------------------------------------------
# O Strauss extrai alguns pacotes com diretórios 0700, ilegíveis pelo usuário
# do servidor web — normaliza antes de zipar.

etapa "Normalizando permissões e empacotando"
find "$PKG" -type d -exec chmod 755 {} \;
find "$PKG" -type f -exec chmod 644 {} \;
( cd "$STAGE_DIR" && zip -r -q -X "$ZIP_FILE" "$RELEASE_PRODUCT_SLUG" )
rm -rf "$STAGE_DIR"

# ---------------------------------------------------------------------------
# Passo 6 do §8 — conferir o pacote ABERTO (o item 20 pega a versão da
# biblioteca no composer.lock um instante antes)
# ---------------------------------------------------------------------------

LIB_ARGS=()
for e in ${RELEASE_LIBRARY_LOCK_NAMES[@]+"${RELEASE_LIBRARY_LOCK_NAMES[@]}"}; do
  slug="${e%%|*}"; pacote="${e#*|}"
  lock="$PRODUCT_DIR/${RELEASE_COMPOSER_DIR:-.}/composer.lock"
  [ -f "$lock" ] || { rm -f "$ZIP_FILE"; morrer "RELEASE_LIBRARY_LOCK_NAMES cita '$pacote', mas $lock não existe"; }
  # shellcheck disable=SC2016  # aspas simples: é código PHP
  v="$(php -r '
    $d = json_decode(file_get_contents($argv[1]), true);
    foreach (array_merge($d["packages"] ?? [], $d["packages-dev"] ?? []) as $p) {
      if (($p["name"] ?? "") === $argv[2]) { echo ltrim($p["version"], "v"); exit(0); }
    }
    exit(1);
  ' -- "$lock" "$pacote")" || { rm -f "$ZIP_FILE"; morrer "$pacote não consta no composer.lock — não há versão esperada para '$slug'"; }
  LIB_ARGS+=(--expected-lib-version "$slug=$v")
done

etapa "Conferindo o pacote desempacotado"
if ! "$VERIFY" ${VERIFY_ALL[@]+"${VERIFY_ALL[@]}"} --expected-version "$VERSION" \
      ${LIB_ARGS[@]+"${LIB_ARGS[@]}"} "$ZIP_FILE" "$CONFIG" >&2; then
  rm -f "$ZIP_FILE"
  morrer "a conferência recusou o pacote (acima) — o .zip foi removido"
fi

ok "=== Pacote OK: $ZIP_FILE ==="
printf '%s\n' "$ZIP_FILE"
