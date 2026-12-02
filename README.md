# CyberStack

Stack de agentes de desenvolvimento para o Claude Code, rodando na assinatura Claude. Leva um projeto da preparação inicial até cada feature no ar, com subagentes em paralelo, entrega automática e um relatório único no fim.

Feita para projetos em Python, com banco SQLite3 e front em HTML e JavaScript, rodando como serviço em uma máquina Linux com systemd.

São dois comandos:

| Comando | Quando | O que faz |
|---|---|---|
| `/preparar` | Uma vez por projeto, antes de tudo | Diagnostica o repositório, cria os arquivos base e propõe a limpeza. |
| `/fluxo <pedido>` | A cada feature, e para executar a limpeza aprovada | Planeja, implementa, testa, verifica, integra, documenta, entrega e relata. |

As definições de cada perfil estão em [`.claude/agents/`](.claude/agents) e os dois comandos em [`.claude/skills/`](.claude/skills), neste repositório. Como instalar está [mais abaixo](#instalar).

Situação: desenho fechado e definições escritas. O primeiro uso em um projeto real mostrou a pilha de testes sendo repetida sobre código idêntico, e a [pilha de testes sem repetição](#pilha-de-testes-sem-repetição) saiu daí. O mesmo uso, medido do começo ao fim, mostrou 28 de 69 horas de execução parada sem ninguém ver, e a seção [Execução sem ninguém olhando](#execução-sem-ninguém-olhando) saiu daí. Mostrou também um plano de 11 tarefas virar 30, porque cada sugestão dos revisores voltava como dúvida já recomendada, e as [sugestões guardadas](#sugestões-guardadas) saíram daí. E mostrou a pilha de testes ir de 14 para 33 minutos enquanto a limpeza acrescentava testes, com 22 horas de espera: a pilha rápida como primeira tarefa da [limpeza](#preparação-do-projeto) saiu daí. Os dois scripts de implantação são exercitados por `testes/implantacao.sh`, com 88 conferências, o script da pilha por `testes/pilha.sh`, com 138, o gancho das confirmações por `testes/sem-pergunta.sh`, com 57, o script da sessão por `testes/sessao.sh`, com 19, e o da lista de sugestões por `testes/sugestoes.sh`, com 61.

## Fluxo completo

Do primeiro comando até o sistema no ar, em um desenho só. As seções seguintes detalham cada parte.

```mermaid
flowchart TD
    U(["Você"])

    subgraph PREP["1. Preparação, uma vez por projeto, com /preparar"]
        INS["Inspetor<br/>diagnóstico com evidência"]
        BASE["Arquivos base<br/>AGENTS.md, projeto.md, deploy, skills"]
        PLIMP["Plano de limpeza<br/>banco, pilha rápida, testes, adequação, remoção, slop, estrutura"]
        PROP["Perguntas<br/>só as que são suas, uma por vez"]
        ENTP["Entrega sozinho<br/>PR e merge dos arquivos base, pasta de produção"]
        INS --> BASE
        BASE --> PLIMP
        PLIMP --> PROP
        PROP --> ENTP
    end

    subgraph FEAT["2. Cada pedido, com /fluxo"]
        SES{{"A sessão sobrevive à queda da conexão?"}}
        SYNC{{"Produção igual à principal?"}}
        PL["Planejador<br/>critérios de aceite e tarefas"]
        G0{{"Gatilho: tarefa sem dependência, com vaga no teto"}}

        subgraph TAR["Uma cópia do código por tarefa, várias em paralelo"]
            IMP["Implementador<br/>escreve e roda o código"]
            GA{{"Gatilho A: pilha existente passou"}}
            TES["Testador<br/>cria e roda testes novos"]
            GB{{"Gatilho B: testes novos passaram"}}
            REV["Revisor<br/>diff, slop e documentação"]
            TEL["Verificador de tela<br/>se toca interface"]
            SEG["Segurança<br/>se toca área sensível"]
            GC{{"Gatilho C: todos aprovaram"}}
            IMP --> GA
            GA --> TES
            TES --> GB
            GB --> REV
            GB --> TEL
            GB --> SEG
            REV --> GC
            TEL --> GC
            SEG --> GC
        end

        REP["Reprovação<br/>soma uma tentativa"]
        BLQ["Tarefa bloqueada<br/>o planejador aponta a saída"]
        INT["Integração serial<br/>uma tarefa por vez"]
        DOC["Documentador<br/>documentação compartilhada"]
        GD{{"Gatilho D: só documentação alterada"}}

        SES -->|"sim"| SYNC
        SYNC --> PL
        PL --> G0
        G0 --> IMP
        GC --> INT
        INT --> DOC
        DOC --> GD
        GA -.-> REP
        GB -.-> REP
        GC -.-> REP
        REP -.-> IMP
        REP -.-> BLQ
        BLQ -.->|"segue pela saída recomendada, uma vez"| IMP
    end

    subgraph ENT["3. Entrega automática"]
        GE{{"Gatilho E: tudo integrado, nada bloqueado"}}
        PR["PR e merge na principal"]
        IMPL["implantar.sh, uma entrega por vez<br/>pasta conferida, cópia do banco, código, migração, contas de teste, reinício"]
        VS{{"Serviço ativo e respondendo?"}}
        AR["No ar<br/>produção é onde você testa"]
        VOLTA["Volta ao commit anterior<br/>principal sincronizada depois"]
        GE --> PR
        PR --> IMPL
        IMPL --> VS
        VS -->|"sim"| AR
        VS -.->|"não"| VOLTA
    end

    PONTE["Ponte<br/>relatório com o desenho da execução"]
    SUG["Sugestões guardadas<br/>lista numerada do projeto"]

    U -->|"/preparar"| INS
    ENTP -->|"você roda /fluxo com o plano"| SES
    U -->|"/fluxo com o pedido"| SES
    SES -.->|"direto no SSH: para e ensina a reabrir no tmux"| U
    GD --> GE
    GE -.->|"gatilho aberto: fica na branch de integração"| PONTE
    AR --> PONTE
    VOLTA --> PONTE
    PONTE -->|"relatório, roteiro de teste e comando de reversão"| U
    PONTE -->|"o que não travava a entrega"| SUG
    SUG -.->|"só quando você pede: /fluxo fazer as sugestões S3 e S7"| U
    U -.->|"reverter.sh, quando você quiser"| VOLTA
    BLQ -.->|"travou de novo: nada é entregue, e as perguntas vão no relatório"| PONTE
```

Linhas tracejadas são os caminhos de falha, de espera e de reversão.

## Princípios

- **Poucos papéis fixos.** Cada perfil tem uma função, um contexto limpo e permissões próprias.
- **Verificação em vez de instrução.** Teste, lint e conferência de arquivos valem mais do que texto pedindo cuidado.
- **Do mais barato ao mais caro.** Cada etapa só roda se a anterior passou.
- **Testes depois da implementação,** por um agente que parte dos critérios de aceite e não do código.
- **Todos executam, poucos alteram.** Qualquer agente roda a aplicação e os testes na sua cópia do código. A restrição é sobre o que cada um pode modificar.
- **Paralelismo por subagentes.** O orquestrador dispara várias cópias do mesmo perfil, cada uma em sua cópia do código. A integração é serial. Um teto em `projeto.md` diz quantas tarefas andam ao mesmo tempo.
- **Continuidade sem você.** Fim de etapa por condição verificável, limite de tentativas e estado gravado em arquivo. Nenhum agente fica esperando uma pessoa: a sessão é conferida antes de começar, a confirmação que apareceria na tela é negada na hora, e a tarefa que trava segue pela saída que o planejador recomenda.
- **Entrega automática, com volta garantida.** Quando todos os gatilhos passam, o trabalho vai para a principal e para produção sem esperar você. Toda entrega pode ser desfeita com um comando.
- **Um único relatório,** em formato fixo, com o desenho do que aconteceu e as dúvidas numeradas. Dúvida é só o que precisa de resposta; sugestão vai para uma lista guardada e só vira tarefa quando você pede.
- **Orientação em fonte única.** `AGENTS.md` é o arquivo real; `CLAUDE.md` só o importa.
- **Nada se remove sem evidência e sem teste.** Vale para a limpeza inicial e para qualquer feature.

## Preparação do projeto

Antes da primeira feature, o projeto passa por uma etapa própria: entender o que existe, criar os arquivos base e limpar.

```mermaid
flowchart TD
    U["Você<br/>chama /preparar"]
    INS["Inspetor<br/>diagnóstico com evidência"]
    BASE["Arquivos base<br/>AGENTS.md, CLAUDE.md, projeto.md, deploy, skills"]
    PLANO["Plano de limpeza<br/>banco, pilha rápida, testes, adequação, remoção, slop, estrutura"]
    PROP["Perguntas<br/>só as que são suas, uma por vez"]
    AP["Entrega sozinho<br/>PR e merge dos arquivos base, pasta de produção"]
    FL["/fluxo executa o plano<br/>mesmo caminho de uma feature"]
    DOC["Documentador<br/>corrige a documentação antiga"]
    REL["Relatório da ponte"]

    U --> INS
    INS --> BASE
    BASE --> PLANO
    PLANO --> PROP
    PROP --> AP
    AP --> FL
    FL --> DOC
    DOC --> REL
```

O `/preparar` não mexe em código. Ele pergunta só o que é seu, como os suspeitos de código morto e a pasta de produção, e o resto faz sozinho: leva os arquivos base à principal por PR e merge, cria a pasta de produção e, se houver sudo sem senha, instala o serviço.

**Diagnóstico.** O inspetor roda os comandos do projeto e anota o resultado real, mede quanto tempo a pilha de testes leva, mapeia as pastas, levanta que áreas têm teste, classifica cada documento como correto, desatualizado ou órfão, e procura código morto, slop, problemas de estrutura, o que falta e segredos versionados.

**Código morto exige três verificações.** Nenhuma referência no repositório, não é ponto de entrada e não é carregado de forma dinâmica. Faltou uma, o item é "suspeito": não entra no plano e vira dúvida para você.

**Slop tem lista fechada.** Está na seção "Slop" do `AGENTS.md`: comentário que repete o código, duplicação, abstração de um uso, defesa contra o que não acontece, erro engolido, depuração esquecida e arquivo de trabalho de agente versionado. O que não está na lista não é slop, e estilo não entra, para a limpeza não virar reescrita por gosto. Erro engolido não é limpo direto, porque tirar o `except` muda o que o sistema faz quando dá erro: cada um vira pergunta para você. Depois da limpeza, o implementador não escreve nada da lista e o revisor reprova o slop que o diff acrescenta, para ele não voltar.

**Arquivos base.** `AGENTS.md`, `CLAUDE.md`, `.cyberstack/projeto.md`, as skills locais de teste e de tela, a pasta `deploy/` com os scripts de implantação e a unidade do serviço, e as linhas do `.gitignore`. Só entra o que o diagnóstico confirmou; o resto fica em branco. É o único momento em que um agente escreve os arquivos de orientação. Depois das suas respostas, eles vão à principal sem esperar outra aprovação.

**Plano de limpeza,** nesta ordem:

1. Banco fora do alcance: se o código abre o banco por um caminho fixo, a adequação desse caminho é a primeira tarefa, sozinha, e todo o resto depende dela. É a única mudança feita sem rede de segurança, porque um teste gravando no banco de produção é pior que uma mudança pequena sem teste.
2. Pilha rápida: se a pilha de testes completa leva mais de 5 minutos, deixá-la rápida é a tarefa seguinte, sozinha, e todo o resto depende dela.
3. Rede de segurança: testes que registram o comportamento atual das áreas sem teste que serão tocadas.
4. Adequação à entrega: o que mais estiver fora do padrão, como banco fora do modo WAL ou falta do endereço de verificação.
5. Remoção de código morto, em grupos coesos, cada tarefa com a lista exata do que sai.
6. Slop: uma tarefa por tipo em cada área, com arquivo e linha, menos o erro engolido.
7. Estrutura: movimentos e junções de arquivos.
8. Documentação: corrigida no fim pelo documentador, a partir do diagnóstico.

Toda tarefa de limpeza tem três critérios fixos: a pilha de testes dá o mesmo resultado de antes, nenhum comportamento observável muda e nenhum arquivo fora da lista é alterado. Remoção, adequação, slop e estrutura dependem das tarefas de teste da mesma área, para a rede de segurança existir antes da mudança.

**Pilha rápida primeiro.** Cada tarefa roda a pilha inteira mais de uma vez, e a rede de segurança ainda a aumenta. No primeiro uso em um projeto real, a pilha levava 14 minutos na preparação e chegou a 33 no fim da limpeza: 22 das 69 horas foram espera de pilha. Depois, uma tarefa só a levou a pouco mais de 3 minutos. Por isso o `/preparar` olha o tempo que o inspetor mediu e, acima de 5 minutos, põe a pilha rápida antes de todas as outras tarefas. Ela muda como os testes rodam, e não o que a aplicação faz. Os meios de costume são dois, e a tarefa usa o que bastar para cumprir os critérios: rodar os testes em paralelo, com número fixo de processos, e baratear só dentro dos testes o custo que existe para proteger a produção, como o embaralhamento de senha. Os critérios dela: a pilha termina em menos de 5 minutos, rodam os mesmos testes de antes, duas rodadas seguidas dão o mesmo resultado, um arquivo de teste sozinho continua rodando pelo comando de antes e nada do que a aplicação carrega em produção muda. Quando o inspetor não pôde rodar a pilha, por causa do banco, a tarefa entra no plano do mesmo jeito, e o `/fluxo` a dispensa se a pilha, medida depois, couber no limite.

**Pasta de produção.** É um clone separado do repositório, de onde o serviço roda com o banco real. O `/preparar` cria o clone e instala as dependências, sem rodar migração nem a aplicação e sem tocar em banco: isso é da primeira implantação. Se o sistema já roda de outra pasta, a troca fica com você, e o relatório traz os passos.

**Execução.** Com os arquivos base na principal e a produção pronta, você roda `/fluxo executar o plano em .cyberstack/preparacao/plano.md`. A limpeza percorre o mesmo caminho de uma feature, com os mesmos gatilhos.

## Visão geral de uma feature

```mermaid
flowchart TD
    U["Você<br/>pede, responde, testa e aprova"]
    P["Perfil ponte<br/>relatório com o desenho do fluxo"]
    O["Orquestrador<br/>comando /fluxo, confere gatilhos"]
    PL["Planejador<br/>critérios de aceite e tarefas"]
    T["Tarefas em paralelo<br/>ver o diagrama de gatilhos"]
    I["Integração serial<br/>uma tarefa por vez"]
    D["Documentador<br/>documentação compartilhada"]
    E["Entrega automática<br/>PR, merge e implantação"]
    A["Produção<br/>o mesmo ambiente do seu teste"]

    U -->|pedido e respostas| P
    P -->|relatório| U
    P --> O
    O --> PL
    PL --> T
    T --> I
    I --> D
    D --> E
    E --> A
    A -->|estado final em arquivo| P
    T -.->|tarefa que trava duas vezes: perguntas no relatório| P
```

No Claude Code, quem conversa com você é sempre a sessão principal, que faz o papel de orquestrador. A ponte é um subagente que escreve o relatório lendo só os artefatos, e o orquestrador repassa o texto sem alterar.

## Gatilhos de disparo

```mermaid
flowchart TD
    O["Orquestrador<br/>lê o plano"]
    G0{{"Gatilho: tarefa sem dependência<br/>e com vaga no teto"}}
    TA["Tarefa A<br/>cópia própria do código"]
    TB["Tarefa B<br/>cópia própria do código"]
    TC["Tarefa C<br/>cópia própria do código"]

    O --> G0
    G0 --> TA
    G0 --> TB
    G0 --> TC
    TB --> IMP

    subgraph CADA["Dentro de cada tarefa"]
        IMP["Implementador<br/>escreve e roda o código"]
        GA{{"Gatilho A: pilha existente passou"}}
        TES["Testador<br/>cria e roda testes novos"]
        GB{{"Gatilho B: testes novos passaram"}}
        REV["Revisor<br/>diff, slop e documentação"]
        TEL["Verificador de tela<br/>se toca interface"]
        SEG["Segurança<br/>se toca área sensível"]
        GC{{"Gatilho C: todos aprovaram"}}
        REP["Reprovação<br/>soma uma tentativa"]
        ARB["Revisor arbitra<br/>uma vez por teste"]

        IMP --> GA
        GA --> TES
        TES --> GB
        GB --> REV
        GB --> TEL
        GB --> SEG
        REV --> GC
        TEL --> GC
        SEG --> GC
        GA -.->|não passou| REP
        GB -.->|não passou| REP
        GC -.->|alguém reprovou| REP
        REP -.->|até a segunda| IMP
        IMP -.->|contesta um teste| ARB
        ARB -.->|teste errado| TES
        ARB -.->|teste certo| IMP
    end

    GC --> INT["Integração serial<br/>uma tarefa por vez"]
    REP -.->|terceira tentativa| BLQ["Tarefa bloqueada<br/>o planejador aponta a saída"]
    BLQ -.->|segue pela saída recomendada, uma vez| IMP
```

Há dois pontos de disparo em leque: o orquestrador abre um implementador por tarefa independente, e o Gatilho B abre revisor, verificador de tela e segurança ao mesmo tempo sobre o mesmo diff. Entre eles o disparo é em série. Os três usam a mesma cópia do código, mas cada um sobe a aplicação com banco de exemplo e porta próprios, em uma pasta temporária fora dela, para um não interferir no outro.

O que o orquestrador confere em cada gatilho:

| Gatilho | Dispara | Condição |
|---|---|---|
| Tarefa liberada | Um implementador por tarefa, em paralelo | A tarefa não depende de outra ainda pendente e há vaga no teto de tarefas ao mesmo tempo. |
| A | Testador | O implementador respondeu PRONTO e a pilha existente passa quando o orquestrador chama o script da pilha. |
| B | Revisor, verificador de tela, segurança | O testador aprovou, a pilha completa passa e ele só alterou arquivos nas pastas de teste. |
| C | Integração | Todos os disparados aprovaram e nenhum deles alterou o código. |
| D | Entrega | O documentador só alterou as pastas de documentação compartilhada. |
| E | PR, merge e implantação | Todas as tarefas integradas ou retiradas, nenhuma bloqueada, pilha completa passando na integração e entrega automática ligada. |

O orquestrador não aceita relato: ele mesmo chama o script da pilha, que responde com o comprovante do código que está na cópia ou roda de verdade quando não há comprovante, e olha a lista de arquivos de cada commit. "A pilha passa" quer dizer que não há falha além das que já existiam antes da execução, medidas por ele na branch de integração. Tela e segurança são disparadas pelo que o diff toca, não só pelo que o plano previu.

Tarefa marcada como `Tipo: testes`, usada na rede de segurança da limpeza, não passa pelo implementador: começa direto no testador. Tarefa `Tipo: banco`, que tira do código o caminho fixo do banco, vai sozinha antes de todas, e nada roda antes dela.

Tarefa `Tipo: pilha`, que deixa a pilha de testes rápida, vai sozinha logo depois, e as outras esperam por ela. O implementador entrega o comando novo da pilha. No Gatilho A, o orquestrador roda a pilha duas vezes por esse comando, em uma pasta de comprovantes só da tarefa: as duas têm de passar, sem nenhum teste a menos que antes, conferidos também pelo nome quando o executor de testes sabe listar, e dentro do limite de tempo. Teste que falha em uma rodada e passa na outra reprova. Se o único problema for o tempo, e a pilha já estiver mais rápida que antes, a tarefa volta uma vez; na entrega seguinte, segue com o tempo alcançado, e o relatório diz que o limite não foi atingido. O comando da pilha da execução só muda quando a tarefa integra: aí o orquestrador instala de novo as dependências, troca o comando no `AGENTS.md` e na skill de testes, mede de novo a linha de base e só então libera as outras tarefas. Se a pilha já cabia no limite quando ele mediu, a tarefa é dispensada.

## Pilha de testes sem repetição

Cada gatilho confere a pilha de testes, e cada agente a roda antes de entregar. Sem cuidado, a mesma pilha roda várias vezes sobre o mesmo código: o implementador mede a linha de base que o orquestrador já mediu, o orquestrador refaz a rodada que o implementador acabou de fazer, e depois a do testador. No primeiro uso em um projeto real, com uma pilha de 20 minutos, cerca de metade das rodadas foi assim.

Por isso ninguém chama a pilha direto. Orquestrador e subagentes usam o `pilha.sh`, que roda a pilha **uma vez por código**. A única exceção é o implementador da tarefa de pilha rápida, enquanto monta o comando novo.

```mermaid
flowchart TD
    PED["Pedido da pilha<br/>orquestrador ou subagente"]
    TEM{{"O código da cópia já tem comprovante?"}}
    LE["Responde com o comprovante<br/>sem rodar"]
    RODA["Roda a pilha<br/>desligada de quem pediu"]
    GRAVA["Grava o comprovante<br/>resultado e impressão digital do código"]
    PASSOU{{"Passou?"}}
    SEGUE["O gatilho segue"]
    INST{{"Falha em teste que a tarefa não tocou<br/>e que passa sozinho três vezes?"}}
    REPETE["Teste instável<br/>anotado, e a pilha repete uma vez"]
    REP["Reprovação<br/>soma uma tentativa"]

    PED --> TEM
    TEM -->|sim| LE
    TEM -->|não| RODA
    RODA --> GRAVA
    LE --> PASSOU
    GRAVA --> PASSOU
    PASSOU -->|sim| SEGUE
    PASSOU -->|não| INST
    INST -->|não| REP
    INST -->|sim| REPETE
    REPETE -->|passou| SEGUE
    REPETE -->|falhou de novo| REP
```

- **Comprovante.** O script grava o resultado na pasta da execução, junto com a impressão digital do código: o hash de árvore do git sobre o conteúdo da cópia, contando os arquivos versionados e os novos que o git não ignora. Pedido sobre código que já tem comprovante é respondido com ele, sem rodar.
- **Código é o conteúdo.** Commit ou merge que não muda nenhum arquivo não pede rodada nova. A cópia de uma tarefa nasce igual à integração, então a linha de base do implementador já está pronta. Na integração, a pilha só roda de verdade quando o merge juntou código de outra tarefa.
- **O orquestrador continua sem aceitar relato.** Em cada gatilho ele mesmo chama o script e lê o comprovante do código que está na cópia. Se o agente entregou sem rodar, ou mexeu no código depois de rodar, não há comprovante e a pilha roda de verdade.
- **A rodada não morre com quem pediu.** Ela acontece desligada da sessão. Se a chamada for interrompida, ou a sessão cair, a rodada segue até gravar o resultado, e chamar de novo espera por ela em vez de começar outra.
- **Falha também fica gravada.** Ninguém repete a pilha para ver se passa. As exceções são o teste instável, descrito em [Reprovação e bloqueio](#reprovação-e-bloqueio), a falha que veio do ambiente e não do código, e a segunda rodada da conferência da tarefa de pilha rápida. Só o orquestrador repete, e o script aceita uma repetição por código.
- **Tempo máximo.** A pilha que passa do limite é encerrada e a falha fica gravada. O limite é três vezes a duração da linha de base, com piso de um minuto; sem ele, duas horas. Quando a tarefa de pilha rápida troca o comando, o limite da execução fica como estava. Uma rodada em curso também pode ser encerrada à mão, com `kill` no processo que o script mostra.

Com isso, uma volta de tarefa roda a pilha de duas a três vezes, em vez de cinco ou seis: depois do implementador, depois do testador e, se o merge mudou o código, na integração.

O que sobra é o tamanho da própria pilha. Quando ela passa de 5 minutos, deixá-la rápida é a primeira tarefa da limpeza, como está em [Preparação do projeto](#preparação-do-projeto).

O que o script precisa do projeto:

- **O ambiente fora do git.** Para o script reconhecer o mesmo código em duas cópias, o `.venv/` tem de estar no `.gitignore`. O `/preparar` cuida disso.
- **Arquivo que a própria pilha grava.** Se a pilha deixa na cópia um arquivo novo que o git não ignora, como um relatório de cobertura, o script percebe que o conteúdo mudou durante a rodada, não grava comprovante e mostra qual arquivo foi. O orquestrador anota o caminho em `pilhas/ignorar`, o arquivo deixa de contar como código, e a sugestão de pô-lo no `.gitignore` vai no relatório. Cada linha vale como um caminho exato, sem curinga, só alcança arquivo que está fora do git, e a lista fica anotada em cada comprovante.
- **Submódulo ou repositório aninhado.** Do que está lá dentro o git guarda só o commit, então a impressão digital não é confiável: o script avisa e roda a pilha toda vez.
- **Ambiente.** O comando da pilha roda com o ambiente de quem chamou. Variável de que a pilha precisa vai escrita no próprio comando.

## Execução sem ninguém olhando

Uma execução longa roda de noite e sem ninguém no terminal. O primeiro uso em um projeto real foi medido do começo ao fim: de 69 horas, 28 foram de execução parada sem ninguém ver. Foram duas causas, e cada uma ganhou a sua trava.

```mermaid
flowchart TD
    FL["/fluxo é digitado"]
    SES{{"sessao.sh<br/>a sessão está direto em um SSH?"}}
    PARA["Para antes de criar qualquer coisa<br/>e ensina a reabrir dentro do tmux"]
    EXE["Execução<br/>orquestrador e subagentes"]
    CMD["Um comando faria o Claude Code<br/>pedir confirmação na tela"]
    MODO{{"Sessão no modo sem permissões<br/>ou no automático?"}}
    NEGA["sem-pergunta.sh responde não<br/>na hora, com o motivo"]
    REFAZ["Quem chamou refaz o comando<br/>com o caminho por extenso"]
    TELA["O pedido aparece para você<br/>como sempre"]

    FL --> SES
    SES -->|sim| PARA
    SES -->|não| EXE
    EXE --> CMD
    CMD --> MODO
    MODO -->|sim| NEGA
    MODO -->|não| TELA
    NEGA --> REFAZ
    REFAZ --> EXE
```

**A sessão morre com a conexão.** Sessão do Claude Code aberta direto em um SSH acaba quando a conexão cai, e leva junto os subagentes e as pilhas em andamento. No uso medido isso aconteceu duas vezes, e a segunda custou 17 horas, até alguém voltar ao terminal. Agora o primeiro passo do `/fluxo` roda o `sessao.sh`, que sobe pela árvore de processos: se encontra o `sshd` antes de um `tmux` ou `screen`, o `/fluxo` para antes de criar qualquer coisa e mostra como reabrir a sessão dentro do tmux. Você pode mandar seguir assim mesmo.

**Um pedido de confirmação fica na tela.** Mesmo no modo sem permissões, o Claude Code para e pede confirmação em alguns comandos. Os dois casos vistos são de `rm` com curinga: sozinho depois de um `cd`, como em `cd pasta && rm -rf *`, e debaixo de variável, como em `rm -f $D/*`. O pedido de um subagente em segundo plano aparece na sessão principal e não tem tempo limite. No uso medido, cinco pedidos assim ficaram esperando, e dois deles seguraram uma noite inteira: 14 e 12 horas.

A trava é um gancho do Claude Code, o `sem-pergunta.sh`, declarado no cabeçalho de cada perfil e dos dois comandos, no evento que antecede o pedido de confirmação (`PermissionRequest`):

- **Responde "não" na hora.** Quem chamou recebe a negação com o motivo e a forma que passa, e refaz o comando. Em experimento, o mesmo comando deixou um agente sem o gancho esperando até alguém responder, e foi negado em 3 segundos no agente com o gancho.
- **Não aprova nada.** Ele só responde ao que o Claude Code já decidiu perguntar. Um comando perigoso continua sem rodar.
- **Vale quando ninguém é esperado no terminal:** sessão no modo sem permissões ou no automático. Nos modos em que você aprova cada coisa à mão, o gancho não responde, e o pedido aparece para você como sempre. Ele também não responde pela ferramenta de pergunta ao usuário.
- **Cada perfil tem o seu.** Gancho registrado pela sessão principal não alcança subagente, então a declaração está em todos os perfis. O da sessão principal é registrado quando o `/fluxo` ou o `/preparar` é digitado, e se perde quando a sessão é reaberta: digitar `/fluxo continuar` o devolve.
- **Os perfis já sabem a forma que passa:** remoção com o caminho escrito por extenso, absoluto e sem curinga; para esvaziar uma pasta, `find <caminho> -mindepth 1 -delete`.

Com a stack instalada dentro de um projeto, e não na pasta pessoal, o Claude Code só roda os ganchos dos perfis depois que você aceita o aviso de confiança da pasta, que ele mostra ao abrir a primeira sessão ali.

Se você usa `CLAUDE_CODE_EVEN_MORE_DANGEROUSLY_SKIP_PERMISSIONS`, que tira o pedido de confirmação do `rm`, saiba que o Claude Code ignora essa variável enquanto existe um gancho de `PermissionRequest`. Com a stack, esses comandos passam a ser negados em vez de rodar.

## Perfis

| Perfil | Modelo | Esforço | Altera | Quando entra |
|---|---|---|---|---|
| Orquestrador (`/fluxo` e `/preparar`) | opus | high | Artefatos; no `/preparar`, os arquivos base; a orientação, só com proposta que você aprovou e, na tarefa de pilha rápida, o comando da pilha | Sempre. É a sessão principal. |
| inspetor | opus | high | Nada | Uma vez por projeto, no `/preparar`. |
| planejador | opus | high | Nada | No início de cada feature, dispensado em pedido pequeno. E quando uma tarefa bloqueia. |
| implementador | opus | medium | Código e documentação junto do código | Um por tarefa. |
| testador | sonnet | high | Só as pastas de teste | Depois do Gatilho A. |
| revisor | opus | high | Nada | Depois do Gatilho B, sempre. E como árbitro de teste contestado. |
| verificador-tela | sonnet | medium | Nada | Depois do Gatilho B, se a tarefa toca interface. |
| seguranca | opus | xhigh | Nada | Depois do Gatilho B, se a tarefa toca área sensível. |
| documentador | sonnet | medium | Só a documentação compartilhada | Uma vez, depois da integração. |
| ponte | sonnet | medium | Nada | Uma vez, no fim. |

Todos podem executar código na sua cópia. Nenhum subagente faz nada com efeito fora dela: banco de produção, envio real de mensagem, cobrança, push ou implantação. Merge e implantação são feitos só pelo orquestrador, na entrega, pelos scripts do projeto.

Se o limite da assinatura apertar, o primeiro ajuste é o implementador para `sonnet` com esforço `high`, e depois o orquestrador para esforço `medium`.

O modelo e o esforço escritos no cabeçalho de `/fluxo` e de `/preparar` valem só no turno em que o comando é digitado. Os subagentes rodam em segundo plano, e cada retorno abre um turno novo, que usa o modelo e o esforço da sessão. Para o orquestrador rodar como na tabela do começo ao fim, abra a sessão já em `opus` com esforço `high`. É também na sessão que se baixa o esforço dele.

### O que cada um faz

- **Inspetor.** Examina o repositório inteiro e entrega o diagnóstico. Comando que ele não rodou não entra como confirmado. Da pilha de testes, anota também o tempo e os testes mais lentos. Não roda nada que aponte para o banco ou para as integrações de produção.
- **Planejador.** Lê o código, roda o sistema se precisar, escreve os critérios de aceite e divide em tarefas. Duas tarefas só são independentes se não tocam os mesmos arquivos. Quando uma tarefa bloqueia, analisa o bloqueio e aponta a saída recomendada, que a execução segue sozinha, uma vez.
- **Implementador.** Confere a linha de base antes de começar, pelo comprovante da integração, implementa executando e só entrega com a pilha passando. Não altera teste existente para fazê-lo passar e não escreve os testes da feature. Na tarefa de pilha rápida, pode ajustar um teste existente só no que o impede de rodar junto com os outros. Pode contestar um teste do testador que considere errado.
- **Testador.** Lê os critérios de aceite antes do diff e escreve pelo menos um teste por critério. Se acha defeito, reprova com o teste que falha; não conserta o código.
- **Revisor.** Procura critério não atendido, defeito, teste que só confirma a implementação, código desnecessário, slop da lista que o diff acrescenta, documentação de módulo desatualizada e alteração indevida nos arquivos de orientação. Todo bloqueante tem arquivo, linha e cenário. Também arbitra teste contestado.
- **Verificador de tela.** Sobe a aplicação da tarefa em uma porta temporária e a usa pelo navegador, como uma pessoa, com as contas de teste. Tira uma captura por passo e tenta também os caminhos errados. Não consulta banco, API nem código.
- **Segurança.** Segue o dado da entrada até o uso. Só bloqueia com caminho de exploração.
- **Documentador.** Lê o diff integrado e corrige a documentação compartilhada. Na limpeza, corrige também o que o diagnóstico apontou. Se um arquivo de orientação ficou desatualizado, propõe a mudança em vez de fazer.
- **Ponte.** Relata o que os artefatos dizem, sem interpretar nem suavizar. Falha aparece primeiro. Separa a dúvida, que precisa de resposta, da sugestão, que vai para a lista guardada.

## Reprovação e bloqueio

1. Qualquer gatilho que falhe soma uma tentativa e é anotado no registro de aprendizado.
2. A tarefa volta ao implementador com o motivo e nada mais.
3. O caminho é refeito desde o Gatilho A.
4. Na terceira tentativa a tarefa é marcada como bloqueada. As outras continuam, menos as que dependem dela, que ficam bloqueadas também.

**Teste contestado.** O implementador não mexe em teste, mas pode contestar um teste do testador que considere errado. O revisor arbitra, uma vez por teste, com o critério de aceite como régua. Teste errado volta ao testador para correção, e a reprovação que ele causou deixa de contar. Teste certo volta ao implementador, sem nova contestação. Se o critério não decide, a tarefa bloqueia e segue pela regra da tarefa bloqueada, abaixo.

**Teste instável.** Falha que não está na linha de base, em teste que a tarefa não criou nem alterou, pode ser de teste que passa sozinho e falha de vez em quando. Antes de reprovar, o orquestrador roda só esse teste três vezes. Se falhar em alguma, é reprovação normal. Se passar nas três, ele anota o teste como instável, o que o leva ao relatório, e repete a pilha uma única vez. Se ela falhar de novo, é reprovação: o teste só falha junto com os outros, e a causa pode estar no código da tarefa. Só o orquestrador repete uma rodada, e o script aceita uma repetição por código; subagente relata a falha e segue.

**Tarefa bloqueada segue sozinha, uma vez.** A execução não para para perguntar. O planejador analisa o bloqueio e escreve o que travou, as perguntas cuja resposta destrava a tarefa, cada uma com a opção que ele recomenda, e o caminho recomendado: prosseguir, outra solução ou esperar você. Nos dois primeiros, o orquestrador segue sem perguntar: as respostas recomendadas passam a valer como critério da tarefa e ela é reaberta com tentativas novas, ou o planejador a reescreve. O relatório mostra isso entre as decisões tomadas por você, com o que travou e a opção seguida.

A tarefa espera por você em três casos: quando o planejador recomenda esperar, porque falta algo que só você fornece ou porque a saída entregaria menos do que você pediu; quando ela bloqueia pela segunda vez; e quando bloqueia uma tarefa que já foi reescrita, ou que nasceu da troca de outra. Tirar tarefa ou critério do pedido é sempre seu. Nesses casos as outras tarefas vão até o fim, nada é entregue, e o relatório traz o que travou, o caminho recomendado e as perguntas, com a recomendada de cada uma. Quando você responde, a execução segue de onde parou.

Se a pilha falhar depois de um merge na integração, o merge é desfeito e a tarefa é tratada como reprovada. O mesmo vale para conflito de merge. Nos dois casos, a tarefa volta ao implementador já com o código das outras tarefas integradas.

## Entrega automática e reversão

O sistema em produção é também o ambiente em que você testa. Por isso, sucesso nos gatilhos significa entrega completa, sem esperar verificação humana, e toda entrega precisa poder ser desfeita.

```mermaid
flowchart TD
    GE{{"Gatilho E: tudo integrado e passando"}}
    PR["PR e merge na principal"]
    FI["Fila<br/>uma implantação por vez"]
    CP{{"Pasta de produção sem alteração<br/>fora de commit"}}
    BK["Cópia do banco"]
    IM["Código, dependências, migração<br/>e contas de teste"]
    RS["Reinício do serviço"]
    VS{{"Verificação: serviço ativo e respondendo,<br/>duas vezes seguidas"}}
    OK["No ar<br/>commit e cópia registrados"]
    VA["Volta sozinha ao commit anterior"]
    SY["Principal sincronizada<br/>commit novo com o conteúdo que está no ar"]
    FA["Produção fora do ar<br/>para tudo e avisa você"]
    NE["Nada mudou em produção<br/>tenta de novo e relata"]
    NP["Nada mudou em produção<br/>relata os arquivos, sem tentar de novo"]

    GE --> PR
    PR --> FI
    FI --> CP
    CP -->|limpa| BK
    CP -.->|tem alteração| NP
    BK --> IM
    IM --> RS
    RS --> VS
    VS -->|passou| OK
    VS -.->|falhou| VA
    VA -->|voltou| SY
    VA -.->|não voltou| FA
    BK -.->|parou antes de trocar o código| NE
```

**Quando entrega.** O Gatilho E fecha quando todas as tarefas foram integradas, nenhuma ficou bloqueada, a pilha completa passa na integração e a entrega automática está ligada em `projeto.md`. Com qualquer tarefa bloqueada, nada é entregue: o trabalho fica na branch de integração e o relatório diz por quê. Quando você responde às perguntas dela, a execução segue de onde parou.

**Como entrega.** O orquestrador abre o pull request com o resumo do plano e os vereditos e faz o merge. Em repositório sem pull request, avança a principal direto. Se o merge for recusado por conflito ou por regra do repositório, ele não força. Em seguida roda `deploy/implantar.sh` na pasta de produção, que:

1. confere que a pasta de produção não tem alteração fora de commit;
2. copia o banco SQLite, pela API de cópia do próprio SQLite, segura com o sistema no ar;
3. coloca o código do commit e, com a configuração desse commit, instala dependências e roda a migração;
4. reinicia o serviço;
5. verifica, duas vezes seguidas, que o serviço está ativo e que o endereço de verificação responde;
6. registra a implantação: data, commit, cópia do banco e resultado.

Na primeira implantação, o registro ganha também o commit que já estava no ar, para a primeira entrega ter para onde voltar.

Só uma implantação roda por vez em cada pasta de produção. Se duas entregas do mesmo projeto chegarem juntas, a segunda espera a primeira acabar e parte do que ela deixou no ar. A reversão entra na mesma fila.

**Se a verificação falha,** o script volta sozinho ao commit que estava no ar e reinicia, sem rodar migração de novo. O orquestrador então devolve à principal o conteúdo que está no ar, com um commit novo, para ela não ficar com código que falhou.

**Se o script para antes de trocar o código,** por falha de rede ou da cópia do banco, o orquestrador tenta mais uma vez. Se repetir, relata como não entregue e a principal fica à frente da produção até a próxima entrega.

**Se a pasta de produção tem alteração fora de commit,** o script também para antes de trocar o código, e diz quais arquivos são. Vale para arquivo editado à mão e para arquivo solto no caminho de um arquivo que o commit traz. Sem essa conferência, a edição faria a entrega passar por quebrada, ou iria ao ar misturada com a versão nova, sem aviso. O orquestrador não tenta de novo e não mexe nesses arquivos: relata como não entregue, com a lista. Leve a alteração à principal pelo caminho normal, ou descarte, e a entrega vai na próxima vez; para não esperar, rode `deploy/implantar.sh` na pasta de produção. Não grave a alteração em commit ali: a pasta fica em commit solto, e o commit sairia do ar na troca seguinte. Projeto em que a instalação, a migração ou o próprio serviço escreve em arquivo rastreado pelo git é barrado em toda entrega: esse arquivo tem de sair do git.

**Voltar uma versão quando você quiser.** Na pasta de produção:

| Comando | Efeito |
|---|---|
| `deploy/reverter.sh` | Volta para a implantação bem-sucedida anterior. Rodar de novo volta mais uma. |
| `deploy/reverter.sh <commit>` | Volta para um commit específico. |
| `deploy/reverter.sh --listar` | Mostra as implantações registradas. |
| `deploy/reverter.sh --restaurar-banco <cópia>` | Restaura o banco de uma cópia e reinicia. |

A volta funciona mesmo sem acesso ao remoto, porque o commit já está na pasta de produção. Quando a volta troca o código e a pasta tem alteração fora de commit, ela para antes de mexer em qualquer coisa, inclusive no banco, e diz os arquivos.

Voltar o código não volta o banco. Restaurar a cópia apagaria tudo o que foi gravado depois dela, então isso só acontece quando você pede. O que torna isso seguro é a regra de migração do `AGENTS.md`: migração só acrescenta, de modo que a versão anterior do código funciona com o banco novo.

**Depois de uma reversão,** a principal ainda contém o código que saiu do ar. No início do próximo `/fluxo`, o orquestrador compara o commit em produção com a ponta da principal e consulta o registro de implantações. Se a ponta da principal já esteve em produção, ele cria um commit que devolve à principal o conteúdo exato do que está no ar e confere que ficou idêntico. Só então começa a feature nova.

**Commit seu direto na principal,** que nunca foi implantado, não é reversão: nada é desfeito, e ele vai ao ar com a próxima entrega.

**Queda de máquina.** O serviço roda como unidade systemd com `Restart=always`, habilitada na inicialização: volta se o processo cair e sobe sozinho quando a máquina liga. O banco em modo WAL resiste a desligamento abrupto. Se o sistema roda em máquina virtual, falta configurar no hospedeiro o início automático da própria máquina virtual.

**O que foi testado.** Os dois scripts rodam em simulação, com um serviço Python e banco SQLite: implantação boa com migração, implantação quebrada com volta automática, reversão manual com o banco preservado, restauração de banco e falha total. A simulação está em `testes/implantacao.sh`. A unidade systemd passa no `systemd-analyze verify`, mas a instalação dela e os comandos com sudo não foram testados em uma máquina real.

**O risco que fica.** Sem ambiente separado, um defeito que passe por todos os gatilhos chega aos usuários antes de você ver. Para sistemas que cobram ou enviam mensagens a clientes, `projeto.md` tem a opção de segurar a entrega quando a execução toca área sensível. Ela vem desligada.

## Estado e artefatos

Tudo o que acontece fica em arquivo, para a execução poder ser retomada e para a ponte ter de onde ler.

```
.cyberstack/
  projeto.md                     configuração do fluxo
  preparacao/
    diagnostico.md               saída do inspetor
    plano.md                     plano de limpeza
  execucoes/sugestoes.md         sugestões guardadas de todas as execuções, numeradas
  execucoes/<data>-<pedido>/
    pedido.md                    o pedido, como foi escrito
    plano.md                     critérios de aceite e tarefas
    linha-de-base.md             resultado da pilha antes de qualquer tarefa
    pilhas/
      comando                    o comando da pilha, como o script o executa
      ignorar                    arquivos que a própria pilha grava e que não são código
      limite                     tempo máximo de uma rodada, em segundos
      <código>.txt               comprovante: resultado, duração e resumo da rodada
      <código>.log               saída completa da rodada
    pilha-nova/                  só na tarefa de pilha rápida: o comando novo e os comprovantes dele, até ela integrar
    decisoes.md                  o que foi decidido sem perguntar
    aprendizado.md               reprovações e propostas de correção
    documentacao.md              saída do documentador
    entrega.md                   resultado da entrega e comando de reversão
    relatorio.md                 relatório da ponte, com o desenho
    relatorio-<n>.md             relatório anterior, quando a execução voltou a andar com as suas respostas
    <tarefa>/
      estado.json                estado, tentativas e número da volta
      entrega-<volta>.md         saída do implementador
      testes-<volta>.md          saída do testador
      revisao-<volta>.md         saída do revisor
      tela-<volta>.md            saída do verificador de tela
      seguranca-<volta>.md       saída do revisor de segurança
      capturas-<volta>/          uma imagem por passo do roteiro
      arbitragem-<volta>.md      decisão do árbitro, se um teste for contestado
      bloqueio-<volta>.md        o que travou, as perguntas e o caminho recomendado, se a tarefa bloquear
      respostas-<volta>.md       as respostas, e se foram suas ou da recomendação seguida sozinha
.claude/worktrees/
  <data>-<pedido>-integracao/    cópia do código da integração
  <data>-<pedido>-<tarefa>/      cópia do código de cada tarefa
```

A pasta da execução leva a data e o pedido em poucas palavras, como `2026-01-31-exportar-relatorio`, e guarda o pedido como foi escrito: é por ele que uma execução interrompida é reconhecida e retomada. Cada volta de uma tarefa grava as suas saídas com o número da volta. Nada é sobrescrito, e a retomada sabe qual saída vale.

Estados de uma tarefa: `implementando`, `testando`, `verificando`, `aprovada`, `integrada`, `bloqueada`, `retirada`.

A pasta em que você trabalha não é tocada pelo `/fluxo`. Com o Gatilho E fechado, o resultado vai para a branch principal e para produção; caso contrário, fica na branch `fluxo/<data>-<pedido>/integracao`.

## Relatório da ponte

Formato fixo, sempre com as mesmas nove seções:

1. **Situação:** concluído, concluído com ressalvas ou bloqueado, e o estado da entrega: no ar, não entregue, ou voltou sozinha à versão anterior.
2. **O que foi entregue,** em linguagem simples, e o que não foi.
3. **Como foi a execução:** o caminho que as tarefas percorreram.
4. **Evidência:** testes, revisão, tela, segurança e documentação, com os números copiados dos artefatos.
5. **Decisões tomadas por você:** o que os agentes escolheram sozinhos nos pontos ambíguos, e a saída seguida quando uma tarefa travou.
6. **Dúvidas:** só as que precisam de resposta, numeradas, com opções, a recomendada e o que fica parado. Respondíveis com algo como "1B, 2A". No fim, quantas sugestões foram para a lista e quais são as mais sérias.
7. **Próximo passo:** o que acontece se você não fizer nada, e o comando para voltar à versão anterior.
8. **Como testar:** endereço do sistema e roteiro guiado.
9. **Propostas de melhoria permanente:** para aprovar ou recusar.

### O desenho do fluxo no relatório

A seção 3 se ajusta à complexidade do que aconteceu:

- **Sempre:** uma linha por tarefa, legível em qualquer tela, com as etapas percorridas e o número de tentativas.
- **Com duas ou mais tarefas, alguma reprovação ou algum bloqueio:** também um desenho em Mermaid, com um nó por tarefa, quais partiram juntas, quais dependiam de outras, quantas tentativas cada uma levou e o que ficou bloqueado.

O desenho mostra só o que está nos artefatos. Um exemplo com três tarefas, em que a T3 dependia da T1 e a T2 foi bloqueada:

```mermaid
flowchart LR
    P["Plano<br/>3 tarefas"]
    T1["T1 login<br/>1 tentativa"]
    T2["T2 exportação<br/>3 tentativas"]
    T3["T3 painel<br/>2 tentativas"]
    B["Bloqueada<br/>teste de exportação falha"]
    I["Integração"]
    D["Documentação"]
    A["Não entregue<br/>fica na branch de integração"]
    P --> T1
    P --> T2
    T1 --> T3
    T1 --> I
    T3 --> I
    T2 -.-> B
    I --> D
    D --> A
```

No terminal o Mermaid aparece como texto. O relatório fica salvo em `relatorio.md`, na pasta da execução, para abrir em um visualizador de Markdown e ver o desenho.

### Sugestões guardadas

Revisor e segurança sempre têm o que sugerir, mesmo quando aprovam: uma melhoria, um endurecimento, um risco que hoje não tem caminho de exploração. No primeiro uso em um projeto real, cada sugestão voltava no relatório como dúvida, com a recomendação de fazer. Respondidas de uma vez, viravam uma execução nova, cuja revisão gerava outras tantas. O plano tinha 11 tarefas e terminou com 30, em três execuções, e a terceira ainda trouxe 13 dúvidas.

Agora a ponte separa:

- **Dúvida** é a pergunta de tarefa que continua bloqueada, a que tem algo parado esperando por ela, e a que é sobre o próprio pedido, quando ele era ambíguo e a outra leitura mudaria o que a entrega faz. Só essas entram na seção 6.
- **Sugestão** é todo o resto. Não vira pergunta e não ganha recomendação. Vai para a lista do projeto, em `.cyberstack/execucoes/sugestoes.md`, uma por linha, com número, a tarefa e o perfil que a levantou:

```
- [ ] **S12** · T3 · segurança: `app.py:120`: a rota aceita arquivo sem limite de tamanho
- [x] **S13** · T3 · revisor: `app.py:88`: consulta repetida dentro do laço (feita em 2026-02-03-limites)
- [-] **S14** · T5 · testador: falta teste para arquivo vazio (descartada em 2026-02-03-limites)
```

Quem escreve na lista é o `sugestoes.sh`, a partir do bloco que a ponte põe no fim do relatório: ele numera, não repete o que já está lá e devolve a linha que fecha o relatório, com quantas entraram. O mesmo ponto levantado por dois agentes vira uma linha só, e a ordem é da mais séria para a menos.

Nada da lista vira tarefa sozinho. Para fazer: `/fluxo fazer as sugestões S12 e S14`, que percorre o caminho normal e marca as feitas na entrega. Para descartar: `/fluxo descartar as sugestões S13 e S15`, ou apagar a linha. A lista fica fora do git, junto das execuções: ela pode trazer ponto de segurança do projeto, que não é para ir ao repositório.

Dúvidas chegam juntas no relatório, enquanto os agentes seguem com a melhor suposição. Ninguém pergunta nada no meio da execução. Ela só para em três casos: sessão direto em um SSH, logo no começo, produção fora do ar, e ação irreversível que a entrega não previa.

## Seu teste

- **Você testa em produção,** depois da entrega, seguindo o roteiro guiado do relatório.
- **Roteiro guiado:** nasce dos critérios de aceite e já foi percorrido pelo verificador de tela antes da entrega.
- **Não gostou do que viu:** o relatório traz o comando de reversão, ou você pede a correção em um novo `/fluxo`.
- **Contas de teste em produção:** uma para cada perfil de usuário, para você testar o fluxo de qualquer categoria e não só a sua. Quem cria é um comando do projeto, rodado pela implantação depois da migração: ele cria as que faltam e não mexe nas que já existem. As credenciais ficam guardadas em um arquivo fora do repositório, para reuso, e o relatório diz em cada passo com a conta de qual perfil entrar. Perfil novo ganha a conta na mesma entrega em que nasce.
- **Os agentes nunca tocam o banco de produção.** Cada cópia de trabalho sobe a aplicação em uma porta temporária, com banco próprio criado pelos dados de exemplo e com contas de teste.
- **Integrações externas** ficam em modo de teste nas cópias de trabalho: pagamento e envio de mensagem simulados ou em sandbox.

Cada roteiro percorrido com sucesso pode virar um teste automatizado de navegador, para proteger o fluxo de tela contra regressão sem gastar com agente.

## Orientação dos agentes

| O quê | Onde | Quando entra no contexto |
|---|---|---|
| Comandos, mapa do projeto, regras de "nunca faça" | `AGENTS.md`, abaixo de 200 linhas | Em toda sessão e todo subagente |
| Convenções de uma área do código | `.claude/rules/` | Quando o agente mexe em arquivo daquela área |
| Procedimento passo a passo | Skill em `.claude/skills/` | Quando acionada |
| Explicação do sistema | `docs/`, com ponteiro no `AGENTS.md` | Quando o agente abre |
| Configuração do fluxo e da entrega | `.cyberstack/projeto.md` | Durante o `/fluxo` |

- **Fonte única.** `CLAUDE.md` contém só `@AGENTS.md`. O revisor reprova qualquer conteúdo a mais.
- **Skills locais.** Depois das duas criadas na preparação, uma skill nova só nasce quando um agente errou o mesmo procedimento duas vezes. Se o procedimento cabe em um script, a skill apenas manda rodá-lo.
- **Documentação em dia.** A que fica junto do código é atualizada pelo implementador e cobrada pelo revisor. A compartilhada é atualizada pelo documentador, uma vez, depois da integração, para tarefas paralelas não conflitarem no mesmo arquivo.
- **Aprendizado.** Motivo de reprovação repetido em duas tarefas vira proposta de correção, nesta ordem de preferência: checagem automática, skill, linha no `AGENTS.md`.
- **Ninguém edita a orientação sozinho.** Fora do `/preparar`, `AGENTS.md`, `CLAUDE.md`, regras e skills só mudam com a sua aprovação, pela seção de propostas do relatório. A proposta traz o texto exato, e quem aplica a que você aprovou é o orquestrador, em um commit próprio, sem implementador nem revisor. Proposta de checagem automática aprovada vira tarefa comum. A outra exceção é a tarefa de pilha rápida: quando ela integra, o orquestrador troca o comando da pilha e o tempo dela no `AGENTS.md` e na skill de testes, sem esperar outra aprovação, porque a troca é a própria tarefa.

## O que continua com você

- Responder às perguntas da preparação.
- Instalar o serviço na máquina, uma vez, com sudo, quando não há sudo sem senha.
- Trocar para a pasta de produção um sistema que já roda de outra pasta.
- Decidir voltar uma versão. O relatório traz o comando.
- Restaurar o banco de uma cópia, que apaga o que foi gravado depois dela.
- Qualquer ação irreversível fora da entrega: exclusão de dados, envio a cliente.
- Segredos versionados que o diagnóstico encontrar. Trocar credencial é com você.
- Responder às perguntas de uma tarefa que travou duas vezes, ou que só anda com algo seu, e decidir os suspeitos de código morto e cada erro engolido.
- O teste de uso. O agente julga bem "funciona" e "está quebrado", e pior "está agradável".
- Aprovar ou recusar as propostas de melhoria.
- Escolher, quando quiser, quais sugestões guardadas viram tarefa.

## Primeiro uso em um projeto

- [ ] Stack instalada: `.claude/agents/` e `.claude/skills/` no projeto ou em `~/.claude/`.
- [ ] Permissões do Claude Code liberando os comandos de teste, lint e execução.
- [ ] Sessão aberta dentro do tmux, para não morrer com a conexão. O `/fluxo` confere e avisa.
- [ ] Sessão aberta em `opus` com esforço `high`, o modelo e o esforço do orquestrador.
- [ ] Ferramenta de navegador configurada, se for usar o verificador de tela.
- [ ] `/preparar`, respondendo às perguntas. Ele entrega os arquivos base e cria a pasta de produção.
- [ ] Serviço instalado e habilitado com os comandos do topo de `deploy/<serviço>.service`, se o `/preparar` não pôde.
- [ ] `/fluxo executar o plano em .cyberstack/preparacao/plano.md`, para a limpeza.
- [ ] Primeira feature pequena, de uma tarefa só, para calibrar os tetos de turnos.

## Instalar

Requisitos: Claude Code 2.1.271 ou mais novo, git, python3 e curl, e os programas `flock`, `setsid`, `timeout` e `ps`, que toda distribuição Linux traz. O tmux não é obrigatório, mas é dentro dele que uma execução longa deve rodar. A entrega automática usa systemd e, quando leva o trabalho à principal por pull request, o `gh`. O verificador de tela precisa de uma ferramenta de navegador na sessão.

```bash
git clone https://github.com/CAAD-LABS/CYBERSTACK.git
cd CYBERSTACK
./instalar.sh /caminho/do/projeto   # só nesse projeto
./instalar.sh --global              # em ~/.claude, para todos os projetos
```

O instalador copia os 23 arquivos para `.claude/agents/` e `.claude/skills/` do destino e confere cada um pelo SHA-256. Arquivo que já existe no destino e está diferente é mantido, a não ser com `--sobrescrever`. Ele não cria `AGENTS.md`, `CLAUDE.md` nem `.cyberstack/projeto.md`, que nascem no `/preparar`, e não faz commit.

Se você é um agente instalando a stack: use o `instalar.sh` em vez de copiar os arquivos à mão; se o usuário não disse, pergunte se a instalação é no projeto ou para todos os projetos; não crie os arquivos base, não faça commit e termine dizendo ao usuário para abrir uma sessão nova na raiz do projeto e rodar `/preparar`.

## O que tem neste repositório

| Caminho | O que é |
|---|---|
| [`.claude/agents/`](.claude/agents) | Os nove perfis de subagente: inspetor, planejador, implementador, testador, revisor, verificador de tela, segurança, documentador e ponte. |
| [`.claude/skills/preparar/`](.claude/skills/preparar) | O comando `/preparar` e os modelos dos arquivos base que ele cria no projeto, incluindo os scripts de implantação e de reversão. |
| [`.claude/skills/fluxo/`](.claude/skills/fluxo) | O comando `/fluxo`, que é o orquestrador, o `pilha.sh`, que roda a pilha de testes uma vez por código, o `sessao.sh`, que diz se a sessão sobrevive à queda da conexão, o `sem-pergunta.sh`, o gancho que nega na hora o pedido de confirmação, e o `sugestoes.sh`, que guarda e numera as sugestões. |
| [`instalar.sh`](instalar.sh) | Instala a stack em um projeto ou na pasta pessoal e confere os arquivos. |
| [`SHA256SUMS`](SHA256SUMS) | O SHA-256 de cada arquivo da stack. |
| [`testes/implantacao.sh`](testes/implantacao.sh) | Teste dos scripts de implantação e de reversão em um projeto de brinquedo. |
| [`testes/pilha.sh`](testes/pilha.sh) | Teste do script da pilha em um repositório de brinquedo. |
| [`testes/sem-pergunta.sh`](testes/sem-pergunta.sh) | Teste do gancho das confirmações, e de que todo perfil e os dois comandos o declaram. |
| [`testes/sessao.sh`](testes/sessao.sh) | Teste do script da sessão, com árvores de processos inventadas. |
| [`testes/sugestoes.sh`](testes/sugestoes.sh) | Teste do script da lista de sugestões, com relatórios de brinquedo. |
| [`LICENSE`](LICENSE) | A licença MIT. |

Os caminhos dentro de `.claude/` são os mesmos em que os arquivos ficam depois de instalados.

## Conferir e testar

```bash
./instalar.sh --conferir                       # os arquivos daqui batem com o SHA256SUMS?
./instalar.sh --conferir /caminho/do/projeto   # e os instalados naquele projeto?
testes/implantacao.sh                          # exercita implantar.sh e reverter.sh
testes/pilha.sh                                # exercita pilha.sh
testes/sem-pergunta.sh                         # exercita sem-pergunta.sh e confere os cabeçalhos
testes/sessao.sh                               # exercita sessao.sh
testes/sugestoes.sh                            # exercita sugestoes.sh
```

## Mudar a stack

Os arquivos de `.claude/` deste repositório são a fonte. Depois de mudar um deles:

1. rode `./instalar.sh --somas`, que regrava o `SHA256SUMS`;
2. rode os cinco testes de `testes/`, se mexeu nos scripts ou no cabeçalho de um perfil;
3. atualize este README, inclusive os fluxogramas, se o comportamento mudou.

Um projeto que já tem a stack instalada só recebe a mudança quando o `instalar.sh` roda de novo nele.

## Licença

[MIT](LICENSE). Pode usar, copiar, alterar e distribuir, mantendo o aviso de copyright.
