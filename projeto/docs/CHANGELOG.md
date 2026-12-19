# Changelog — v3r-release

Formato baseado em [Keep a Changelog](https://keepachangelog.com/pt-BR/); versionamento [SemVer](https://semver.org/lang/pt-BR/).

## [Não lançado]

## [0.2.1] - 2026-12-19

### Corrigido
- A conferência deixou de recusar pacote correto que embute biblioteca sem namespace, como TCPDF e Parsedown, renomeada com prefixo. Nome de constante, texto de log, caminho de arquivo e o mapa de classes gerado pelo Composer não contam mais como vazamento. Continua recusado o texto que é o próprio nome da classe sem prefixo (v3r-release#2).

### Alterado
- A etapa do robô usa a versão atual do instalador do Node, que roda numa versão suportada, e aceita o cache do npm pela nova entrada `node-cache-dependency-path`.

## [0.2.0] - 2026-12-19

### Adicionado
- Receita única de empacotar: monta o pacote do plugin a partir da declaração do produto e o confere aberto, recusando se a cópia local da ferramenta não for a versão que o produto espera.
- Etapa do robô para o GitHub: com poucas linhas no release de cada produto, a publicação passa a conferir, enviar ao servidor de licenças e confirmar o resumo do pacote. O release do GitHub é criado por último, então "último release = última tag" passa a significar que a esteira inteira passou.
- Aviso de falha: se a publicação de uma versão falhar, abre-se uma issue no repositório do produto com o nome da tag, mostrando se o último release acompanha a última tag e se a tag acompanha a versão do código.
- A conferência recusa o pacote quando a biblioteca prefixada embute uma versão da v3r-core diferente da esperada.

### Corrigido
- A conferência agora recusa o pacote quando o php não está disponível, quando o mapa de classes não pode ser lido, quando o manifesto do front está vazio ou quando um arquivo não é legível pelo servidor web. Antes, essas situações passavam sem aviso.
- Falha na instalação das dependências do front interrompe o empacotamento; antes o pacote podia sair sem o compilado.

## [0.1.0]

### Adicionado
- Conferência do pacote pronto (`bin/verify-package.sh`) a partir da declaração do produto (`release.config.sh`). Versão nunca etiquetada.
