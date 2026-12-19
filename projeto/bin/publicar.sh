#!/usr/bin/env bash
# publicar.sh — o comando ÚNICO para levar uma versão do projeto à publicação.
# Modelo da casa (v3rtech-scripts/resources/projeto-modelo/bin-modelo): cópia IDÊNTICA em cada projeto.
# O que varia entre projetos mora em bin/config.sh (seção "Publicação"), nunca aqui.
#
#   bin/publicar.sh                      # sobe o patch (1.32.1 -> 1.32.2), fecha o changelog, valida, envia, etiqueta e publica
#   bin/publicar.sh minor                # 1.32.1 -> 1.33.0   (também: major, ou uma versão exata, ex.: 2.0.0)
#   bin/publicar.sh --sem-subir-versao   # publica a versão que JÁ está commitada, sem novo commit de versão
#   bin/publicar.sh --dry-run [...]      # mostra os passos; não altera arquivo, não envia, não etiqueta
#   bin/publicar.sh --sem-acompanhar     # envia e etiqueta, mas não espera o workflow (uso: testes com remoto local)
#   bin/publicar.sh --suite-log <log>    # exige, antes de tudo, a rodada da suíte completa verde (suite-completa.sh
#                                        # --conferir-publicacao) e a descarta depois de publicar
#   bin/publicar.sh --retomar-publicacao # retoma uma publicação parada DEPOIS da validação (#196): com a tag vX.Y.Z da
#                                        # versão commitada no HEAD, envia o que faltou (main e tag) e repete o
#                                        # acompanhamento e o gancho depois da tag; não valida nem sobe versão de novo
#
# Ordem (o primeiro erro para tudo; nada sai desta máquina antes de os passos 1 a 3 passarem):
#   1. Pré-condições  árvore limpa, branch principal, nada atrás do remoto, tag vX.Y.Z inexistente (local e remota),
#                     changelog coerente (com --sem-subir-versao: entrada "## [X.Y.Z]"; sem ela: "[Não lançado]" com conteúdo,
#                     ou a entrada "## [X.Y.Z]" da versão nova já escrita com "[Não lançado]" vazio), o gancho
#                     publicar_gancho_pre_versao (se houver; com a árvore ainda sem a versão nova) e, com --suite-log, a
#                     rodada da suíte verde e cobrindo o HEAD.
#   2. Versão         (só no fluxo normal) bump-version.sh sobe a versão nos pontos de VERSION_POINTS e o changelog é fechado
#                     (o conteúdo de "[Não lançado]" vira "## [X.Y.Z] - data"). Nada commitado ainda.
#   3. Validação      PUBLICAR_COMANDO_TESTES, PUBLICAR_COMANDO_BUILD (se houver) e o gancho publicar_gancho_validacao (se houver).
#                     Falhou: a alteração do passo 2 é desfeita e nada é commitado, etiquetado nem enviado.
#   4. Commit e envio commit "chore(release): versão X.Y.Z" (fluxo normal), push da principal, tag vX.Y.Z e push da tag.
#   5. Publicação     acompanha o workflow PUBLICAR_WORKFLOW disparado pela tag, confere a release do GitHub, o texto de
#                     PUBLICAR_CONFERIR_LOG no log do workflow e o gancho publicar_gancho_depois_da_tag (se houver).
#
# Falha DEPOIS do envio: a mensagem diz o que já saiu e como retomar. Nunca força push, nunca apaga nem move tag.
# Não faz deploy: o que atualiza os clientes é o workflow / o gancho que o projeto declarou.
#
# Configuração (bin/config.sh, "Publicação"): PUBLICAR_NOME, PUBLICAR_CHANGELOG, PUBLICAR_COMANDO_TESTES (obrigatório),
# PUBLICAR_COMANDO_BUILD, PUBLICAR_ROTULO_BUILD, PUBLICAR_FILA_NOME, PUBLICAR_WORKFLOW, PUBLICAR_CONFERIR_RELEASE,
# PUBLICAR_CONFERIR_LOG, PUBLICAR_CONFERIR_ROTULO, PUBLICAR_SUITE_EXIGIDA, PUBLICAR_SUITE_SCRIPT,
# PUBLICAR_PENDENCIAS_AVISO (caminhos cuja alteração não commitada só gera aviso e nunca entra no commit),
# PUBLICAR_ENSAIO_GANCHOS (1 = o --dry-run chama os ganchos com DRY_RUN=1; só se eles respeitam o ensaio) e
# PUBLICAR_COMANDO_RETOMAR (como o projeto chama este script nas mensagens; padrão bin/publicar.sh).
# Ganchos (funções em config.sh, opcionais): publicar_ler_versao, publicar_gancho_pre_versao, publicar_gancho_validacao,
# publicar_gancho_depois_da_tag. A saída deles aparece ao vivo.
# Para teste, com repositório temporário: CODE_DIR (raiz do repositório) e as variáveis acima no ambiente.
set -uo pipefail

