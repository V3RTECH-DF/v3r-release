# O contrato do `v3r-release`

> Decisão de projeto de 07/09/2026 (`V3RCore-Code#14` e `#34`). Este documento
> vem antes do código, como o `navegacao-do-painel.md` veio antes da camada de
> navegação: é ele que decide o que a peça faz, e é contra ele que o código se
> confere.

## 1. O problema que esta peça resolve

A receita de empacotar e conferir um plugin da casa existia **nove vezes** — e,
em sete dos nove produtos, **duas vezes dentro do mesmo produto**: uma no
script que se roda na máquina, outra reescrita dentro do robô que publica.

⚠️ **A causa não era desleixo: era onde o script morava.** Nos sete que
reescreviam, o script de montagem ficava no repositório de **gestão**, que o
robô do GitHub não clona. Quem escreveu o robô não tinha como chamá-lo.

As duas escritas então se separavam em silêncio, e a separação só aparecia na
release publicada — o momento em que o código entra no site do cliente sem
ninguém olhando. Foi assim que o checkout de quatro sites parou: o robô
compilava um dos dois artefatos de front, e as exclusões do empacotamento
cobriam só o primeiro; o pacote saiu com o fonte de um e sem o compilado do
outro. Sem erro de PHP, sem erro de JavaScript — o bloco carregava para
sempre.

**Esta peça é a receita, uma vez só.** O robô e a máquina chamam a mesma.

## 2. Por que ela mora num repositório público

Porque publicar não pode passar a depender de uma chave a mais.

A alternativa era guardá-la junto das ferramentas internas, que são privadas —
e aí cada um dos nove produtos precisaria de uma chave de leitura cadastrada,
com nove lugares para expirar. Uma peça **pública e sem segredo dentro** é
clonada pelo robô sem chave nenhuma, do mesmo jeito que o pacote de tela da
família já é instalado.

⚠️ **Consequência que não se negocia: aqui não entra segredo, nem endereço de
site de cliente, nem inventário de instalação.** O que é do produto — inclusive
a lista de caminhos que o pacote dele precisa ter — é declarado **no
repositório do produto**, não aqui. Esta peça sabe *como* conferir; o *que*
conferir vem de fora.

## 3. Como cada lado consome

**Uma fonte, dois caminhos, a mesma versão fixada.**

- **O robô** usa a ação composta deste repositório, presa a uma tag
  (`uses: V3RTECH-DF/v3r-release@v1.2.3`). Sem chave, porque o repositório é
  público.
- **A máquina** usa a cópia local desta peça, e o produto declara qual versão
  espera.

⚠️ **A cópia local que não for a versão declarada pelo produto faz o script
recusar e mandar atualizar** — nunca empacota com receita diferente da que o
robô vai usar. É a lição do `bump-version.sh`, que divergiu em dez cópias sem
ninguém ver: não basta corrigir onde se edita, é preciso alcançar onde se
executa.

## 4. O que o produto declara

Um arquivo no repositório do **código** do produto (nunca no de gestão — o
robô não o clona). Ele diz o que é próprio daquele produto:

- o identificador do produto e onde fica o cabeçalho da versão;
- os outros pontos onde a versão aparece e precisa concordar;
- as bibliotecas de terceiro que são prefixadas, e o prefixo;
- os arquivos de dados que cada uma dessas bibliotecas lê em disco em tempo de
  execução;
- os caminhos que o pacote **precisa** conter;
- os artefatos de front a compilar e o manifesto de cada um;
- os comandos de teste e de análise;
- as convenções que este produto exige (§6);
- a versão desta peça que o produto espera.

## 5. O que a conferência recusa — a régua única

Vale para os nove, sem exceção declarável. O critério de entrada nesta lista é
um só: **falhar aqui quebra o site do cliente, ou publica uma versão que não
se corrige depois.**

