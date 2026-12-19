#!/usr/bin/env bash
# v3r-release — configuração compartilhada dos scripts de bin/.
# Gerado por utils/setup-new-project.sh em 19/12/2026 (copiado do modelo ao publicar a 0.2.0) (forma: repositório único).
#
# Ponto único de verdade dos caminhos e dos repositórios. Todo script de bin/
# começa por aqui — nada de caminho escrito à mão em script nenhum.

# ─── Forma do projeto ────────────────────────────────────────────────────────
# REPO_UNICO=1  forma padrão: UM repositório privado <ORG>/<Produto>, clonado em
#               <raiz>/<Casa>/<Produto>/. A pasta do projeto É o repositório:
#                 raiz      código (plugin/, src/, tests/, composer.json, .github/…)
#                 projeto/  documentação e gestão (docs/, dev-history/, bin/ …)
#                 manual/   manual Starlight (conteudo/, produto.config.json)
#                 portal/   só quando o projeto tem portal
# REPO_UNICO=0  forma Lovable: container com o espelho do código (Code/, só o
#               Lovable escreve) e o repositório <ORG>/<Produto>-Projeto (Projeto/),
#               que abriga bin/, manual/ e portal/.
REPO_UNICO="1"

# ─── Caminhos ────────────────────────────────────────────────────────────────
# Derivados da posição DESTE arquivo, nunca hardcoded: sobrevive a mover ou
# renomear a pasta, e funciona igual nas quatro máquinas.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"      # …/projeto/bin

if [ "$REPO_UNICO" = "1" ]; then
  # ── Forma padrão: repositório único ──
  # PROJECT_DIR é a pasta projeto/ (pai de bin/). A raiz do repositório sai do
  # GIT, e não de contar níveis: dentro de uma worktree o --show-toplevel é a
  # própria worktree, e assim build/sync trabalham na árvore em que você está,
  # nunca na principal por engano. O dirname é a saída de emergência.
  PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"                   # …/v3r-release/projeto
  ROOT="$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel 2>/dev/null || dirname "$PROJECT_DIR")"
  # Override explícito por variável de ambiente tem prioridade máxima.
  CODE_DIR="${CODE_DIR:-$ROOT}"                                  # código = raiz do repositório
  MANUAL_DIR="$ROOT/manual"
  PORTAL_DIR="$ROOT/portal"
