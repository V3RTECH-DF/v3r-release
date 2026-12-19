# v3r-release

A receita única de empacotar, conferir e publicar os plugins WordPress da
família V3RTECH/RIT. Ver [`docs/contrato.md`](docs/contrato.md) para o
porquê e a régua completa do que se confere.

A peça entrega, em duas fatias, a **conferência de um pacote já montado**, o
**formato de declaração** que cada produto usa, a **receita de empacotar**, a
**etapa do robô** (ação composta do GitHub) e o **aviso de falha** da esteira.

## O que tem aqui

- **`bin/verify-package.sh`** — recebe um pacote `.zip` já montado e a
  declaração do produto, desempacota num diretório temporário e roda as
  conferências do §5 do contrato que se fazem sobre o conteúdo do pacote
  (itens 1 a 15 e 20, mais §3 e §6). Ver `--help`.
- **`bin/build-package.sh`** — a receita de empacotar: monta o `.zip` a partir da
  declaração do produto (front, Composer, Strauss, cópia do que viaja,
  permissões) e entrega à conferência o pacote **desempacotado**. Recusa se a
  cópia local desta peça não for a versão que o produto declara. Ver `--help`.
- **`bin/publish-license.sh`** — envia ao servidor de licenças e confere o resumo
  (itens 18 e 19). O endereço e o token vêm do ambiente, nunca daqui.
- **`action.yml`** — a etapa do robô: tag, empacotar, conferir, enviar e criar o
  release. É o que o `release.yml` de cada produto chama.
- **`aviso/action.yml`** — quando a esteira falha, abre uma issue no repositório
  do produto com o nome da tag no título e as duas comparações da #41 (último
  release = última tag; última tag = versão no código).
- **`bin/check-release-state.sh`**, **`bin/open-failure-issue.sh`** — o que o
  aviso usa; também se rodam à mão.
- **`.github/workflows/`** — a CI desta peça (testes, shellcheck e a ação contra
  um produto-fixture) e `prova-esteira.yml`, que prova o aviso (ver abaixo).
- **`examples/release.config.sh`** — exemplo comentado do formato de
  declaração (§4 do contrato). É esse arquivo, com o nome `release.config.sh`
  na raiz do repositório de CÓDIGO do produto, que cada plugin escreve.
- **`examples/reais/`** — declarações de produtos de verdade da casa (RIT360
  Solidário, V3REvent, RIT360 Flow), usadas por
  `tests/run-tests-reais.sh` para conferir contra o `.zip` publicado de
  cada um, quando ele existe na máquina.
- **`docs/declaracao.md`** — o que cada campo da declaração significa e por
  quê.
- **`docs/contrato.md`** — a decisão de projeto; não se implementa nada aqui
  sem reler esse documento primeiro.
- **`VERSION`** — a versão desta peça (§3 do contrato).

## Requisitos

- `bash` (testado em 5.x)
- `unzip`, `find`, `grep` (GNU grep, com suporte a `-P`), `zip` — utilitários
  padrão de qualquer distribuição Linux
- `php` (cli) — usado para resolver classes via autoload e ler os arquivos
  de classmap (itens 7, 9 e 10 do §5). **Sem `php` a conferência recusa**, em
  vez de pular e avisar.
- Só para empacotar, e só o que a declaração do produto usa: `composer`,
  `node`/`npm` (front), `curl` (Strauss). Para enviar: `curl` e `sha256sum`. Para
  o aviso: `gh`.

A conferência não usa rede. A receita usa a rede só para o que o produto declara
(dependências do Composer e do npm, o Strauss).

## Como usar

```
bin/verify-package.sh [--all] --expected-version <versão> <pacote.zip> <release.config.sh>
```

`--expected-version` é **obrigatório** — sem ele o script recusa rodar
(falha fechada). É a versão que se PRETENDE publicar com este pacote; o
item 2 confere o cabeçalho contra ela, nunca contra o nome do arquivo
`.zip` — não há convenção de nome entre os produtos da casa, e deduzir do
nome seria circular (quem nomeia o zip é a mesma receita que confere).

