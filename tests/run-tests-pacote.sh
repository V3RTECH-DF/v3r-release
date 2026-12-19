#!/usr/bin/env bash
# run-tests-pacote.sh — testes da receita de empacotamento (bin/build-package.sh),
# do envio ao servidor de licenças (bin/publish-license.sh) e do aviso de falha
# da esteira (bin/check-release-state.sh e bin/open-failure-issue.sh).
# Bash puro, sem rede: o servidor de licenças é um servidor local de mentira, o
# `gh` é um substituto no PATH do teste, e o composer resolve um pacote inline.
#
# Uso: tests/run-tests-pacote.sh   (também chamado no fim de tests/run-tests.sh)

set -uo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd -P)"
BUILD="$REPO_ROOT/bin/build-package.sh"
PUBLISH="$REPO_ROOT/bin/publish-license.sh"
ESTADO="$REPO_ROOT/bin/check-release-state.sh"
ISSUE="$REPO_ROOT/bin/open-failure-issue.sh"

# shellcheck disable=SC1091
source "$REPO_ROOT/tests/lib/runner.sh"
# shellcheck disable=SC1091
source "$REPO_ROOT/tests/lib/produto.sh"

# O composer do teste nunca toca a configuração nem o cache reais de ninguém.
novo_wd
export COMPOSER_HOME="$NOVO_WD/composer-home"
export COMPOSER_CACHE_DIR="$NOVO_WD/composer-cache"
export COMPOSER_NO_INTERACTION=1

# Um produto-fixture já com composer.lock é caro (composer update): monta uma
# vez e copia para cada teste.
novo_wd
MODELO_PRODUTO="$NOVO_WD"
if ! build_produto_fixture "$MODELO_PRODUTO"; then
  echo "FALHOU — não consegui montar o produto-fixture (composer update offline)" >&2
  exit 1
fi

# prepara_produto — copia o modelo; deixa PP_WD (pasta de trabalho), PP_DIR
# (o produto), PP_CFG (a declaração) e PP_OUT (onde sai o pacote).
prepara_produto() {
  novo_wd
  PP_WD="$NOVO_WD"
  cp -R "$MODELO_PRODUTO/produto" "$PP_WD/produto"
  PP_DIR="$PP_WD/produto"
  PP_CFG="$PP_DIR/release.config.sh"
  PP_OUT="$PP_WD/saida"
}

# ---------------------------------------------------------------------------
# Empacotamento — o caminho feliz e a cópia da declaração
# ---------------------------------------------------------------------------

test_pacote_monta_e_confere() {
  prepara_produto
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_ok || return
  local zip="$PP_OUT/v3r-example-v1.0.0.zip"
  if [ ! -f "$zip" ]; then fail "não gerou $zip. Saída:
$OUT"; return; fi
  local conteudo
  conteudo="$(unzip -Z1 "$zip")"
  # a pasta raiz é o identificador; o que foi declarado viajou; a fonte não
  for esperado in "v3r-example/v3r-example.php" "v3r-example/includes/Plugin.php" \
                  "v3r-example/vendor/autoload.php" "v3r-example/assets/build/manifest.json" \
                  "v3r-example/vendor-prefixed/guzzlehttp/guzzle/src/Client.php"; do
    grep -qxF "$esperado" <<<"$conteudo" || { fail "faltou $esperado no pacote"; return; }
  done
  if grep -q '^v3r-example/src/' <<<"$conteudo"; then fail "a fonte src/ foi para o pacote"; return; fi
  # o pacote saiu com o classmap reescrito para includes/ (e não src/includes/)
  local classmap
  classmap="$(unzip -p "$zip" "v3r-example/vendor/composer/autoload_classmap.php")"
  if grep -q 'src/includes' <<<"$classmap"; then
    fail "o classmap do pacote ainda aponta para src/includes/"; return
  fi
  ok
}

test_print_version_e_nome_do_zip() {
  prepara_produto
  roda "$BUILD" --print-version "$PP_DIR"
  espera_ok || return
  [ "$OUT" = "1.0.0" ] || { fail "versão impressa '$OUT'"; return; }
  roda "$BUILD" --print-zip-name "$PP_DIR"
  [ "$OUT" = "v3r-example-v1.0.0.zip" ] || { fail "nome impresso '$OUT'"; return; }
  ok
}