else
  # ── Forma Lovable: container com Code/ (espelho) e Projeto/ ──
  # A raiz do repositório sai do GIT, e não de contar níveis: assim o bin/ pode
  # mudar de profundidade sem que os caminhos passem a apontar para o lugar errado
  # EM SILÊNCIO — foi essa a quebra que a leitura do código não pegou na migração.
  # Quando o script está dentro de uma worktree (.claude/worktrees/<nome>),
  # --git-common-dir aponta para o .git do repositório principal, preservando
  # ROOT como o container real do projeto (v3rtech-scripts#103).
  # O dirname é a saída de emergência para quando o git não responder.
  PROJECT_DIR="$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel 2>/dev/null || dirname "$SCRIPT_DIR")"
  _script_common="$(git -C "$SCRIPT_DIR" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  _main_repo_dir=""
  if [ -n "$_script_common" ] && [ -d "$_script_common" ]; then
    _main_repo_dir="$(cd "$_script_common/.." 2>/dev/null && pwd)"
  fi
  ROOT="$(cd "${_main_repo_dir:-$PROJECT_DIR}/.." && pwd)"        # …/v3r-release (container)

  # CODE_DIR: só na forma Lovable (não se aplica aqui). Override explícito por variável de ambiente tem
  # prioridade máxima. Sem override, se o diretório CORRENTE (ou o próprio script)
  # estiver dentro de uma worktree git do MESMO repositório que a árvore principal
  # de Code/, usa essa worktree — senão build/sync empacotariam a árvore principal
  # em silêncio, mesmo com o trabalho de verdade estando na worktree
  # (v3rtech-scripts#43, #103).
  _code_dir_default="$ROOT/Code"
  if [ ! -d "$_code_dir_default" ] && [ -n "${_main_repo_dir:-}" ] && [ "$(basename "$_main_repo_dir")" != "Projeto" ]; then
    _code_dir_default="$_main_repo_dir"
  fi
  if [ -n "${CODE_DIR:-}" ]; then
    :  # override do ambiente, respeitado como está
  elif _cd_common="$(git -C "$_code_dir_default" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"; then
    if _pwd_common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" \
       && [ -n "$_cd_common" ] && [ "$_cd_common" = "$_pwd_common" ] \
       && _pwd_top="$(git rev-parse --show-toplevel 2>/dev/null)" \
       && [ -n "$_pwd_top" ] && [ "$_pwd_top" != "$_code_dir_default" ]; then
      CODE_DIR="$_pwd_top"
      echo "⚠ diretório corrente é worktree de Code/ — CODE_DIR ajustado para $CODE_DIR" >&2
    elif [ -n "$_cd_common" ] && [ "$_cd_common" = "${_script_common:-}" ] \
         && [ "$PROJECT_DIR" != "$_code_dir_default" ]; then
      CODE_DIR="$PROJECT_DIR"
      echo "⚠ script em worktree de Code/ — CODE_DIR ajustado para $CODE_DIR" >&2
    fi
  fi
  CODE_DIR="${CODE_DIR:-$_code_dir_default}"
  unset _script_common _main_repo_dir _code_dir_default _cd_common _pwd_common _pwd_top
  MANUAL_DIR="$PROJECT_DIR/manual"    # o manual vive dentro do repositório Projeto
  PORTAL_DIR="$PROJECT_DIR/portal"    # idem o portal (pasta, sem repositório próprio)
fi

# ─── Repositórios (owner/slug) ───────────────────────────────────────────────
# Manual e portal NÃO têm repositório próprio em nenhuma forma: moram numa
# pasta do repositório do projeto. Por isso MANUAL_REPO e PORTAL_REPO ficam
# vazios — e continuam definidos para quem ainda os lê.
GH_OWNER="V3RTECH-DF"
CODE_REPO="V3RTECH-DF/v3r-release"
PROJECT_REPO=""
MANUAL_REPO=""
PORTAL_REPO=""
ISSUES_REPO="V3RTECH-DF/V3RCore-Code"   # onde vive o backlog vivo (fonte de verdade)

# URLs completas, para quem clona (pull-code.sh).
CODE_REMOTE="${CODE_REPO:+https://github.com/$CODE_REPO.git}"
PROJECT_REMOTE="${PROJECT_REPO:+https://github.com/$PROJECT_REPO.git}"
MANUAL_REMOTE=""
PORTAL_REMOTE=""

MAIN_BRANCH="main"

# ─── Versão do plugin (bump-version.sh) ──────────────────────────────────────
# Onde a versão vive NESTE projeto — a lista muda de plugin para plugin de
# propósito (ex.: o package.json da SPA acompanha num plugin e não acompanha
# noutro; a versão de SCHEMA de banco não é versão de release). Sem esta
# declaração o bump-version.sh se recusa a rodar — não adivinha por varredura.
# Caminhos relativos a CODE_DIR. Formato (ver o cabeçalho de bump-version.sh):
#   header:<arquivo>                    — "* Version: X.Y.Z" no cabeçalho do plugin
#   const:<arquivo>:<CONSTANTE>         — define( 'CONSTANTE', 'X.Y.Z' );
#   json:<arquivo>                      — campo "version" de um JSON
#   fallback:<arquivo>:<âncora>         — literal de versão num argumento de chamada
# Exemplo real (V3RLGPD):
#   VERSION_POINTS=(
#     "header:src/v3rlgpd.php"
#     "fallback:src/v3rlgpd.php:PluginVersion::resolve"
#     "json:src/admin/package.json"
#   )
VERSION_POINTS=(
  "fallback:examples/release.config.sh:RELEASE_TOOLING_VERSION"
)