Sai com código diferente de zero na primeira recusa (padrão), imprimindo em
uma linha qual conferência recusou e o que encontrou. Com `--all`, roda todas
as conferências e lista todas as recusas em vez de parar na primeira.

## Empacotar

```
bin/build-package.sh [--tag <vX.Y.Z>] [--out <dir>] [--com-testes] [--all] <repositório-do-produto> [<release.config.sh>]
```

Gera `<out>/<slug>-<prefixo><versão>.zip` e o confere aberto; se a conferência
recusar, o `.zip` é removido. `--tag` compara a tag com o cabeçalho **antes de
compilar qualquer coisa**. `--com-testes` roda os comandos de teste e análise
que o produto declara. Os campos da montagem estão em
[`docs/declaracao.md`](docs/declaracao.md).

## Como um produto adota

Passo a passo completo, com o `release.yml` de poucas linhas, em
[`docs/contrato.md`](docs/contrato.md#10-como-um-produto-adota--passo-a-passo).
Em resumo: declarar (`release.config.sh` no repositório de código), provar na
máquina contra o último release, cadastrar o segredo no repositório do produto,
trocar o `release.yml`, provar a ação em `dry-run` e provar o aviso com uma tag
descartável.

## O aviso de falha, e como se prova

Falha da esteira abre uma issue no repositório do produto com o nome da tag no
título. Para provar (esteira verde não distingue "funciona" de "não rodou"):

```
git tag v99.0.0-prova-1 && git push origin v99.0.0-prova-1   # dispara prova-esteira.yml
# a issue "Esteira de release falhou: v99.0.0-prova-1" abre sozinha
git push --delete origin v99.0.0-prova-1 && git tag -d v99.0.0-prova-1
# feche a issue de prova
```

## Rodando a suíte de testes

```
tests/run-tests.sh
```

`tests/run-tests.sh` roda duas suítes: a da conferência (abaixo) e a da receita de
empacotar, do envio e do aviso (`tests/run-tests-pacote.sh`, que usa um servidor
de licenças local de mentira, um `gh` de mentira e um `composer` offline).

Bash puro, sem rede, sem instalar nada. Cada teste monta seu próprio
pacote-fixture (uma cópia mutada da linha de base, definida em
`tests/lib/fixture.sh`) em diretório temporário, empacota, roda
`bin/verify-package.sh` sobre ele e confere o resultado — inclusive a
armadilha do item 8 (diretório cru vazio é correto; com conteúdo, não) e a
armadilha do item 10 (nome prefixado contém o original como sufixo; buscar
por substring recusaria todo pacote correto).

## Conferindo contra pacotes reais

```
tests/run-tests-reais.sh
```

Roda `bin/verify-package.sh` contra o `.zip` publicado de cada produto
listado em `examples/reais/`, usando a declaração real de cada um. Pula com
aviso — nunca falha — o produto cujo `.zip` não existir na máquina corrente:
a suíte principal (`tests/run-tests.sh`) não pode depender de artefato local
para ficar verde, mas esta é a prova de que a conferência não só passa nos
fixtures artificiais, passa no que a casa de fato publica.

## Lint

Este projeto é conferido com [ShellCheck](https://www.shellcheck.net/). Se
não houver `shellcheck` instalado:

- **Arch Linux:** `sudo pacman -S shellcheck`
- **Debian/Ubuntu:** `sudo apt install shellcheck`
- **Fedora:** `sudo dnf install ShellCheck`
- **Windows:** `winget install koalaman.shellcheck` (ou via WSL, seguindo a
  distribuição escolhida)

```
shellcheck bin/*.sh tests/*.sh tests/lib/*.sh examples/release.config.sh
```

## O que a peça NÃO faz

Não decide versão, não cria tag, não commita e não conhece site de cliente. Não
cobre a esteira que **nunca dispara** (sem execução, não há falha para avisar —
ver `docs/contrato.md` §9). A guarda que só um produto sabe fazer fica no
produto (`RELEASE_EXTRA_GUARD_CMD`).