| # | O que recusa | Por que está aqui |
|---|---|---|
| 1 | versão do cabeçalho vazia ou ilegível | sem ela nada mais confere |
| 2 | versão do cabeçalho diferente da tag | publica-se uma coisa dizendo que é outra |
| 3 | versão do cabeçalho diferente dos outros pontos declarados | a atualização automática compara versões; discordância prende o cliente numa versão que não existe |
| 4 | artefato de front ausente, vazio ou sem manifesto | tela em branco, sem erro nenhum |
| 5 | arquivo de front enfileirado pelo PHP que não existe no pacote | mesma tela em branco, por outro caminho |
| 6 | biblioteca prefixada ausente do pacote | erro fatal na ativação |
| 7 | o nome prefixado não resolve, **ou** o nome original resolve | prefixação pela metade colide com outro plugin da casa no mesmo site |
| 8 | o mesmo componente presente nas duas árvores, a crua e a prefixada | ⚠️ conferir **conteúdo**, nunca existência de diretório: a ferramenta de prefixação deixa o diretório vazio para trás, e checar existência daria falso positivo em toda árvore correta |
| 9 | classe do mapa de classes que não resolve para arquivo existente | ativação quebra em silêncio |
| 10 | nome de classe montado em texto que escapou da prefixação | a ferramenta reescreve código, não dados — este é o furo que ela não fecha |
| 11 | arquivo de dados declarado que não viajou no pacote | a geração de documento falha só em produção, quando alguém emite |
| 12 | caminho declarado como obrigatório ausente do pacote | é a lista que cada produto usa para dizer "sem isto eu não funciono" |
| 13 | pasta raiz do pacote diferente do identificador do produto | o servidor de licenças recusa o envio |
| 14 | fonte de desenvolvimento dentro do pacote | pacote que leva fonte costuma estar sem o compilado |
| 15 | diretório sem permissão de travessia | o servidor web não lê, e o plugin morre no arranque |
| 16 | suíte de testes vermelha | — |
| 17 | análise estática ou estilo reprovados | ⚠️ só onde o produto declara os comandos; hoje quatro produtos têm as duas ferramentas configuradas e não as rodam ao publicar |
| 18 | envio ao servidor de licenças que não devolveu sucesso | — |
| 19 | resumo do pacote diferente do que o servidor registrou | prova que chegou inteiro o que saiu |
| 20 | versão embutida de uma biblioteca prefixada diferente da esperada pelo build | os itens 6–10 provam que a biblioteca CHEGOU, nunca QUAL versão — `composer.lock` desatualizado embute a antiga em silêncio, e a capacidade nova "não existe" em produção com o código-fonte provando que ela existe (V3RCore-Code#44) |

⚠️ **Tudo isto se confere sobre o PACOTE MONTADO, nunca sobre a árvore de
trabalho.** Conferir a árvore prova o que *vai* para o pacote; não prova o que
o pacote tem. Onde couber, a conferência roda também cedo, na árvore — mas
como aviso adiantado, não como a prova.

## 6. O que o produto declara e a peça não impõe

Convenção da casa não trava publicação de quem ainda não a cumpre. Cada
produto declara se exige:

- **arquivo de desinstalação** presente no pacote — hoje quatro exigem, cinco
  não;
- **changelog em dia** com a versão publicada — hoje três conferem.

⚠️ **O padrão de fábrica das duas é "exige".** Produto que não cumpre declara
que não exige, e essa declaração é a lista do que falta — visível, com dono,
em vez de uma ausência que ninguém enxerga.

## 7. O que esta peça NÃO faz

Não decide versão, não cria tag, não commita, não envia nada para as máquinas
da casa e não conhece site de cliente. Subir versão é uma coisa; publicar é
decisão separada e deliberada, e continua sendo de quem empurra a tag.

## 8. A ordem, e por que ela é essa

1. conferir versão (§5, 1–3) — falha barata, antes de compilar qualquer coisa;
2. rodar teste e análise (§5, 16–17);
3. compilar os artefatos de front (§5, 4–5);
4. montar a árvore de distribuição e prefixar;
5. **empacotar**;
6. conferir o pacote (§5, 6–15 e 20) — desempacotando o pacote de verdade;
7. enviar e conferir o resumo (§5, 18–19).

⚠️ **O passo 6 abre o pacote final.** Conferir o diretório que estava prestes a
virar pacote não prova que o empacotamento não mudou nada — e hoje quatro
produtos param nessa meia prova.

## 9. O que a segunda fatia entregou, e as decisões que ela tomou

A primeira fatia entregou a conferência (`bin/verify-package.sh`) e o formato da
declaração. A segunda entrega a **montagem**, a **etapa do robô** e o **aviso de
falha**. Em ordem de execução:

| Peça | O que faz | Itens do §5 |
|---|---|---|
| `bin/build-package.sh` | monta o `.zip` a partir da declaração e chama a conferência sobre o pacote **desempacotado**; recusa se a cópia local da peça não for a versão que o produto declara (§3) | 1–15, 20 (pela conferência); 16–17 com `--com-testes` |
| `bin/publish-license.sh` | envia ao servidor de licenças e confere o resumo | 18, 19 |
| `action.yml` (raiz) | a etapa do robô: tag, empacotar, conferir, enviar, criar o release | todos |
| `aviso/action.yml` | issue automática quando a esteira falha, com as duas comparações da #41 | — |
| `bin/check-release-state.sh`, `bin/open-failure-issue.sh` | o que o aviso usa; também rodam à mão | — |

Decisões tomadas na implementação, cada uma com o porquê:

1. **Testes e análise rodam depois de compilar o front e montar as
   dependências, não antes** (ajuste ao §8, passo 2). A suíte de um plugin
   precisa do compilado e da árvore prefixada — o `release.yml` do V3REvent já
   as rodava depois do build, e dizia por quê. Continuam antes de montar,
   empacotar e publicar qualquer coisa, e a ação os pede sempre.
2. **O envio ao servidor de licenças vem antes do release do GitHub, e o
   release é o selo final.** Com o release por último, "o último release é a
   última tag" (comparação 1 da #41) passa a significar *a esteira inteira
   passou*; com o release antes, uma falha no envio deixaria release e tag
   concordando e o servidor sem a versão — exatamente o silêncio que a #41
   descreve.
3. **A versão sai do cabeçalho do código, antes de compilar.** Tag diferente do
   cabeçalho recusa em segundos, sem compilar nada (§8, passo 1).
4. **Pacote recusado não sobra no disco.** Se a conferência recusa, o `.zip` é
   removido: nunca há um pacote reprovado ao alcance de quem publica na mão.
5. **O endereço do servidor de licenças e o token são entradas da ação**, passadas
   pelo produto (segredo do repositório dele). Nada disso mora neste repositório
   (§2). O token não passa pela linha de comando e o envio recusa endereço que
   não seja `https`.
6. **A guarda que só um produto sabe fazer** (ex.: impressão digital de conteúdo
   no nome dos arquivos do front, do V3REvent) continua dele, declarada em
   `RELEASE_EXTRA_GUARD_CMD`. O critério para subir à conferência é o do §5:
   valer para os nove.

### O aviso de falha (V3RCore-Code#41)

Falha da esteira abre uma **issue no repositório do próprio produto**, com o
**nome da tag no título** (`Esteira de release falhou: v1.2.3`). Nenhuma lista
de execuções mostra o que nunca disparou; nomeando a tag, quem lê compara com a
lista de tags e enxerga também os buracos. A issue traz o link da execução e o
retrato de duas comparações, **cada uma pega uma causa diferente**:

1. o **último release** corresponde à **última tag**? — onde não, há esteira
   falhando sem dono (a tag existe, o release não);
2. a **última tag** corresponde à **versão no código**? — versão subida sem tag,
   ou tag num commit cujo cabeçalho diz outra versão.

Falhou de novo na mesma tag: comenta na issue aberta em vez de abrir outra. Não
há lista central de repositórios: cada produto roda a própria esteira, e o
aviso sai dela.

⚠️ **O que o aviso NÃO cobre, e que não se disfarça:** a esteira que **nunca
dispara** (tag que o GitHub não entregou ao workflow, workflow desligado). Ali
não há execução para falhar, então não há aviso. Quem cobre é a comparação 1,
rodada fora de uma falha (por exemplo num agendamento do produto, ou à mão com
`bin/check-release-state.sh`) — hoje não é automática.

A prova de que o aviso funciona é provocar a falha, não olhar a esteira verde:
`.github/workflows/prova-esteira.yml` desta peça empurra uma tag descartável
`v<n>-prova-<m>` e confere que a issue abre (ver README).

## 10. Como um produto adota — passo a passo

1. **Declarar.** Copie `examples/release.config.sh` para a raiz do repositório de
   **código** do produto como `release.config.sh` e preencha (campos em
   [`declaracao.md`](declaracao.md)): identidade, cabeçalho de versão, o que o
   pacote precisa ter, as bibliotecas prefixadas, e a **montagem**
   (`RELEASE_PACKAGE_COPY` e, se houver, front, Composer e Strauss). Use como
   referência `examples/reais/`.
2. **Provar na máquina.** Com a cópia local deste repositório na versão que o
   produto declara em `RELEASE_TOOLING_VERSION`:
   `bin/build-package.sh <repositório-do-produto>`. Compare o `.zip` com o do
   último release publicado antes de encostar no robô — toda diferença precisa
   ter explicação.
3. **Cadastrar no repositório do produto** o segredo com o token de publicação
   e o endereço do envio (nada disso vai para o código nem para este
   repositório).
4. **Trocar o `release.yml`** pelo de poucas linhas abaixo e **apagar** a receita
   antiga de dentro dele. Se o produto mantém um `build-zip` local, ele passa a
   ser só um invólucro que chama `bin/build-package.sh`.
5. **Guardas próprias** que não valem para os nove ficam num script do produto,
   apontado por `RELEASE_EXTRA_GUARD_CMD`.
6. **Provar o robô antes da primeira release de verdade**, em dois passos:
   a ação em `dry-run: 'true'` (monta e confere, não envia nem publica) e depois
   uma tag descartável com versão divergente, para ver a issue abrir (apague a
   tag e feche a issue depois).

```yaml
name: Release
on:
  push:
    tags: ['v*.*.*']
jobs:
  publicar:
    runs-on: ubuntu-latest
    permissions:
      contents: write
    steps:
      - uses: actions/checkout@v5
      - uses: V3RTECH-DF/v3r-release@<versão-da-peça>
        with:
          changelog-url: <URL de novidades do manual do produto>
          publish-url: ${{ secrets.V3R_PUBLISH_URL }}
          publish-token: ${{ secrets.V3R_PUBLISH_TOKEN }}
          node-version: '24'        # só se o produto tem front ou testes de JS
          node-cache-dependency-path: src/admin/package-lock.json  # opcional: cache do npm
  avisar-falha:
    needs: publicar
    if: ${{ failure() }}
    runs-on: ubuntu-latest
    permissions:
      contents: read
      issues: write
    steps:
      - uses: actions/checkout@v5
      - uses: V3RTECH-DF/v3r-release/aviso@<versão-da-peça>
```

`<versão-da-peça>` é a tag da mesma versão que o produto declara em
`RELEASE_TOOLING_VERSION` (ex.: `@v0.2.0` com `RELEASE_TOOLING_VERSION="0.2.0"`): a ação é chamada presa a uma tag e a máquina recusa
empacotar com outra (§3). O nome dos segredos é escolha do produto.