# ─── Publicação (publicar.sh) ────────────────────────────────────────────────
# O publicar.sh é cópia idêntica do modelo: tudo o que varia por projeto está
# aqui. Cada variável aceita override do ambiente (é assim que o teste dele roda
# com repositório temporário). Sem PUBLICAR_COMANDO_TESTES ele se recusa a rodar.
PUBLICAR_NOME="v3r-release"                       # nome na linha final de sucesso
PUBLICAR_CHANGELOG="${PUBLICAR_CHANGELOG:-$CODE_DIR/projeto/docs/CHANGELOG.md}"   # tem de ficar dentro do repositório publicado
PUBLICAR_COMANDO_TESTES="${PUBLICAR_COMANDO_TESTES:-tests/run-tests.sh}"   # ex.: "composer test" ou "npm test" — roda em CODE_DIR
PUBLICAR_COMANDO_BUILD="${PUBLICAR_COMANDO_BUILD:-}"     # ex.: "$SCRIPT_DIR/build-zip.sh"; vazio = sem build
PUBLICAR_ROTULO_BUILD="${PUBLICAR_ROTULO_BUILD:-build}"  # como a mensagem chama o build ("build do zip", "imagens"…)
PUBLICAR_FILA_NOME="${PUBLICAR_FILA_NOME:-v3rrelease}"  # nome na fila-testes (vazio = roda direto)
PUBLICAR_WORKFLOW="${PUBLICAR_WORKFLOW:-}"               # ex.: release.yml, disparado pela tag; vazio = não acompanha workflow
PUBLICAR_CONFERIR_RELEASE="${PUBLICAR_CONFERIR_RELEASE:-1}"   # com workflow: confere a release do GitHub (0 = não há release)
# Texto (regex estendida) que o log do workflow tem de trazer para provar que o
# artefato chegou ao destino; o último campo do trecho achado aparece, abreviado,
# no resumo. Ex. (servidor de licenças): 'Checksum conferido: [0-9a-f]{64}'.
PUBLICAR_CONFERIR_LOG="${PUBLICAR_CONFERIR_LOG:-}"
PUBLICAR_CONFERIR_ROTULO="${PUBLICAR_CONFERIR_ROTULO:-conferido}"
# 1 = só publica com a rodada da suíte completa verde (bin/publicar.sh --suite-log <log>,
# que chama suite-completa.sh --conferir-publicacao antes e --descartar depois).
PUBLICAR_SUITE_EXIGIDA="${PUBLICAR_SUITE_EXIGIDA:-0}"
# Caminhos (prefixos, separados por espaço; ex.: "Projeto/") cuja alteração não commitada só gera aviso: nunca
# entram no commit de versão e o desfazer não os toca. Versão e changelog nunca podem estar neles.
PUBLICAR_PENDENCIAS_AVISO="${PUBLICAR_PENDENCIAS_AVISO:-}"
# 1 = o --dry-run chama os ganchos com DRY_RUN=1 e PUBLICAR_ENSAIO=1 (só se TODOS eles respeitam o ensaio).
PUBLICAR_ENSAIO_GANCHOS="${PUBLICAR_ENSAIO_GANCHOS:-0}"
# Como as mensagens mandam retomar (ex.: "make publicar"); padrão: bin/publicar.sh.
PUBLICAR_COMANDO_RETOMAR="${PUBLICAR_COMANDO_RETOMAR:-projeto/bin/publicar.sh}"
# Ganchos opcionais (funções; o que varia e não cabe nas variáveis acima):
#   publicar_ler_versao                        imprime a versão atual (padrão: 1º ponto header/const/json de VERSION_POINTS)
#   publicar_gancho_pre_versao <versao> <tag>  depois das pré-condições e ANTES de subir a versão, com a árvore ainda
#                                              limpa (ex.: rodar a suíte); falhar ou sujar a árvore para tudo
#   publicar_gancho_validacao <versao> <tag>   validação extra antes do commit (ex.: construir imagens); falhar desfaz tudo
#   publicar_gancho_depois_da_tag <tag> <run>  depois da tag e do workflow (ex.: publicar imagens, conferir por SSH);
#                                              a última linha impressa entra no resumo; falhar reporta "tag enviada"
#                                              e a retomada é bin/publicar.sh --retomar-publicacao. Saída ao vivo.