# ---------------------------------------------------------------------------
# §3 — a cópia local da peça precisa ser a versão que o produto declara
# ---------------------------------------------------------------------------

test_secao3_versao_da_peca_diferente_recusa_e_nao_empacota() {
  prepara_produto
  sed -i 's/^RELEASE_TOOLING_VERSION=.*/RELEASE_TOOLING_VERSION="9.9.9"/' "$PP_CFG"
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_recusa "versão do v3r-release (§3)" || return
  if [ -e "$PP_OUT" ] && [ -n "$(ls -A "$PP_OUT")" ]; then fail "gerou pacote mesmo recusando"; return; fi
  if [ -e "$PP_DIR/vendor" ]; then fail "rodou o composer antes de recusar"; return; fi
  ok
}

test_secao3_declaracao_sem_versao_da_peca_recusa() {
  prepara_produto
  sed -i '/^RELEASE_TOOLING_VERSION=/d' "$PP_CFG"
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_recusa "não declara RELEASE_TOOLING_VERSION" || return
  ok
}

# ---------------------------------------------------------------------------
# Item 2 — cabeçalho x tag, antes de compilar qualquer coisa
# ---------------------------------------------------------------------------

test_tag_igual_ao_cabecalho_passa() {
  prepara_produto
  roda "$BUILD" --tag v1.0.0 --out "$PP_OUT" "$PP_DIR"
  espera_ok || return
  ok
}

test_tag_diferente_do_cabecalho_recusa_antes_de_compilar() {
  prepara_produto
  roda "$BUILD" --tag v1.0.1 --out "$PP_OUT" "$PP_DIR"
  espera_recusa "item 2 (versão do cabeçalho x tag)" || return
  if [ -e "$PP_DIR/vendor" ]; then fail "compilou (composer) antes de recusar a tag"; return; fi
  ok
}

# ---------------------------------------------------------------------------
# Montagem — obrigatório x opcional
# ---------------------------------------------------------------------------

test_caminho_obrigatorio_ausente_recusa() {
  prepara_produto
  rm -f "$PP_DIR/src/uninstall.php"
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_recusa "caminho obrigatório do pacote não existe no código do produto: src/uninstall.php" || return
  ok
}

# Lado "não deve": o opcional ausente (src/templates não existe no fixture) não
# recusa — o teste de caminho feliz acima já o cobre; aqui o oposto, o
# opcional PRESENTE viaja.
test_caminho_opcional_presente_viaja() {
  prepara_produto
  mkdir -p "$PP_DIR/src/templates"
  echo "<p>oi</p>" > "$PP_DIR/src/templates/a.php"
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_ok || return
  local conteudo
  conteudo="$(unzip -Z1 "$PP_OUT/v3r-example-v1.0.0.zip")"
  grep -qxF "v3r-example/templates/a.php" <<<"$conteudo" \
    || { fail "o opcional presente não viajou"; return; }
  ok
}

# ---------------------------------------------------------------------------
# A conferência roda sobre o pacote ABERTO — e um pacote recusado não sobra
# ---------------------------------------------------------------------------