BIN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "$BIN_DIR/config.sh"
export GH_TOKEN

RAMO_PRINCIPAL="${MAIN_BRANCH:-main}"
G=(git -C "$CODE_DIR")
CHANGELOG="${PUBLICAR_CHANGELOG:-$CODE_DIR/projeto/docs/CHANGELOG.md}"
NOME="${PUBLICAR_NOME:-$(basename "${CODE_REPO:-$CODE_DIR}")}"
COMANDO_TESTES="${PUBLICAR_COMANDO_TESTES:-}"
COMANDO_BUILD="${PUBLICAR_COMANDO_BUILD:-}"
ROTULO_BUILD="${PUBLICAR_ROTULO_BUILD:-build}"
WORKFLOW="${PUBLICAR_WORKFLOW:-}"
BUMP="$BIN_DIR/bump-version.sh"
SUITE_SCRIPT="${PUBLICAR_SUITE_SCRIPT:-$BIN_DIR/suite-completa.sh}"
CHANGELOG_REL="${CHANGELOG#"$CODE_DIR"/}"
CMD="${PUBLICAR_COMANDO_RETOMAR:-bin/publicar.sh}"
read -r -a AVISO_CAMINHOS <<<"${PUBLICAR_PENDENCIAS_AVISO:-}"

DRY_RUN=false; SEM_SUBIR=false; ACOMPANHAR=true; ALVO=""; SUITE_LOG=""; RETOMAR=false; RETOMAR_DE=""
while [ $# -gt 0 ]; do
  a="$1"; shift
  case "$a" in
    --dry-run) DRY_RUN=true ;;
    --sem-subir-versao) SEM_SUBIR=true ;;
    --sem-acompanhar) ACOMPANHAR=false ;;
    --retomar-publicacao) RETOMAR=true; SEM_SUBIR=true ;;
    --suite-log)
      [ $# -gt 0 ] || { echo "${C_ERR:-}✗ --suite-log exige o arquivo de log da rodada da suíte.${C_OFF:-}" >&2; exit 2; }
      SUITE_LOG="$1"; shift ;;
    -h|--help) awk 'NR>1 { if (!/^#/) exit; sub(/^# ?/, ""); print }' "$0"; exit 0 ;;
    major|minor|patch|[0-9]*.[0-9]*.[0-9]*)
      [ -z "$ALVO" ] || { echo "${C_ERR:-}✗ Dois tipos de versão ($ALVO e $a): escolha um.${C_OFF:-}" >&2; exit 2; }
      ALVO="$a" ;;
    *) echo "${C_ERR:-}✗ Argumento desconhecido: $a (veja --help)${C_OFF:-}" >&2; exit 2 ;;
  esac
done
if $SEM_SUBIR && [ -n "$ALVO" ]; then
  echo "${C_ERR:-}✗ --sem-subir-versao e '$ALVO' se contradizem: um publica a versão atual, o outro sobe.${C_OFF:-}" >&2
  exit 2
fi
$SEM_SUBIR || [ -n "$ALVO" ] || ALVO="patch"

ESTADO="antes-do-envio"   # antes-do-envio | commit-local | enviado | tag-enviada
VERSAO=""; VERSAO_ANTERIOR=""

recusar() {  # recusa de pré-condição: nada foi feito
  echo "${C_ERR:-}✗ $1${C_OFF:-}" >&2; shift
  local l; for l in "$@"; do echo "  $l" >&2; done
  exit 1
}

falhar() {  # falha de passo: diz o estado real e como retomar
  local passo="$1"; shift
  echo >&2; echo "${C_ERR:-}✗ Parei no passo: $passo${C_OFF:-}" >&2
  local l; for l in "$@"; do echo "  $l" >&2; done
  case "$ESTADO" in
    antes-do-envio) echo "Estado: nada saiu desta máquina (sem commit de versão, sem tag, sem envio)." >&2 ;;
    commit-local)   echo "Estado: o commit de versão e a tag v$VERSAO existem SÓ aqui. Retome: $CMD --retomar-publicacao" >&2 ;;
    enviado)        echo "Estado: o commit está no GitHub; a tag v$VERSAO ainda não. Retome: $CMD --retomar-publicacao" >&2 ;;
    tag-enviada)    echo "Estado: commit e tag v$VERSAO estão no GitHub; o problema é depois do envio. ${WORKFLOW:+Veja: gh run list --workflow $WORKFLOW. }A tag NÃO se apaga nem se move." >&2
                    echo "  Falha passageira (rede, servidor, deploy): repita só o acompanhamento e o gancho com $CMD --retomar-publicacao." >&2
                    echo "  Defeito no código: corrija e publique a próxima versão." >&2 ;;
  esac
  exit 1
}