# ─── Manual ──────────────────────────────────────────────────────────────────
# O manual é publicado pelo serviço de manuais do truenas-v3rtech (Starlight),
# que lê o repositório pelo GitHub — nunca GitHub Pages. MANUAL_PRODUTO é o slug
# do produto em v3rtech-infra/manuais/catalogo.conf. Vazio = manual ainda não
# registrado; o roteiro de registro (catálogo, DNS, Caddy) foi impresso pelo
# utils/setup-new-project.sh e está em v3rtech-infra/docs/v3rtech-manuais.md.
MANUAL_PRODUTO=""

# A versão mora em VERSION (texto puro), formato que o bump-version.sh não conhece:
# publique com --sem-subir-versao depois de subir VERSION, as declarações de
# exemplo e o changelog no mesmo commit.
publicar_ler_versao() { tr -d '[:space:]' < "$CODE_DIR/VERSION"; }

# ─── Segredos ────────────────────────────────────────────────────────────────
# Fonte única: v3rtech-scripts/lib/secrets.sh. Ela carrega o cofre da máquina
# (~/.config/v3rtech/secrets.env), deriva o nome da variável do token a partir
# do DONO do repositório e define o credential helper inline.
#
# Por que não é aqui e não lê o .envrc: cada config.sh lendo por conta própria
# foi o que fez 9 dos 11 projetos pararem de autenticar de uma vez quando o
# prj.sh mudou onde gera o arquivo — com o sintoma chegando como "a autenticação
# do GitHub CLI expirou", longe da causa. O .envrc volta a ser o que é:
# conveniência do terminal, não fonte de verdade.
V3R_SECRETS="${V3R_SECRETS:-$HOME/.config/v3rtech/secrets.env}"
for _c in "${V3R_SCRIPTS:-}" \
          "${PRJ_RAIZ:-/mnt/trabalho/Projetos}/V3RTECH/v3rtech-scripts" \
          "/mnt/trabalho/Cloud/Compartilhado/Linux/v3rtech-scripts"; do
  [ -n "$_c" ] && [ -r "$_c/lib/secrets.sh" ] && { . "$_c/lib/secrets.sh"; break; }
done
unset _c
if command -v v3r_carrega_token >/dev/null 2>&1; then
  v3r_carrega_token "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || true
else
  echo "AVISO: não achei lib/secrets.sh do v3rtech-scripts — sem token." >&2
fi

# ─── Cores (desligadas quando a saída não é terminal) ────────────────────────
if [ -t 1 ]; then
  C_OK=$'\e[32m'; C_WARN=$'\e[33m'; C_ERR=$'\e[31m'; C_INFO=$'\e[36m'; C_OFF=$'\e[0m'
else
  C_OK=""; C_WARN=""; C_ERR=""; C_INFO=""; C_OFF=""
fi

exigir_token() {
  if [ -z "${GH_TOKEN:-}" ]; then
    echo "${C_ERR:-}✗ Sem token para $GH_OWNER${C_OFF:-} — esperado em $V3R_SECRETS" >&2
    echo "  Numa máquina nova ele chega pelo Nextcloud; rode 'prj.sh -r' para apontá-lo." >&2
    return 1
  fi
}