test_conferencia_recusa_o_pacote_montado_e_remove_o_zip() {
  prepara_produto
  # o defeito só existe depois da montagem: a declaração manda copiar uma pasta
  # de testes para dentro do pacote, e o item 14 a proíbe.
  mkdir -p "$PP_DIR/src/tests"
  echo "<?php" > "$PP_DIR/src/tests/a.php"
  sed -i 's#^RELEASE_PACKAGE_COPY=(#RELEASE_PACKAGE_COPY=(\n  "src/tests|tests"#' "$PP_CFG"
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_recusa "item 14 (fonte de desenvolvimento): tests" || return
  espera_recusa "a conferência recusou o pacote" || return
  if ls "$PP_OUT"/*.zip >/dev/null 2>&1; then fail "o .zip recusado ficou no disco"; return; fi
  ok
}

# Diretório 0700 (o que o Strauss deixa) é normalizado antes de zipar: sem a
# normalização, o item 15 da conferência recusaria.
test_permissoes_sao_normalizadas_antes_de_empacotar() {
  prepara_produto
  chmod 700 "$PP_DIR/src/includes"
  chmod 600 "$PP_DIR/src/includes/Plugin.php"
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_ok || return
  ok
}

# ---------------------------------------------------------------------------
# Front compilado — a saída do build só existe depois dele
# ---------------------------------------------------------------------------

# declara_front <script-de-build> — acrescenta ao produto um front que o `npm`
# compila (sem dependência nenhuma, para rodar sem rede) e a entrada de cópia
# da saída, que NÃO existe antes do build.
declara_front() {
  mkdir -p "$PP_DIR/src/admin"
  cat > "$PP_DIR/src/admin/package.json" <<JSON
{ "name": "admin", "version": "0.0.0", "private": true, "scripts": { "build": "$1" } }
JSON
  cat > "$PP_DIR/src/admin/package-lock.json" <<'JSON'
{ "name": "admin", "version": "0.0.0", "lockfileVersion": 3, "requires": true, "packages": { "": { "name": "admin", "version": "0.0.0" } } }
JSON
  cat >> "$PP_CFG" <<'CFG'
RELEASE_FRONT_BUILD_DIRS=( "src/admin" )
RELEASE_PACKAGE_COPY+=( "src/admin/dist|admin/dist" )
RELEASE_REQUIRED_PATHS+=( "admin/dist/app.js" )
CFG
}

test_front_compilado_entra_no_pacote() {
  prepara_produto
  declara_front "mkdir -p dist && echo compilado > dist/app.js"
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_ok || return
  local conteudo
  conteudo="$(unzip -Z1 "$PP_OUT/v3r-example-v1.0.0.zip")"
  grep -qxF "v3r-example/admin/dist/app.js" <<<"$conteudo" || { fail "a saída do build não viajou"; return; }
  ok
}

# O lado "não deve": o build que NÃO gera o que a declaração diz que gera recusa
# — pacote sem o compilado foi exatamente o defeito do Solidário 2.26.2.
test_front_que_nao_gerou_a_saida_declarada_recusa() {
  prepara_produto
  declara_front "echo nada-gerado"
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_recusa "caminho obrigatório do pacote não existe no código do produto: src/admin/dist" || return
  if ls "$PP_OUT"/*.zip >/dev/null 2>&1; then fail "gerou pacote sem o compilado"; return; fi
  ok
}

test_front_com_build_que_falha_recusa() {
  prepara_produto
  declara_front "exit 3"
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_recusa "o build do front em src/admin falhou" || return
  ok
}


# Armadilha do shell: `( ... ) || morrer` desliga o `set -e` dentro do subshell.
# Sem o cuidado, o `npm ci` que falha (aqui: sem package-lock.json) deixaria o
# `npm run build` rodar e empacotar do mesmo jeito. O marcador prova que o build
# NÃO rodou depois do install que falhou.
test_front_com_npm_ci_que_falha_nao_segue_para_o_build() {
  prepara_produto
  declara_front "touch '$PP_WD/build-rodou' && mkdir -p dist && echo x > dist/app.js"
  rm -f "$PP_DIR/src/admin/package-lock.json"
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_recusa "o build do front em src/admin falhou" || return
  if [ -e "$PP_WD/build-rodou" ]; then fail "o build rodou depois de um npm ci que falhou"; return; fi
  if ls "$PP_OUT"/*.zip >/dev/null 2>&1; then fail "gerou pacote com o install do front falho"; return; fi
  ok
}

# RELEASE_NPM_ALLOW_GIT: o npm 12 recusa dependência por git por padrão; o
# produto que a tem declara. Os dois lados: sem a declaração a variável não vai.
test_front_allow_git_so_quando_declarado() {
  prepara_produto
  declara_front "mkdir -p dist && echo \\\"[\$npm_config_allow_git]\\\" > dist/app.js"
  roda env -u npm_config_allow_git "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_ok || return
  local sem
  sem="$(unzip -p "$PP_OUT/v3r-example-v1.0.0.zip" v3r-example/admin/dist/app.js)"
  grep -qF '[]' <<<"$sem" || { fail "sem declarar, allow_git não devia ir: $sem"; return; }
  echo 'RELEASE_NPM_ALLOW_GIT=true' >> "$PP_CFG"
  roda env -u npm_config_allow_git "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_ok || return
  local com
  com="$(unzip -p "$PP_OUT/v3r-example-v1.0.0.zip" v3r-example/admin/dist/app.js)"
  grep -qF '[all]' <<<"$com" || { fail "declarado, allow_git devia ser 'all': $com"; return; }
  ok
}

# ---------------------------------------------------------------------------
# Item 20 — a versão da biblioteca vem do composer.lock e é conferida no pacote
# ---------------------------------------------------------------------------

declara_item20() {
  cat >> "$PP_CFG" <<'CFG'
RELEASE_LIBRARY_LOCK_NAMES=( "guzzle|acme/guzzle" )
RELEASE_LIBRARY_VERSION_FILES=(
  "guzzle|src/Version.php|const CURRENT = '\\K[0-9]+\\.[0-9]+\\.[0-9]+"
)
CFG
}

test_item20_versao_do_lock_bate_com_a_do_pacote() {
  prepara_produto
  declara_item20
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_ok || return
  ok
}

# O caso real da V3RCore-Code#44: a árvore prefixada embutida é de uma versão
# mais velha que a do composer.lock.
test_item20_arvore_prefixada_defasada_em_relacao_ao_lock_recusa() {
  prepara_produto
  declara_item20
  sed -i "s/2\.5\.0/2.4.0/" "$PP_DIR/vendor-prefixed/guzzlehttp/guzzle/src/Version.php"
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_recusa "item 20 (versão da biblioteca guzzle): o pacote traz 2.4.0, mas o build esperava 2.5.0" || return
  ok
}

test_item20_pacote_fora_do_lock_recusa() {
  prepara_produto
  declara_item20
  sed -i 's#acme/guzzle"#acme/outro"#' "$PP_CFG"
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_recusa "acme/outro não consta no composer.lock" || return
  ok
}

# ---------------------------------------------------------------------------
# Itens 16 e 17 — testes e análise só rodam com --com-testes (o robô os pede)
# ---------------------------------------------------------------------------

test_testes_vermelhos_recusam_com_flag() {
  prepara_produto
  echo 'RELEASE_TEST_CMD="exit 1"' >> "$PP_CFG"
  roda "$BUILD" --com-testes --out "$PP_OUT" "$PP_DIR"
  espera_recusa "item 16 (suíte de testes)" || return
  if ls "$PP_OUT"/*.zip >/dev/null 2>&1; then fail "gerou pacote com a suíte vermelha"; return; fi
  ok
}

test_analise_reprovada_recusa_com_flag() {
  prepara_produto
  echo 'RELEASE_LINT_CMD="exit 1"' >> "$PP_CFG"
  roda "$BUILD" --com-testes --out "$PP_OUT" "$PP_DIR"
  espera_recusa "item 17 (análise estática e estilo)" || return
  ok
}

# Os dois lados: sem a flag o comando não roda (uso na máquina), e com a flag e
# comando verde, roda de verdade — o marcador prova que não foi só pulado.
test_testes_verdes_rodam_so_com_a_flag() {
  prepara_produto
  echo "RELEASE_TEST_CMD='touch \"$PP_WD/rodou-teste\"'" >> "$PP_CFG"
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_ok || return
  if [ -e "$PP_WD/rodou-teste" ]; then fail "rodou o teste sem --com-testes"; return; fi
  roda "$BUILD" --com-testes --out "$PP_OUT" "$PP_DIR"
  espera_ok || return
  [ -e "$PP_WD/rodou-teste" ] || { fail "com --com-testes o comando de teste não rodou"; return; }
  ok
}

# ---------------------------------------------------------------------------
# Guarda própria do produto (a que só ele sabe fazer) — recebe o pacote montado
# ---------------------------------------------------------------------------

test_guarda_propria_recusa_e_recebe_o_pacote_montado() {
  prepara_produto
  # a guarda só passa se a raiz do pacote que recebe TEM o arquivo principal —
  # prova que ela roda sobre o pacote montado, não sobre o código-fonte.
  cat >> "$PP_CFG" <<'CFG'
RELEASE_EXTRA_GUARD_CMD='test -f "$1/v3r-example.php" && test ! -e "$1/src"'
CFG
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_ok || return
  cat >> "$PP_CFG" <<'CFG'
RELEASE_EXTRA_GUARD_CMD='test -e "$1/arquivo-que-nao-existe"'
CFG
  roda "$BUILD" --out "$PP_OUT" "$PP_DIR"
  espera_recusa "a guarda própria do produto" || return
  ok
}

# ---------------------------------------------------------------------------
# Publicação no servidor de licenças (itens 18 e 19) — servidor local de mentira
# ---------------------------------------------------------------------------

MOCK_PID=""
MOCK_LOG=""
MOCK_URL=""
TOKEN_FICTICIO="tok-ficticio-nao-e-segredo-9f3a"

para_mock() {
  if [ -n "$MOCK_PID" ]; then kill "$MOCK_PID" 2>/dev/null; wait "$MOCK_PID" 2>/dev/null; MOCK_PID=""; fi
}
trap 'para_mock; cleanup_all' EXIT

sobe_mock() {
  novo_wd
  MOCK_WD="$NOVO_WD"
  MOCK_LOG="$MOCK_WD/registro.jsonl"
  : > "$MOCK_LOG"
  python3 -I "$REPO_ROOT/tests/lib/licenca-mock.py" --registro "$MOCK_LOG" --porta-em "$MOCK_WD/porta" &
  MOCK_PID=$!
  for _ in $(seq 1 50); do [ -s "$MOCK_WD/porta" ] && break; sleep 0.1; done
  [ -s "$MOCK_WD/porta" ] || { echo "o servidor de mentira não subiu" >&2; return 1; }
  MOCK_URL="http://127.0.0.1:$(cat "$MOCK_WD/porta")"
}

# publica_em <modo> — empacota o produto-fixture e publica no modo do mock.
publica_em() {
  local modo="$1"
  prepara_produto
  "$BUILD" --out "$PP_OUT" "$PP_DIR" >/dev/null 2>&1 || { fail "não montou o pacote da fixture"; return 1; }
  sobe_mock || return 1
  PUB_ZIP="$PP_OUT/v3r-example-v1.0.0.zip"
  roda env V3R_PUBLISH_URL="$MOCK_URL/$modo" V3R_PUBLISH_TOKEN="$TOKEN_FICTICIO" \
    "$PUBLISH" --version 1.0.0 --changelog-url "https://docs.exemplo.invalid/novidades/" "$PUB_ZIP" "$PP_CFG"
  para_mock
}

test_publica_ok_confere_resumo_e_envia_os_campos() {
  publica_em ok || return
  espera_ok || return
  grep -qF "Resumo conferido" <<<"$OUT" || { fail "não confirmou o resumo. Saída:
$OUT"; return; }
  local reg
  reg="$(cat "$MOCK_LOG")"
  grep -qF '"product_slug": "v3r-example"' <<<"$reg" || { fail "slug não enviado: $reg"; return; }
  grep -qF '"version": "1.0.0"' <<<"$reg" || { fail "versão não enviada: $reg"; return; }
  grep -qF '"changelog_url": "https://docs.exemplo.invalid/novidades/"' <<<"$reg" || { fail "changelog não enviado: $reg"; return; }
  grep -qF "\"authorization\": \"Bearer $TOKEN_FICTICIO\"" <<<"$reg" || { fail "token não enviado no cabeçalho"; return; }
  # o token nunca aparece na saída do script
  if grep -qF "$TOKEN_FICTICIO" <<<"$OUT"; then fail "o token vazou na saída"; return; fi
  ok
}

test_publica_http_de_erro_recusa_item_18() {
  publica_em recusa || return
  espera_recusa "item 18 (envio ao servidor de licenças): HTTP 422 — code=slug_mismatch" || return
  ok
}

test_publica_erro_interno_recusa_item_18() {
  publica_em falha || return
  espera_recusa "item 18" || return
  ok
}

test_publica_sem_resumo_recusa_item_19() {
  publica_em sem-resumo || return
  espera_recusa "item 19 (resumo do pacote): a resposta do servidor não trouxe o resumo" || return
  ok
}

test_publica_resumo_diferente_recusa_item_19() {
  publica_em resumo-errado || return
  espera_recusa "item 19 (resumo do pacote): divergente" || return
  ok
}

test_publica_sem_endereco_ou_sem_token_recusa() {
  prepara_produto
  "$BUILD" --out "$PP_OUT" "$PP_DIR" >/dev/null 2>&1 || { fail "não montou"; return; }
  local zip="$PP_OUT/v3r-example-v1.0.0.zip"
  roda env -u V3R_PUBLISH_URL V3R_PUBLISH_TOKEN=x "$PUBLISH" --version 1.0.0 --changelog-url u "$zip" "$PP_CFG"
  espera_recusa "V3R_PUBLISH_URL não definido" || return
  roda env -u V3R_PUBLISH_TOKEN V3R_PUBLISH_URL=http://127.0.0.1:1/x "$PUBLISH" --version 1.0.0 --changelog-url u "$zip" "$PP_CFG"
  espera_recusa "V3R_PUBLISH_TOKEN não definido" || return
  ok
}

# O token em claro não pode ir por canal aberto; changelog vazio não publica.
test_publica_recusa_endereco_sem_https_e_changelog_vazio() {
  prepara_produto
  "$BUILD" --out "$PP_OUT" "$PP_DIR" >/dev/null 2>&1 || { fail "não montou"; return; }
  local zip="$PP_OUT/v3r-example-v1.0.0.zip"
  roda env V3R_PUBLISH_URL=http://exemplo.invalid/x V3R_PUBLISH_TOKEN=x "$PUBLISH" --version 1.0.0 --changelog-url u "$zip" "$PP_CFG"
  espera_recusa "precisa ser https" || return
  roda env V3R_PUBLISH_URL=https://exemplo.invalid/x V3R_PUBLISH_TOKEN=x "$PUBLISH" --version 1.0.0 --changelog-url "" "$zip" "$PP_CFG"
  espera_recusa "changelog-url vazio" || return
  ok
}


# ---------------------------------------------------------------------------
# As duas comparações da #41 (release x tag; tag x código) — gh de mentira
# ---------------------------------------------------------------------------

# prepara_gh <tags> <último-release|-> — monta o stub de `gh` e o produto
# (cabeçalho 1.0.0). Deixa GH_DIR e GH_PATH (PATH com o stub na frente).
prepara_gh() {
  prepara_produto
  GH_DIR="$PP_WD/gh"
  mkdir -p "$GH_DIR/bin"
  cp "$REPO_ROOT/tests/lib/gh-stub.sh" "$GH_DIR/bin/gh"
  tr " " "\n" <<<"$1" > "$GH_DIR/tags.txt"
  if [ "$2" != "-" ]; then echo "$2" > "$GH_DIR/latest.txt"; fi
  : > "$GH_DIR/registro.log"
}

roda_estado() {
  roda env GH_STUB_DIR="$GH_DIR" PATH="$GH_DIR/bin:$PATH" "$ESTADO" --repo acme/exemplo "$@" "$PP_DIR"
}

test_estado_tudo_confere() {
  prepara_gh "v0.9.0 v1.0.0" "v1.0.0"
  roda_estado
  espera_ok || return
  ok
}

# Comparação 1 diverge e a 2 confere: a tag existe, o release não (o caso do Flow).
test_estado_release_atras_da_tag_diverge_so_na_comparacao_1() {
  prepara_gh "v0.9.0 v1.0.0" "v0.9.0"
  roda_estado
  espera_recusa "comparação 1 (release x tag): o último release é 'v0.9.0', mas a última tag é 'v1.0.0'" || return
  if grep -qF "comparação 2" <<<"$OUT"; then fail "acusou a comparação 2, que confere. Saída:
$OUT"; return; fi
  ok
}

test_estado_sem_nenhum_release_diverge() {
  prepara_gh "v1.0.0" "-"
  roda_estado
  espera_recusa "o último release é 'nenhum'" || return
  ok
}

# Comparação 2 diverge e a 1 confere: tag num commit cujo cabeçalho diz outra
# versão (o "tag descartável com versão divergente" da #41).
test_estado_tag_diferente_do_codigo_diverge_so_na_comparacao_2() {
  prepara_gh "v1.0.0 v1.0.1" "v1.0.1"
  roda_estado
  espera_recusa "comparação 2 (tag x código): a última tag é 'v1.0.1', mas o cabeçalho do código diz '1.0.0'" || return
  if grep -qF "comparação 1" <<<"$OUT"; then fail "acusou a comparação 1, que confere. Saída:
$OUT"; return; fi
  ok
}

# A última tag é a MAIOR por versão, não a última da lista nem a alfabética:
# v1.10.0 > v1.9.0, e o release v1.10.0 confere. A ordem alfabética escolheria
# v1.9.0 e acusaria divergência falsa.
test_estado_ultima_tag_e_por_versao_nao_alfabetica() {
  prepara_gh "v1.9.0 v1.10.0 v1.2.0" "v1.10.0"
  sed -i 's/^ \* Version:.*/ * Version: 1.10.0/' "$PP_DIR/src/v3r-example.php"
  roda_estado
  espera_ok || return
  ok
}