passo() { echo "${C_INFO:-}▶ [$1/5] $2${C_OFF:-}"; }
ok()    { echo "  ${C_OK:-}✓${C_OFF:-} $*"; }
plano() { echo "  ${C_WARN:-}[ensaio]${C_OFF:-} $*"; }

tem_gancho() { declare -F "$1" >/dev/null 2>&1; }
# rodar_gancho <nome> <args...>: roda o gancho em CODE_DIR com a saída ao vivo (indentada) e guarda-a em $SAIDA_GANCHO.
rodar_gancho() {
  local nome="$1" tmp rc; shift
  tmp="$(mktemp)"
  ( cd "$CODE_DIR" && "$nome" "$@" ) 2>&1 | tee "$tmp" | sed -u 's/^/    │ /'
  rc=${PIPESTATUS[0]}
  SAIDA_GANCHO="$(cat "$tmp")"; rm -f "$tmp"
  return "$rc"
}
# rodar_validacao <rótulo> <comando...>: saída em arquivo; na falha, as últimas linhas vão à tela (#196).
rodar_validacao() {
  local tmp rc; shift
  tmp="$(mktemp)"
  ( cd "$CODE_DIR" && "$@" ) >"$tmp" 2>&1; rc=$?
  [ "$rc" = 0 ] || { echo "  últimas linhas da saída:" >&2; tail -40 "$tmp" | sed 's/^/    │ /' >&2; }
  rm -f "$tmp"; return "$rc"
}
# aviso_caminho <arquivo>: o arquivo está num caminho de PUBLICAR_PENDENCIAS_AVISO?
aviso_caminho() {
  local c; for c in "${AVISO_CAMINHOS[@]}"; do [[ $1 == "$c"* ]] && return 0; done; return 1
}

# Versão atual: gancho do projeto, ou o primeiro ponto de VERSION_POINTS dos tipos header, const ou json.
ler_versao_atual() {
  if tem_gancho publicar_ler_versao; then publicar_ler_versao; return; fi
  local p tipo arq nome
  for p in "${VERSION_POINTS[@]}"; do
    IFS=: read -r tipo arq nome <<<"$p"
    case "$tipo" in
      header) grep -m1 -E "^[[:space:]]*\*?[[:space:]]*Version:" "$CODE_DIR/$arq" 2>/dev/null \
                | sed -E 's/.*Version:[[:space:]]*//' | awk '{print $1}' | tr -d '\r'; return ;;
      const)  grep -m1 -E "define\([[:space:]]*['\"]${nome}['\"]" "$CODE_DIR/$arq" 2>/dev/null \
                | sed -E "s/.*,[[:space:]]*['\"]([^'\"]+)['\"].*/\1/" | tr -d '\r'; return ;;
      json)   grep -m1 -E '^[[:space:]]*"version"[[:space:]]*:' "$CODE_DIR/$arq" 2>/dev/null \
                | sed -E 's/.*:[[:space:]]*"([^"]+)".*/\1/' | tr -d '\r'; return ;;
    esac
  done
}

# Conteúdo (linhas não vazias) da seção "[Não lançado]" do changelog.
conteudo_nao_lancado() {
  awk '/^## \[/ { if (dentro) exit; if ($0 ~ /^## \[Não lançado\]/) { dentro=1; next } }
       dentro && NF { n++ } END { print n+0 }' "$CHANGELOG"
}

# Fecha o changelog: o conteúdo de "[Não lançado]" passa a ser "[X.Y.Z] - data"; "[Não lançado]" volta vazio.
fechar_changelog() {
  local versao="$1" data="$2" tmp
  tmp="$(mktemp)" || return 1
  awk -v v="$versao" -v d="$data" '
    !feito && /^## \[Não lançado\]/ { print; print ""; print "## [" v "] - " d; feito=1; next }
    { print }' "$CHANGELOG" > "$tmp" && cat "$tmp" > "$CHANGELOG"
  local rc=$?; rm -f "$tmp"; return $rc
}

# Operações que falam com o GitHub levam a credencial da casa, sem imprimir token.
git_remoto() { git -C "$CODE_DIR" -c "credential.helper=${GIT_CRED_HELPER:-}" "$@"; }

