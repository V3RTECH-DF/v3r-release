#!/usr/bin/env bash
# produto.sh — monta, em diretório temporário, um REPOSITÓRIO DE CÓDIGO de
# produto de mentira (o que o robô clona), para provar a receita de
# empacotamento de ponta a ponta: o código-fonte, a declaração com os campos de
# montagem, e um composer.json real (sem rede: a "biblioteca" é um pacote
# inline do tipo metapackage, só para o composer.lock registrar a versão).
#
# ⚠️ Source-ado pelo runner — por isso sem `set -e` aqui.

PRODUTO_VERSAO="1.0.0"
PRODUTO_LIB_VERSAO="2.5.0"

# build_produto_fixture <diretório-pai> — cria <pai>/produto
build_produto_fixture() {
  local p="$1/produto"
  mkdir -p "$p/src/includes" "$p/src/assets/build" "$p/vendor-prefixed/guzzlehttp/guzzle/src"

  cat > "$p/src/v3r-example.php" <<PHP
<?php
/**
 * Plugin Name: V3R Example
 * Version: $PRODUTO_VERSAO
 */
require __DIR__ . '/vendor/autoload.php';
PHP
  printf '=== V3R Example ===\nStable tag: %s\n' "$PRODUTO_VERSAO" > "$p/src/readme.txt"
  printf '<?php\n// nada a fazer\n' > "$p/src/uninstall.php"
  printf '## %s\n- primeira versão\n' "$PRODUTO_VERSAO" > "$p/src/CHANGELOG.md"
  printf '<?php\nnamespace V3RExample;\nclass Plugin {}\n' > "$p/src/includes/Plugin.php"
  echo "console.log(1)" > "$p/src/assets/build/app.js"
  echo "body{}" > "$p/src/assets/build/app.css"
  echo '{"app.js":"app.js"}' > "$p/src/assets/build/manifest.json"

  printf '<?php\nnamespace V3RExample\\GuzzleHttp;\nclass Client {}\n' \
    > "$p/vendor-prefixed/guzzlehttp/guzzle/src/Client.php"
  cat > "$p/vendor-prefixed/guzzlehttp/guzzle/src/Version.php" <<PHP
<?php
namespace V3RExample\GuzzleHttp;
class LibVersion {
    const CURRENT = '$PRODUTO_LIB_VERSAO';
}
PHP

  cat > "$p/composer.json" <<'JSON'
{
    "name": "acme/v3r-example",
    "type": "wordpress-plugin",
    "require": { "acme/guzzle": "2.5.0" },
    "repositories": [
        { "packagist.org": false },
        { "type": "package", "package": { "name": "acme/guzzle", "version": "2.5.0", "type": "metapackage" } }
    ],
    "autoload": {
        "psr-4": { "V3RExample\\": "src/includes/" },
        "classmap": [ "vendor-prefixed/" ]
    },
    "scripts": { "prefix": [ "composer dump-autoload" ] },
    "config": { "optimize-autoloader": true }
}
JSON
  # composer.lock gerado de verdade, sem rede (o repositório inline basta).
  ( cd "$p" && composer update --no-interaction --no-progress --quiet >/dev/null 2>&1 ) || return 1
  rm -rf "$p/vendor"   # o robô parte de um checkout limpo

  cat > "$p/release.config.sh" <<'CFG'
# shellcheck disable=SC2034
RELEASE_PRODUCT_SLUG="v3r-example"
RELEASE_TOOLING_VERSION="__VERSAO_DA_PECA__"

RELEASE_PACKAGE_COPY=(
  "src/v3r-example.php|v3r-example.php"
  "src/readme.txt|readme.txt"
  "src/uninstall.php|uninstall.php"
  "src/CHANGELOG.md|CHANGELOG.md"
  "src/includes|includes"
  "src/templates|templates|opcional"
  "src/assets/build|assets/build"
)
RELEASE_PACKAGE_ZIP_VERSION_PREFIX="v"
RELEASE_COMPOSER_DIR="."
RELEASE_PACKAGE_COMPOSER_REWRITE="src/includes/|includes/"

RELEASE_VERSION_HEADER_FILE="v3r-example.php"
RELEASE_VERSION_HEADER_REGEX="^ \\* Version: *\\K[0-9][^[:space:]]*"
RELEASE_VERSION_EXTRA_FILES=( "readme.txt|Stable tag: *\\K[0-9][^[:space:]]*" )
RELEASE_FRONT_ARTIFACTS=( "assets/build|assets/build/manifest.json" )
RELEASE_FRONT_ENQUEUED_FILES=( "assets/build/app.js" "assets/build/app.css" )
RELEASE_PREFIXED_LIBS=(
  "guzzle|vendor/guzzlehttp/guzzle|vendor-prefixed/guzzlehttp/guzzle|GuzzleHttp\\Client|V3RExample\\GuzzleHttp\\Client"
)
RELEASE_AUTOLOAD_FILE="vendor/autoload.php"
RELEASE_CLASSMAP_FILES=( "vendor/composer/autoload_classmap.php" )
RELEASE_REQUIRED_PATHS=( "v3r-example.php" "uninstall.php" "vendor/autoload.php" )
RELEASE_FORBIDDEN_DEV_PATHS=( "src" "node_modules" "tests" ".git" )
RELEASE_REQUIRE_UNINSTALL=true
RELEASE_UNINSTALL_FILE="uninstall.php"
RELEASE_REQUIRE_CHANGELOG_UPTODATE=true
RELEASE_CHANGELOG_FILE="CHANGELOG.md"
RELEASE_CHANGELOG_VERSION_REGEX="^##+ *\\[?\\K[0-9]+\\.[0-9]+\\.[0-9]+"
CFG
  # a versão esperada da peça é a do próprio repositório: subir a versão não quebra a suíte
  local versao_peca
  versao_peca="$(tr -d '[:space:]' < "$(dirname -- "${BASH_SOURCE[0]}")/../../VERSION")"
  sed -i "s/__VERSAO_DA_PECA__/$versao_peca/" "$p/release.config.sh"
}