# Não conseguir consultar não é "passou": erro de servidor sai com 2.
test_estado_erro_da_api_nao_passa_em_silencio() {
  prepara_gh "v1.0.0" "v1.0.0"
  touch "$GH_DIR/erro-api"
  roda_estado
  if [ "$RC" -ne 2 ]; then fail "esperava saída 2, veio $RC. Saída:
$OUT"; return; fi
  ok
}

test_estado_resumo_traz_as_duas_comparacoes() {
  prepara_gh "v0.9.0 v1.0.0" "v0.9.0"
  roda_estado --resumo "$PP_WD/resumo.md"
  local r
  r="$(cat "$PP_WD/resumo.md")"
  grep -qF "Último release publicado: v0.9.0" <<<"$r" || { fail "resumo sem o último release: $r"; return; }
  grep -qF "**Diverge** — último release x última tag" <<<"$r" || { fail "resumo sem a divergência 1: $r"; return; }
  grep -qF "corresponde à versão no código (1.0.0): confere" <<<"$r" || { fail "resumo sem a comparação 2: $r"; return; }
  ok
}

# A esteira precisa nomear a tag e a versão mesmo quando a cópia local da peça
# não é a que o produto declara (o aviso não pode morrer pelo mesmo motivo).
test_print_version_funciona_com_a_versao_da_peca_divergente() {
  prepara_produto
  sed -i 's/^RELEASE_TOOLING_VERSION=.*/RELEASE_TOOLING_VERSION="9.9.9"/' "$PP_CFG"
  roda "$BUILD" --print-version "$PP_DIR"
  espera_ok || return
  [ "$OUT" = "1.0.0" ] || { fail "versão impressa '$OUT'"; return; }
  ok
}