# ─── 1. Pré-condições ───────────────────────────────────────────────────────
passo 1 "Pré-condições"
$DRY_RUN && echo "  ${C_WARN:-}• --dry-run: nada é alterado, enviado nem etiquetado.${C_OFF:-}"

[ -n "$COMANDO_TESTES" ] || recusar "PUBLICAR_COMANDO_TESTES está vazio em bin/config.sh — não publico sem a validação do projeto." \
  "Declare o comando de testes (seção \"Publicação\" do config.sh)."
[ "${#VERSION_POINTS[@]}" -gt 0 ] || recusar "VERSION_POINTS está vazio em bin/config.sh — não sei onde a versão vive." \
  "Declare os pontos de versão (seção \"Versão\" do config.sh)."
"${G[@]}" rev-parse --git-dir >/dev/null 2>&1 || recusar "$CODE_DIR não é um repositório git."
case "$CHANGELOG" in "$CODE_DIR"/*) ;; *) recusar "O changelog ($CHANGELOG) fica fora do repositório publicado ($CODE_DIR)." ;; esac
SUJO="$("${G[@]}" status --porcelain)" || recusar "Não consegui ler o estado do git."
# Arquivos que só a publicação altera: a versão e o changelog. Só eles entram no commit de versão.
PERMITIDOS=("$CHANGELOG_REL")
for p in "${VERSION_POINTS[@]}"; do IFS=: read -r _ arq _ <<<"$p"; PERMITIDOS+=("$arq"); done
eh_permitido() { local p; for p in "${PERMITIDOS[@]}"; do [ "$1" = "$p" ] && return 0; done; return 1; }
BLOQUEIAM=(); INICIAIS=()
while IFS= read -r linha; do
  [ -n "$linha" ] || continue
  arq="${linha:3}"; arq="${arq##* -> }"
  if aviso_caminho "$arq" && ! eh_permitido "$arq"; then INICIAIS+=("$arq"); else BLOQUEIAM+=("$linha"); fi
done <<<"$SUJO"
if [ "${#BLOQUEIAM[@]}" -gt 0 ]; then
  recusar "A árvore tem alterações não commitadas — recuso publicar." \
    "O que sai para os clientes tem de ser exatamente o que está registrado no repositório." \
    "Pendências:" "$(printf '%s\n' "${BLOQUEIAM[@]}" | head -8 | sed 's/^/    /')"
fi
if [ "${#INICIAIS[@]}" -gt 0 ]; then
  echo "  ${C_WARN:-}• ${#INICIAIS[@]} pendência(s) em ${AVISO_CAMINHOS[*]}: ficam fora do commit de versão.${C_OFF:-}"
else
  ok "árvore limpa"
fi

RAMO="$("${G[@]}" branch --show-current)"
[ "$RAMO" = "$RAMO_PRINCIPAL" ] || recusar "Estou na branch '${RAMO:-(destacada)}'; publicar só se faz a partir de '$RAMO_PRINCIPAL'." "Troque: git switch $RAMO_PRINCIPAL"
ok "branch $RAMO_PRINCIPAL"

git_remoto fetch --quiet --no-tags origin 2>/dev/null \
  || recusar "Não consegui consultar o remoto (git fetch falhou)." "Sem isso não dá para garantir que nada está atrás. Confira rede e token."
"${G[@]}" rev-parse --verify --quiet "origin/$RAMO_PRINCIPAL" >/dev/null \
  || recusar "Não existe origin/$RAMO_PRINCIPAL neste clone — não consigo comparar com o remoto."
ATRAS="$("${G[@]}" rev-list --count "HEAD..origin/$RAMO_PRINCIPAL")"
[ "$ATRAS" -eq 0 ] || recusar "Estou $ATRAS commit(s) ATRÁS do remoto — publicaria sem o trabalho que já está lá." "Traga primeiro: git pull --rebase"
ADIANTE="$("${G[@]}" rev-list --count "origin/$RAMO_PRINCIPAL..HEAD")"
ok "nada atrás do remoto ($ADIANTE commit(s) ainda não enviado(s), seguem junto)"

VERSAO_ATUAL="$(ler_versao_atual)"
[[ "$VERSAO_ATUAL" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || recusar "Não consegui ler a versão atual (primeiro ponto header, const ou json de VERSION_POINTS)." \
  "Se a versão vive em outro formato, defina publicar_ler_versao no config.sh."
[ -f "$CHANGELOG" ] || recusar "Changelog não encontrado em $CHANGELOG."

if $SEM_SUBIR; then
  VERSAO="$VERSAO_ATUAL"
  grep -q -E "^## \[${VERSAO//./\\.}\]" "$CHANGELOG" \
    || recusar "O changelog não tem a entrada '## [$VERSAO]' — não publico versão sem registro do que mudou." "Registre em $CHANGELOG_REL, commite e rode de novo."
  ok "changelog tem a entrada $VERSAO"
else
  VERSAO_ANTERIOR="$VERSAO_ATUAL"
  if $DRY_RUN; then
    SAIDA_BUMP="$("$BUMP" "$ALVO" --dry-run 2>&1)" || recusar "bump-version.sh recusou '$ALVO'." "$SAIDA_BUMP"
    VERSAO="$(printf '%s' "$SAIDA_BUMP" | grep -oE '→ [0-9]+\.[0-9]+\.[0-9]+' | head -1 | sed 's/→ //')"
    [ -n "$VERSAO" ] || recusar "Não entendi a versão calculada pelo bump (ensaio)." "$SAIDA_BUMP"
  else
    case "$ALVO" in
      [0-9]*) VERSAO="$ALVO" ;;
      major) VERSAO="$(( ${VERSAO_ATUAL%%.*} + 1 )).0.0" ;;
      minor) IFS=. read -r M N _ <<<"$VERSAO_ATUAL"; VERSAO="$M.$(( N + 1 )).0" ;;
      patch) IFS=. read -r M N P <<<"$VERSAO_ATUAL"; VERSAO="$M.$N.$(( P + 1 ))" ;;
    esac
  fi
  # Changelog: o conteúdo de "[Não lançado]" vira a versão; ou a entrada da versão nova já foi escrita antes (#196).
  CHANGELOG_PRONTO=false
  if grep -q -E "^## \[${VERSAO//./\\.}\]" "$CHANGELOG"; then
    [ "$(conteudo_nao_lancado)" -eq 0 ] \
      || recusar "O changelog tem a entrada '## [$VERSAO]' e também conteúdo em '[Não lançado]' — não sei qual publicar." \
                 "Junte tudo numa das duas em $CHANGELOG_REL, commite e rode de novo."
    CHANGELOG_PRONTO=true
    ok "changelog já tem a entrada $VERSAO (escrita antes da subida da versão)"
  else
    [ "$(conteudo_nao_lancado)" -gt 0 ] \
      || recusar "A seção '[Não lançado]' do changelog está vazia — não há o que publicar." \
                 "Registre as mudanças em $CHANGELOG_REL (ou, se a versão já foi subida e commitada, use --sem-subir-versao)."
    ok "changelog tem conteúdo em '[Não lançado]'"
  fi
fi

TAG="v$VERSAO"
REMOTA="$(git_remoto ls-remote --tags origin "refs/tags/$TAG" 2>/dev/null)" \
  || recusar "Não consegui consultar as tags do remoto."
if $RETOMAR; then
  # Retomada (#196): a tag da versão commitada tem de estar no HEAD; a remota, se já existe, no mesmo objeto.
  "${G[@]}" rev-parse --verify --quiet "refs/tags/$TAG" >/dev/null \
    || recusar "--retomar-publicacao: a tag $TAG não existe neste clone — não há publicação parada desta versão." \
               "Para publicar a versão commitada sem tag: $CMD --sem-subir-versao"
  [ "$("${G[@]}" rev-list -n1 "$TAG")" = "$("${G[@]}" rev-parse HEAD)" ] \
    || recusar "--retomar-publicacao: a tag $TAG não aponta para o HEAD — houve commit depois dela." \
               "Tag publicada não se move: publique a próxima versão."
  if [ -z "$REMOTA" ]; then
    RETOMAR_DE="envio"; ok "retomada: a tag $TAG está só aqui; envio a $RAMO_PRINCIPAL e a tag"
  elif [ "${REMOTA%%[[:space:]]*}" = "$("${G[@]}" rev-parse "refs/tags/$TAG")" ]; then
    RETOMAR_DE="depois-da-tag"; ok "retomada: commit e tag $TAG já no GitHub; repito o acompanhamento e o gancho"
  else
    recusar "--retomar-publicacao: a tag $TAG do remoto aponta para outro commit." "Tag publicada não se move: confira o que foi publicado."
  fi
else
  if "${G[@]}" rev-parse --verify --quiet "refs/tags/$TAG" >/dev/null; then
    recusar "A tag $TAG já existe neste clone — essa versão já foi etiquetada." "Tag publicada não se move nem se apaga; suba uma versão nova." \
      "Se a publicação dela parou no meio: $CMD --retomar-publicacao"
  fi
  [ -z "$REMOTA" ] || recusar "A tag $TAG já existe no remoto — essa versão já foi publicada." "Tag publicada não se move nem se apaga; suba uma versão nova."
  ok "tag $TAG livre (local e remoto)"
fi

# Gancho antes da versão (#196): roda com a árvore ainda sem a versão nova (ex.: a suíte, que exige árvore limpa).
if tem_gancho publicar_gancho_pre_versao && ! $RETOMAR && ! $DRY_RUN; then
  rodar_gancho publicar_gancho_pre_versao "$VERSAO" "$TAG" \
    || falhar "gancho antes da versão (publicar_gancho_pre_versao)" "Nada foi alterado, commitado nem enviado."
  [ "$("${G[@]}" status --porcelain)" = "$SUJO" ] \
    || falhar "gancho antes da versão (publicar_gancho_pre_versao)" "O gancho alterou a árvore; o que sai tem de ser o que está commitado."
  ok "gancho antes da versão"
fi

# Suíte completa (opcional, coerente com o motor suite-completa.sh): a rodada tem de estar verde e cobrir o HEAD.
if [ -z "$SUITE_LOG" ] && [ "${PUBLICAR_SUITE_EXIGIDA:-0}" = 1 ] && ! $RETOMAR; then
  recusar "Este projeto exige a rodada da suíte completa para publicar (PUBLICAR_SUITE_EXIGIDA=1)." \
    "Rode: bin/suite-completa.sh <raiz> <log>   e depois: bin/publicar.sh --suite-log <log>"
fi
if [ -n "$SUITE_LOG" ] && ! $RETOMAR; then
  [ -x "$SUITE_SCRIPT" ] || recusar "--suite-log pedido, mas $SUITE_SCRIPT não existe ou não é executável."
  TAG_ANTERIOR="$("${G[@]}" describe --tags --abbrev=0 2>/dev/null || true)"
  SAIDA_SUITE="$("$SUITE_SCRIPT" --conferir-publicacao "$SUITE_LOG" "$CODE_DIR" "$TAG_ANTERIOR" 2>&1)" \
    || recusar "A rodada da suíte não autoriza publicar." "$SAIDA_SUITE"
  ok "suíte: $(printf '%s' "$SAIDA_SUITE" | tail -1)"
fi

# ensaio_gancho <nome> <args...>: no --dry-run, chama o gancho com DRY_RUN=1 só se o projeto declarou que eles respeitam o ensaio.
ensaio_gancho() {
  tem_gancho "$1" || return 0
  if [ "${PUBLICAR_ENSAIO_GANCHOS:-0}" = 1 ]; then
    plano "$1 (ensaio, DRY_RUN=1):"
    # shellcheck disable=SC2030,SC2031  # o DRY_RUN=1 vale só para o gancho, no subshell
    ( export DRY_RUN=1 PUBLICAR_ENSAIO=1; rodar_gancho "$@" ) || recusar "O gancho $1 falhou no ensaio."
  else
    plano "$1 (não chamado no ensaio; PUBLICAR_ENSAIO_GANCHOS=1 o chama com DRY_RUN=1)"
  fi
}
# shellcheck disable=SC2031
if $DRY_RUN; then
  echo
  if $RETOMAR; then
    plano "retomada de $TAG a partir de: $RETOMAR_DE"
    echo "${C_OK:-}✓ Ensaio concluído — nada foi alterado, enviado nem etiquetado.${C_OFF:-}"
    exit 0
  fi
  ensaio_gancho publicar_gancho_pre_versao "$VERSAO" "$TAG"
  plano "versão: ${VERSAO_ANTERIOR:-$VERSAO} -> $VERSAO"
  $SEM_SUBIR || plano "bump-version.sh $ALVO e fechamento do changelog ([Não lançado] -> [$VERSAO] - $(date +%F))"
  ensaio_gancho publicar_gancho_validacao "$VERSAO" "$TAG"
  ensaio_gancho publicar_gancho_depois_da_tag "$TAG" ""
  plano "$COMANDO_TESTES${COMANDO_BUILD:+  e  $COMANDO_BUILD}$(tem_gancho publicar_gancho_validacao && echo '  e  publicar_gancho_validacao')"
  $SEM_SUBIR || plano "git commit -m \"chore(release): versão $VERSAO\""
  plano "git push origin $RAMO_PRINCIPAL; git tag $TAG; git push origin $TAG${WORKFLOW:+; acompanhar o workflow $WORKFLOW}$(tem_gancho publicar_gancho_depois_da_tag && echo '; publicar_gancho_depois_da_tag')"
  echo "${C_OK:-}✓ Ensaio concluído — nada foi alterado, enviado nem etiquetado ($TAG seria publicada).${C_OFF:-}"
  exit 0
fi

# ─── 2. Versão nos arquivos e changelog ─────────────────────────────────────
passo 2 "Versão e changelog"
eh_inicial() { local p; for p in "${INICIAIS[@]}"; do [ "$1" = "$p" ] && return 0; done; return 1; }
desfazer() {  # o que mudou desde o passo 1 é desta publicação; as pendências de PUBLICAR_PENDENCIAS_AVISO ficam intactas
  local arquivos=() a
  while IFS= read -r a; do eh_inicial "$a" || arquivos+=("$a"); done < <("${G[@]}" diff --name-only)
  [ "${#arquivos[@]}" -eq 0 ] || "${G[@]}" checkout -- "${arquivos[@]}"
}
if $RETOMAR; then
  ok "retomada: versão e validação já feitas antes da tag"
elif $SEM_SUBIR; then
  ok "publicando $VERSAO como está commitada (sem alterar arquivos)"
else
  "$BUMP" "$VERSAO" >/dev/null || { desfazer; falhar "bump-version.sh $VERSAO" "A alteração parcial foi desfeita."; }
  [ "$(ler_versao_atual)" = "$VERSAO" ] || { desfazer; falhar "bump-version.sh $VERSAO" "A versão lida não ficou em $VERSAO."; }
  if $CHANGELOG_PRONTO; then ok "versão $VERSAO_ANTERIOR -> $VERSAO; changelog já tinha a entrada (ainda sem commit)"
  else
    fechar_changelog "$VERSAO" "$(date +%F)" || { desfazer; falhar "fechamento do changelog"; }
    ok "versão $VERSAO_ANTERIOR -> $VERSAO e changelog fechado (ainda sem commit)"
  fi
fi

# ─── 3. Validação ───────────────────────────────────────────────────────────
if ! $RETOMAR; then
passo 3 "Validação (testes${COMANDO_BUILD:+ e $ROTULO_BUILD})"
FILA=()
if [ -n "${PUBLICAR_FILA_NOME:-}" ] && command -v fila-testes >/dev/null 2>&1; then FILA=(fila-testes --nome "$PUBLICAR_FILA_NOME" --); fi
# shellcheck disable=SC2086  # o comando declarado no config.sh é uma linha com argumentos
rodar_validacao testes "${FILA[@]}" $COMANDO_TESTES \
  || { $SEM_SUBIR || desfazer; falhar "testes ($COMANDO_TESTES)" "Nada foi commitado, etiquetado nem enviado."; }
ok "testes verdes"
if [ -n "$COMANDO_BUILD" ]; then
  # shellcheck disable=SC2086
  rodar_validacao build $COMANDO_BUILD \
    || { $SEM_SUBIR || desfazer; falhar "$ROTULO_BUILD" "Nada foi commitado, etiquetado nem enviado."; }
  ok "$ROTULO_BUILD"
fi
if tem_gancho publicar_gancho_validacao; then
  rodar_gancho publicar_gancho_validacao "$VERSAO" "$TAG" \
    || { $SEM_SUBIR || desfazer; falhar "validação do projeto (publicar_gancho_validacao)" "Nada foi commitado, etiquetado nem enviado."; }
  ok "validação do projeto"
fi
# Os testes e o build só podem ter mexido na versão e no changelog: o que sai é o que foi commitado.
INESPERADOS=()
while IFS= read -r linha; do
  [ -n "$linha" ] || continue
  arq="${linha:3}"; arq="${arq##* -> }"
  eh_permitido "$arq" && continue
  eh_inicial "$arq" || INESPERADOS+=("$linha")
done < <("${G[@]}" status --porcelain --untracked-files=no)
if [ "${#INESPERADOS[@]}" -gt 0 ]; then
  $SEM_SUBIR || desfazer
  falhar "conferência pós-build" "A validação alterou arquivos versionados além da versão e do changelog:" "$(printf '%s\n' "${INESPERADOS[@]}" | head -5)"
fi
fi

# ─── 4. Commit, push e tag ──────────────────────────────────────────────────
passo 4 "Commit, envio e tag"
if [ "$RETOMAR_DE" = depois-da-tag ]; then
  ESTADO="tag-enviada"; ok "commit e tag $TAG já estavam no GitHub"
else
  if ! $SEM_SUBIR; then
    # Só a versão e o changelog: pendências de PUBLICAR_PENDENCIAS_AVISO nunca entram (#196).
    { "${G[@]}" add -- "${PERMITIDOS[@]}" && "${G[@]}" commit --quiet -m "chore(release): versão $VERSAO"; } \
      || falhar "git commit" "A versão está alterada nos arquivos, mas o commit não saiu: confira 'git status'."
  fi
  if [ -z "$RETOMAR_DE" ]; then "${G[@]}" tag "$TAG" || falhar "git tag $TAG" "O commit pode ter saído; a tag não."; fi
  ESTADO="commit-local"
  git_remoto push --quiet origin "$RAMO_PRINCIPAL" \
    || falhar "push da $RAMO_PRINCIPAL" "Confira rede, token e divergência com o remoto."
  ESTADO="enviado"
  git_remoto push --quiet origin "refs/tags/$TAG" || falhar "push da tag $TAG"
  ESTADO="tag-enviada"
  ok "commit e tag $TAG no GitHub"
fi

# A rodada da suíte cumpriu o papel: a versão saiu. (Falha no workflow não a reaproveita: a correção é outro commit.)
descartar_suite() {
  [ -z "$SUITE_LOG" ] || "$SUITE_SCRIPT" --descartar "$SUITE_LOG" >/dev/null 2>&1 || true
}

# ─── 5. Workflow, release e conferência ─────────────────────────────────────
passo 5 "Publicação${WORKFLOW:+ (workflow $WORKFLOW)}"
if ! $ACOMPANHAR; then
  descartar_suite
  echo "${C_WARN:-}• --sem-acompanhar: publicação não acompanhada. ✓ $TAG enviada.${C_OFF:-}"
  exit 0
fi

RUN_ID=""; URL_RELEASE=""; CONFERIDO=""
if [ -n "$WORKFLOW" ]; then
  command -v gh >/dev/null 2>&1 || falhar "acompanhamento" "gh não está instalado."
  SHA_TAG="$("${G[@]}" rev-list -n1 "$TAG")"
  for _ in $(seq 1 30); do
    RUN_ID="$(gh run list --repo "$CODE_REPO" --workflow "$WORKFLOW" --event push --branch "$TAG" --json databaseId,headSha \
      --jq "[.[] | select(.headSha==\"$SHA_TAG\")][0].databaseId // empty" 2>/dev/null)"
    [ -n "$RUN_ID" ] && break
    sleep "${PUBLICAR_ESPERA_RUN:-4}"
  done
  [ -n "$RUN_ID" ] || falhar "localizar o workflow" "O push da tag não disparou o $WORKFLOW em 2 min. Veja: gh run list --repo $CODE_REPO --workflow $WORKFLOW"
  if ! gh run watch "$RUN_ID" --repo "$CODE_REPO" --exit-status --interval 10 >/dev/null 2>&1; then
    gh run view "$RUN_ID" --repo "$CODE_REPO" --log-failed 2>/dev/null | tail -25 >&2
    falhar "workflow $WORKFLOW (run $RUN_ID)" "https://github.com/$CODE_REPO/actions/runs/$RUN_ID"
  fi
  if [ "${PUBLICAR_CONFERIR_RELEASE:-1}" = 1 ]; then
    URL_RELEASE="$(gh release view "$TAG" --repo "$CODE_REPO" --json url --jq .url 2>/dev/null)" \
      || falhar "conferir a release" "O workflow passou, mas a release $TAG não foi encontrada."
  fi
  if [ -n "${PUBLICAR_CONFERIR_LOG:-}" ]; then
    ACHADO="$(gh run view "$RUN_ID" --repo "$CODE_REPO" --log 2>/dev/null | grep -o -E "$PUBLICAR_CONFERIR_LOG" | head -1 | awk '{print $NF}')"
    [ -n "$ACHADO" ] || falhar "conferir a publicação" "O log do workflow não traz '$PUBLICAR_CONFERIR_LOG': https://github.com/$CODE_REPO/actions/runs/$RUN_ID"
    CONFERIDO="${PUBLICAR_CONFERIR_ROTULO:-conferido} ${ACHADO:0:12}…"
  fi
fi
if tem_gancho publicar_gancho_depois_da_tag; then
  echo "  gancho depois da tag (saída ao vivo):"
  rodar_gancho publicar_gancho_depois_da_tag "$TAG" "$RUN_ID" \
    || falhar "gancho do projeto (publicar_gancho_depois_da_tag)" "A saída dele está acima."
  [ -z "$SAIDA_GANCHO" ] || CONFERIDO="${CONFERIDO:+$CONFERIDO; }$(printf '%s' "$SAIDA_GANCHO" | tail -1)"
fi
descartar_suite

DETALHE=""
[ -z "$WORKFLOW" ] || DETALHE="workflow verde"
[ -z "$CONFERIDO" ] || DETALHE="${DETALHE:+$DETALHE, }$CONFERIDO"
echo "${C_OK:-}✓ $NOME $VERSAO publicado: ${URL_RELEASE:-tag $TAG no GitHub}${DETALHE:+ ($DETALHE)}${C_OFF:-}"