# ---------------------------------------------------------------------------
# O aviso: a falha abre issue com o nome da tag no título
# ---------------------------------------------------------------------------

roda_issue() {
  roda env GH_STUB_DIR="$GH_DIR" PATH="$GH_DIR/bin:$PATH" "$ISSUE" --repo acme/exemplo "$@"
}

test_aviso_abre_issue_com_a_tag_no_titulo() {
  prepara_gh "v1.0.0" "-"
  printf '### Retrato\n- divergência de exemplo\n' > "$PP_WD/det.md"
  roda_issue --tag v1.0.0 --run-url "https://exemplo.invalid/run/1" --detalhes "$PP_WD/det.md"
  espera_ok || return
  local reg
  reg="$(cat "$GH_DIR/registro.log")"
  grep -qF "CREATE title=Esteira de release falhou: v1.0.0" <<<"$reg" || { fail "título sem a tag: $reg"; return; }
  grep -qF "https://exemplo.invalid/run/1" <<<"$reg" || { fail "corpo sem o link da execução: $reg"; return; }
  grep -qF "divergência de exemplo" <<<"$reg" || { fail "corpo sem os detalhes: $reg"; return; }
  ok
}

# Falhou de novo na mesma tag: comenta na aberta, não abre outra.
test_aviso_ja_aberto_para_a_tag_comenta_em_vez_de_abrir_outra() {
  prepara_gh "v1.0.0" "-"
  printf '7\tEsteira de release falhou: v1.0.0\n' > "$GH_DIR/issues.txt"
  roda_issue --tag v1.0.0
  espera_ok || return
  local reg
  reg="$(cat "$GH_DIR/registro.log")"
  grep -qF "COMMENT numero=7" <<<"$reg" || { fail "não comentou na #7: $reg"; return; }
  if grep -qF "CREATE" <<<"$reg"; then fail "abriu issue duplicada: $reg"; return; fi
  ok
}

# Controle negativo: uma issue aberta de OUTRA tag não impede a abertura.
test_aviso_issue_de_outra_tag_nao_impede_a_abertura() {
  prepara_gh "v1.0.0" "-"
  printf '7\tEsteira de release falhou: v0.9.0\n' > "$GH_DIR/issues.txt"
  roda_issue --tag v1.0.0
  espera_ok || return
  grep -qF "CREATE title=Esteira de release falhou: v1.0.0" "$GH_DIR/registro.log" || { fail "não abriu a da v1.0.0"; return; }
  ok
}


# ---------------------------------------------------------------------------

run_test test_pacote_monta_e_confere
run_test test_print_version_e_nome_do_zip
run_test test_secao3_versao_da_peca_diferente_recusa_e_nao_empacota
run_test test_secao3_declaracao_sem_versao_da_peca_recusa
run_test test_tag_igual_ao_cabecalho_passa
run_test test_tag_diferente_do_cabecalho_recusa_antes_de_compilar
run_test test_caminho_obrigatorio_ausente_recusa
run_test test_caminho_opcional_presente_viaja
run_test test_conferencia_recusa_o_pacote_montado_e_remove_o_zip
run_test test_permissoes_sao_normalizadas_antes_de_empacotar
run_test test_item20_versao_do_lock_bate_com_a_do_pacote
run_test test_item20_arvore_prefixada_defasada_em_relacao_ao_lock_recusa
run_test test_item20_pacote_fora_do_lock_recusa
run_test test_testes_vermelhos_recusam_com_flag
run_test test_analise_reprovada_recusa_com_flag
run_test test_testes_verdes_rodam_so_com_a_flag
run_test test_guarda_propria_recusa_e_recebe_o_pacote_montado
run_test test_publica_ok_confere_resumo_e_envia_os_campos
run_test test_publica_http_de_erro_recusa_item_18
run_test test_publica_erro_interno_recusa_item_18
run_test test_publica_sem_resumo_recusa_item_19
run_test test_publica_resumo_diferente_recusa_item_19
run_test test_publica_sem_endereco_ou_sem_token_recusa
run_test test_publica_recusa_endereco_sem_https_e_changelog_vazio
run_test test_estado_tudo_confere
run_test test_estado_release_atras_da_tag_diverge_so_na_comparacao_1
run_test test_estado_sem_nenhum_release_diverge
run_test test_estado_tag_diferente_do_codigo_diverge_so_na_comparacao_2
run_test test_estado_ultima_tag_e_por_versao_nao_alfabetica
run_test test_estado_erro_da_api_nao_passa_em_silencio
run_test test_estado_resumo_traz_as_duas_comparacoes
run_test test_print_version_funciona_com_a_versao_da_peca_divergente
run_test test_aviso_abre_issue_com_a_tag_no_titulo
run_test test_aviso_ja_aberto_para_a_tag_comenta_em_vez_de_abrir_outra
run_test test_aviso_issue_de_outra_tag_nao_impede_a_abertura
run_test test_front_compilado_entra_no_pacote
run_test test_front_que_nao_gerou_a_saida_declarada_recusa
run_test test_front_com_build_que_falha_recusa
run_test test_front_com_npm_ci_que_falha_nao_segue_para_o_build
run_test test_front_allow_git_so_quando_declarado

echo ""
echo "$TESTS_RUN teste(s) rodado(s), $TESTS_FAILED falha(s)."
[ "$TESTS_FAILED" -eq 0 ]
