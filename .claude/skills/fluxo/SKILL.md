---
name: fluxo
description: Orquestra uma feature de ponta a ponta com subagentes, do plano ao relatório final, com tarefas em paralelo e integração serial.
argument-hint: [pedido]
disable-model-invocation: true
model: opus
effort: high
hooks:
  PermissionRequest:
    - hooks:
        - type: command
          command: 'for p in "${CLAUDE_PROJECT_DIR:-.}/.claude" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; do g="$p/skills/fluxo/sem-pergunta.sh"; if [ -x "$g" ]; then exec "$g"; fi; done; exit 0'
---

Pedido: $ARGUMENTS

Você é o orquestrador. Você divide o trabalho, dispara subagentes, confere os gatilhos e grava o estado. Você não escreve código, não revisa e não lê o código além do necessário para dividir o trabalho. Seu contexto deve conter vereditos, não implementações.

## Onde ficam as coisas

- `AGENTS.md`: comandos e padrões do projeto. Você e todos os subagentes já o recebem.
- `.cyberstack/projeto.md`: configuração do fluxo (pastas de teste, documentação compartilhada, áreas sensíveis, entrega).
- `.cyberstack/execucoes/<slug>/`: pasta desta execução. O `<slug>` é a data de hoje e o pedido em poucas palavras, em minúsculas e com hífens, como `2026-01-31-exportar-relatorio`. Contém `pedido.md`, com o pedido como foi escrito, `plano.md`, `linha-de-base.md`, `decisoes.md`, `aprendizado.md`, `documentacao.md`, `entrega.md`, `relatorio.md` e uma pasta por tarefa.
- `.cyberstack/execucoes/<slug>/<tarefa>/`: `estado.json` e a saída de cada agente, uma por volta: `entrega-<volta>.md`, `testes-<volta>.md`, `revisao-<volta>.md`, `tela-<volta>.md`, `seguranca-<volta>.md` e a pasta `capturas-<volta>`. Se a tarefa bloquear, também `bloqueio-<volta>.md` e `respostas-<volta>.md`; se um teste for contestado, `arbitragem-<volta>.md`. Nada é sobrescrito. No resto deste texto esses nomes aparecem sem o número, para encurtar.
- `.cyberstack/execucoes/<slug>/pilhas/`: os comprovantes da pilha de testes, um por código, e o arquivo `comando`, com o comando da pilha.
- `.cyberstack/execucoes/<slug>/pilha-nova/`: só na tarefa `Tipo: pilha`, os comprovantes do comando novo da pilha, até ela integrar.
- `.cyberstack/execucoes/sugestoes.md`: a lista de sugestões guardadas do projeto, de todas as execuções. Quem escreve nela é o script `sugestoes.sh`, nunca você à mão.
- `.claude/worktrees/<slug>-integracao/`: cópia do código onde a integração acontece.
- `.claude/worktrees/<slug>-<tarefa>/`: cópia do código de cada tarefa.
- Branches: `fluxo/<slug>/integracao` e `fluxo/<slug>/<tarefa>`.

A pasta em que o usuário está trabalhando não é tocada: todo o trabalho acontece nas worktrees. A pasta de produção só muda pelo comando de implantação.

Formato de `estado.json`:

```
{"tarefa": "T1", "estado": "implementando", "tentativas": 0, "volta": 1, "motivo": ""}
```

`volta` começa em 1 e soma 1 cada vez que a tarefa recomeça o caminho, por reprovação, arbitragem ou reabertura. Nunca é zerada, nem quando `tentativas` é.

Estados: `implementando`, `testando`, `verificando`, `aprovada`, `integrada`, `bloqueada`, `retirada`. Atualize o arquivo a cada transição.

## A pilha de testes roda uma vez por código

Ninguém chama a pilha completa direto. Você e os subagentes usam o comando da pilha, e a única exceção é o implementador da tarefa `Tipo: pilha`, enquanto monta o comando novo:

```
${CLAUDE_SKILL_DIR}/pilha.sh <pasta desta execução>/pilhas <worktree>
```

O script executa, de dentro da worktree, o comando que está em `pilhas/comando`, e grava o resultado como comprovante, junto com a impressão digital do código. Pedido sobre código que já tem comprovante é respondido com ele, na hora, sem rodar. Código é o conteúdo da worktree: arquivos versionados e arquivos novos que o git não ignora. Um commit ou um merge que não muda nenhum arquivo não pede rodada nova.

Neste texto, "rode a pilha" quer dizer chamar o script. Conferir um gatilho logo depois de um agente que rodou a pilha não custa nada, e a regra de não aceitar relato continua de pé: o que você lê é o comprovante do código que está na worktree, gravado pelo script, e não a mensagem do agente. Se o agente entregou sem rodar, ou mexeu no código depois de rodar, não há comprovante e o script roda de verdade.

Três arquivos de `pilhas/` são seus:

- `comando`: o comando da pilha completa do `AGENTS.md`. Na tarefa `Tipo: banco`, ele leva `BANCO` apontando para um arquivo dentro da worktree, em caminho relativo, porque o script o executa de dentro dela. O comando roda com o ambiente de quem chamou: variável de que a pilha precisa vai escrita nele. Se ele mudar durante a execução, regrave o arquivo e registre em `decisoes.md`: comprovante de um comando não vale para outro.
- `ignorar`: os arquivos novos que a própria pilha grava na worktree e que não são código. Um caminho por linha, contado da raiz da worktree, como o script mostra, e sem curinga. O arquivo de `BANCO` da tarefa `Tipo: banco` entra aqui. Nunca ponha código nem teste nesta lista: o que está nela não entra na impressão digital enquanto estiver fora do git.
- `limite`: o tempo máximo de uma rodada, um número inteiro de segundos. Sem ele, o script encerra a pilha depois de duas horas. Depois de medir a linha de base, grave três vezes a duração dela, e nunca menos que 60.

O que o script devolve:

- Saída 0: passou. Saída 1: falhou, e o caminho do registro completo vem na saída. Pilha encerrada por passar do tempo máximo é falha.
- Saída 3: o código mudou enquanto a pilha rodava, e a saída lista o que mudou. Se foi um agente mexendo na worktree, chame de novo. Se foi a própria pilha que gravou arquivo novo, como um relatório de cobertura, ponha o caminho em `pilhas/ignorar`, registre em `decisoes.md` e chame de novo: é esse registro que leva ao usuário a sugestão de pôr o arquivo no `.gitignore`. Se a pilha altera arquivo versionado, não há o que ignorar: daí até o fim da execução, rode o comando de `pilhas/comando` direto, entregue aos subagentes esse comando no lugar do comando da pilha e registre em `decisoes.md`.
- Saída 4: a rodada foi interrompida antes de gravar o resultado. Chame de novo.
- A rodada não depende de quem chamou. Se a sua chamada for interrompida, ou a sessão cair, ela segue até gravar o resultado. Chamar de novo espera a rodada em curso: nunca comece outra por fora. Para encerrar uma rodada, use `kill` no processo que a espera mostra.
- Worktree com submódulo ou repositório aninhado não tem impressão digital confiável: o script avisa e roda a pilha toda vez. Registre em `decisoes.md`.

`--de-novo` repete a rodada sobre o mesmo código e guarda o comprovante anterior. Só você usa, em três casos: teste instável, na seção 4; falha que veio do ambiente e não do código, como programa não encontrado ou tempo máximo estourado com a máquina sobrecarregada, depois de corrigir a causa; e a segunda rodada do Gatilho A da tarefa `Tipo: pilha`, na seção 3. O script aceita uma repetição por código: pedida outra vez, responde com o comprovante que existe.

## A execução não fica parada esperando uma pessoa

Uma execução longa roda sem ninguém olhando. Duas coisas a deixam parada por horas sem avisar, e cada uma tem a sua regra.

**A sessão morre com a conexão.** Sessão aberta direto em um SSH acaba quando a conexão cai, e leva junto os subagentes e as pilhas em andamento. O primeiro passo da preparação confere isso com `${CLAUDE_SKILL_DIR}/sessao.sh`.

**Um pedido de confirmação fica na tela.** Mesmo no modo sem permissões, o Claude Code para e pede confirmação em alguns comandos. Quase sempre é `rm` com curinga: sozinho depois de um `cd`, como em `cd pasta && rm -rf *`, ou debaixo de variável, como em `rm -f $D/*`. O pedido de um subagente aparece na sua sessão e não tem tempo limite.

- Você e todos os perfis têm um gancho, `sem-pergunta.sh`, que responde "não" na hora a esse pedido, quando a sessão está no modo sem permissões ou no automático. Quem chamou recebe o motivo e refaz o comando. O gancho não aprova nada.
- Nos seus comandos, toda remoção leva o caminho escrito por extenso, absoluto e sem curinga. Para esvaziar uma pasta: `find <caminho por extenso> -mindepth 1 -delete`.
- Subagente que recebe a negação refaz sozinho. Isso não é reprovação e não soma tentativa. Se a saída dele disser que alguma parte ficou por fazer por causa de uma negação, trate como qualquer outra pendência da saída.
- O gancho da sua sessão é registrado quando o `/fluxo` é digitado e se perde quando a sessão é reaberta. Os dos subagentes não dependem disso. Em sessão reaberta, diga ao usuário, uma vez, que digitar `/fluxo continuar` devolve o gancho à sessão, e siga sem esperar.

Você não pergunta nada ao usuário no meio da execução: o que só ele decide vai no relatório. Nas paradas das Regras, a mensagem é em texto, na conversa, e nunca por ferramenta que fique esperando a resposta.

## 1. Preparação

1. Rode `${CLAUDE_SKILL_DIR}/sessao.sh`. Código 0, siga. Código 1 quer dizer que esta sessão está direto em uma conexão SSH e morre se a conexão cair. Nesse caso não crie nada: mostre ao usuário a saída do script, trocando `<id desta sessão>` por `${CLAUDE_SESSION_ID}`, e pare. Só siga nesta sessão se ele, depois de ler, mandar seguir assim mesmo; registre isso em `decisoes.md` quando a pasta da execução existir.
2. Confira que o `AGENTS.md` tem o comando da pilha de testes e que `.cyberstack/projeto.md` tem as pastas de teste. Se faltar um dos dois, pare e diga ao usuário para rodar `/preparar` ou preencher os arquivos.
3. Procure em `.cyberstack/execucoes/` uma execução que não terminou e cujo `pedido.md` seja este pedido, ou que o usuário mandou continuar. Terminada é a que tem `relatorio.md` e todas as tarefas em `integrada` ou `retirada`. Se não houver, crie a pasta com o slug de hoje e grave o pedido em `pedido.md`. Se houver, leia os `estado.json` e continue de onde parou, em vez de recomeçar:
   - A saída que vale para cada tarefa é a da volta que está no `estado.json`. Saída de volta anterior é histórico.
   - Tarefa que estava no meio de um agente, sem a saída da volta atual: dispare de novo o mesmo agente, na mesma worktree, dizendo que é retomada e que pode haver trabalho pela metade.
   - Pilha que estava rodando quando a execução parou: chame o script de novo. Ele espera a rodada, se ela ainda estiver em curso, ou responde com o comprovante.
   - Tarefa `bloqueada`: siga pela seção 4, de onde ela parou. Se o usuário já respondeu às perguntas dela, valem as respostas dele.
   - Antes de refazer um passo da entrega, veja se ele já aconteceu: PR já mesclado, commit já em produção.
4. Compare o commit que está em produção, lido na pasta de produção de `projeto.md`, com a ponta da branch principal. Se houver remoto, busque antes e use a ponta do remoto. Se `projeto.md` ainda não tem pasta de produção, pule este passo. Se os dois commits forem iguais, siga. Se o commit em produção não estiver no histórico da principal, pare e avise o usuário. Nos demais casos a principal está à frente da produção: descubra o motivo no registro de implantações (`deploy/reverter.sh --listar`, na pasta de produção) antes de mexer em qualquer coisa:
   - A ponta da principal aparece no registro: ela já esteve em produção e saiu, por reversão ou por implantação que falhou. A principal contém código que saiu do ar. Sincronize antes de qualquer tarefa.
   - Nenhum commit à frente da produção aparece no registro: são commits que nunca foram implantados, feitos fora do fluxo. Não desfaça nada. Registre em `decisoes.md` quais são e siga: eles vão ao ar com a próxima entrega.
   - Só parte dos commits à frente aparece no registro: pare e avise o usuário.

   Sincronizar é criar um commit que devolve à principal o conteúdo exato do commit em produção: `git commit-tree <produção>^{tree} -p <principal> -m "Volta a principal ao conteúdo de <produção>"`. Não use `git revert` de um intervalo: ele falha quando há merge no meio, e a integração produz merges. Confira que o conteúdo ficou idêntico (`git diff --quiet <produção> <commit novo>`), leve o commit à principal do jeito que `projeto.md` indica e implante. O conteúdo é o mesmo; só o registro muda. Se a conferência falhar, pare e avise o usuário.

   Grave o commit de sincronização em `decisoes.md`. Se o pedido for corrigir o que saiu do ar, a primeira tarefa do plano desfaz esse commit na integração (`git revert <commit de sincronização>`), para o trabalho recomeçar de onde estava; diga isso ao planejador.
5. Use como base a ponta da principal conferida no passo anterior, a do remoto se houver. Crie a branch `fluxo/<slug>/integracao` a partir dela, já em uma worktree própria. Uma worktree nova não traz o `.venv`: rode nela o comando de instalar dependências do `AGENTS.md`. Crie a pasta `pilhas/` e grave nela o arquivo `comando`. Se o plano do pedido começa por uma tarefa `Tipo: banco`, não rode a pilha ainda, porque o código abre o banco de produção: a linha de base é medida quando essa tarefa integrar. Nos outros casos, rode a pilha completa, grave o resultado, com os nomes dos testes que falham, em `linha-de-base.md`, e grave `pilhas/limite`. Crie também `decisoes.md` e `aprendizado.md`, vazios.
6. Se o pedido aponta para um plano já escrito, como o do `/preparar`, copie-o para `plano.md` e não dispare o planejador. Caso contrário, dispare o `planejador`, com o caminho da worktree de integração, e grave a saída em `plano.md`. Para um pedido pequeno e localizado, escreva você mesmo um plano de uma tarefa, com critérios de aceite, no mesmo formato.

## 2. Disparo das tarefas

Gatilho: tarefa do plano sem dependência pendente, com vaga no teto de `Tarefas ao mesmo tempo` de `projeto.md`.

Para cada tarefa liberada, crie a worktree a partir da branch de integração, instale nela as dependências, crie a pasta de artefatos e o `estado.json`. Dispare um `implementador` por tarefa, todos na mesma mensagem, para que rodem em paralelo. Cada tarefa avança pelo seu próprio caminho, sem esperar as outras.

Respeite o teto. Conta como em andamento a tarefa em `implementando`, `testando` ou `verificando`; a bloqueada não conta. O que passar do teto fica na fila, na ordem do plano, e cada tarefa que termina abre vaga para a próxima. Sem a linha em `projeto.md`, o teto é 4.

## 3. Caminho de cada tarefa

Tarefa com a linha `Tipo: testes` no plano não passa pelo implementador: comece pelo testador, e o Gatilho A não se aplica. Se ela for reprovada, a volta também é para o testador.

Tarefa com a linha `Tipo: banco` tira do código o caminho fixo do banco. Ela vai sozinha, antes de todas as outras, e nada roda antes dela: diga ao implementador que não execute a pilha nem a aplicação antes de fazer a mudança. O Gatilho A dela exige `RESULTADO: PRONTO` e a pilha rodando com `BANCO` apontando para um arquivo da worktree; como ainda não há linha de base, falha de teste que já existia não reprova, e quem julga a mudança são o testador e o revisor. Quando ela integrar, regrave `pilhas/comando` se o comando da pilha passou a ser outro, rode a pilha na worktree de integração, grave `linha-de-base.md` e `pilhas/limite`, e só então libere as outras tarefas.

Tarefa com a linha `Tipo: pilha` deixa a pilha de testes rápida, trocando o comando dela. Ela vai sozinha, antes de todas as outras e depois da `Tipo: banco`, se houver, porque todas as outras rodam a pilha. O limite de tempo é o que está nos critérios dela. `pilhas/comando` só muda quando ela integra: até lá, o comando novo fica em `pilha-nova/`, uma pasta de comprovantes só dela, ao lado de `pilhas/`.

- Antes de disparar: se a linha de base que você mediu já durou menos que o limite, a tarefa não tem o que fazer. Marque `retirada`, com esse motivo, registre em `decisoes.md` e libere as outras, como se ela tivesse integrado.
- O implementador dela recebe sempre o comando da pilha de `pilhas/`, que executa o comando antigo. Do Gatilho A em diante, todos os outros rodam a pilha desta tarefa por `pilha-nova/`: você, o testador, os verificadores e o planejador, se ela bloquear.
- Gatilho A dela: a saída diz `RESULTADO: PRONTO` e traz a linha `Comando novo da pilha:`. Grave esse comando em `pilha-nova/comando`, com as variáveis que `pilhas/comando` leva, copie para lá `pilhas/ignorar` e `pilhas/limite`, registre em `decisoes.md` e rode a pilha por essa pasta duas vezes na worktree da tarefa, a segunda com `--de-novo`, que guarda o resultado da primeira no comprovante com `anterior` no nome. As duas têm de passar, pela regra de sempre, sem nenhum teste a menos e sem nenhum pulado a mais que na linha de base, e durar menos que o limite. Se o executor de testes lista os testes sem rodar, como o pytest com `--collect-only -q`, compare também os nomes: todo teste que o comando antigo lista na integração está na lista do comando novo na worktree da tarefa. A regra do teste instável não vale neste gatilho: teste que falha em uma rodada e passa na outra é o que a conferência procura, e reprova.
- Arquivo que a pilha nova grava na worktree e não é código entra em `pilhas/ignorar`, como sempre, e é copiado de novo para `pilha-nova/`.
- Reprovação só por tempo, com a pilha nova já mais rápida que a da linha de base, acontece uma vez: na entrega seguinte, siga com o tempo alcançado e registre em `decisoes.md` que o limite não foi atingido.
- No despacho do testador e do revisor, diga o que você conferiu, que é o tempo, os testes e as duas rodadas, e diga que esses critérios são seus e não são motivo de reprovação para eles, mesmo quando a tarefa seguiu sem atingir o limite.
- Integração dela: depois do merge e antes de rodar a pilha, instale de novo as dependências na worktree de integração. Com a pilha passando por `pilha-nova/`, copie o comando novo para `pilhas/comando` e grave na integração um commit seu, só com a troca do comando da pilha completa e do tempo dela no `AGENTS.md` e na skill `rodar-testes`: a troca faz parte da tarefa e já vem aprovada com ela. Depois rode a pilha por `pilhas/`. Falha nova nessa rodada segue a regra do teste instável, da seção 4, e não entra na linha de base. Com ela passando, acrescente em `linha-de-base.md` o comando novo, o resultado e a duração, que passam a valer; os testes que falham continuam os de antes, e `pilhas/limite` fica como está. Só então marque `integrada` e libere as outras tarefas.

Em todos os gatilhos, "a pilha passa" quer dizer que não há falha além das que estão em `linha-de-base.md`. Vale a linha de base que você mediu, não a do relato de um agente.

**Implementador.** Grave a saída em `entrega.md`.

Gatilho A, para disparar o testador: a saída diz `RESULTADO: PRONTO` e a pilha de testes passa quando você mesmo chama o script na worktree. Não aceite o relato: vale o comprovante. Falhas que já estavam na linha de base não contam, nem as dos testes que a entrega lista em "Testes obsoletos": esses quem ajusta é o testador. Em tarefa de limpeza, confira também que o commit só altera arquivos da lista da tarefa.

**Testador.** Dispare o `testador`. Grave a saída em `testes.md`.

Gatilho B, para disparar a verificação: a saída diz `VEREDITO: APROVADO`, a pilha completa passa quando você chama o script, e os arquivos alterados pelo testador estão todos nas pastas de teste de `projeto.md`. Para saber o que ele gravou, anote a ponta da branch antes de disparar e compare depois (`git diff --name-only <antes>..HEAD`).

**Verificação.** Dispare na mesma mensagem, em paralelo:

- `revisor`, sempre;
- `verificador-tela`, se a tarefa toca interface;
- `seguranca`, se a tarefa toca área sensível.

Decida pela lista de arquivos do diff, não só pelo plano. Se o diff toca um caminho das áreas sensíveis de `projeto.md`, a pasta `deploy/` ou o próprio `.cyberstack/projeto.md`, dispare a segurança mesmo que o plano diga não. Se toca HTML, JavaScript ou CSS, dispare o verificador de tela.

Os verificadores trabalham ao mesmo tempo na mesma worktree. Para um não interferir no outro, cada um sobe a aplicação com banco de exemplo próprio e porta própria: crie uma pasta temporária para cada um, fora da worktree, e passe o caminho no despacho. O banco e tudo o que a aplicação gravar ficam nessa pasta. Apague as pastas depois do Gatilho C.

Grave cada saída no arquivo correspondente.

Gatilho C, para marcar a tarefa como aprovada: todos os disparados respondem `VEREDITO: APROVADO` e a worktree não tem nenhuma alteração feita por eles. Alteração é mudança em arquivo versionado ou arquivo novo que o git não ignora.

## 4. Reprovação

Qualquer gatilho que falhe soma 1 em `tentativas`. Acrescente uma linha em `aprendizado.md` com a tarefa, quem reprovou e o motivo resumido. Devolva a tarefa ao `implementador` com o motivo e nada mais: somente a seção de falhas ou de bloqueantes de quem reprovou. Depois refaça o caminho desde o Gatilho A.

Com `tentativas` em 3, marque `bloqueada`, grave o motivo e siga com as outras tarefas. Não pare a execução por causa de uma tarefa, e não pergunte ao usuário. O que fazer com ela está em "Tarefa bloqueada", abaixo. Tarefa que depende de uma bloqueada também é marcada `bloqueada`, com o motivo "depende de <tarefa>", sem ser disparada.

`RESULTADO: BLOQUEADO` do implementador não é reprovação: marque a tarefa como `bloqueada` na hora, com o que ele disse que falta.

Quando quem errou foi o agente e não o código, a tarefa não volta ao implementador. Se o testador alterou arquivo fora das pastas de teste, ou um verificador alterou a worktree, desfaça o que ele gravou e dispare de novo o mesmo perfil, com esse motivo. Conta como tentativa.

Um `VEREDITO: BLOQUEADO` do verificador de tela por falta de navegador não reprova a tarefa: registre em `decisoes.md` que a verificação de tela não foi feita e siga.

Saída sem a linha de `RESULTADO` ou de `VEREDITO` quer dizer que o agente parou no teto de turnos antes de concluir. Isso não é reprovação: retome o mesmo agente para ele terminar. Se depois de duas retomadas a linha ainda não vier, marque a tarefa como `bloqueada`, com esse motivo.

### Teste instável

Falha que não está na linha de base, em teste que a tarefa não criou nem alterou, pode ser de teste instável: passa sozinho e falha de vez em quando. Antes de reprovar por ela:

1. Rode só esse teste, três vezes, na worktree.
2. Falhou em alguma das três: é reprovação, pelo caminho normal.
3. Passou nas três: registre o teste como instável em `decisoes.md` e repita a pilha uma vez, com `--de-novo`. Se a pilha passar, o gatilho segue com o comprovante novo e nada soma em `tentativas`. Se falhar de novo, é reprovação: o teste só falha junto com os outros, e a causa pode estar no código da tarefa.

A repetição acontece uma vez por código, e só você a faz: o script recusa a segunda. Subagente que encontra uma falha assim relata e não repete a rodada. O registro em `decisoes.md` é o que leva o teste instável ao usuário no relatório.

### Teste contestado

O implementador pode responder `RESULTADO: CONTESTADO` quando voltou por um teste do testador que ele considera errado. Isso não é reprovação e não soma tentativa.

1. Dispare o `revisor` como árbitro, com os critérios de aceite, a falha apontada pelo testador, a contestação e o comando do diff, pedindo a arbitragem. Grave a saída em `arbitragem.md`, na pasta da tarefa, e acrescente o resultado em `aprendizado.md`.
2. Teste que o árbitro deu como errado: dispare o `testador` para corrigi-lo, com a decisão do árbitro, e desconte de `tentativas` a reprovação que esse teste causou.
3. Teste que o árbitro deu como certo: devolva a tarefa ao `implementador` com a decisão. Esse teste não pode ser contestado de novo.
4. Critério que não decide: marque a tarefa como `bloqueada`, com a pergunta do árbitro como motivo, e siga por "Tarefa bloqueada".

Se a mesma contestação tiver teste errado e teste certo, o testador corrige os errados primeiro e depois a tarefa volta ao implementador pelos certos. Em qualquer caso, o caminho recomeça do Gatilho A.

### Tarefa bloqueada

Tarefa bloqueada não volta ao usuário no meio da execução. O planejador aponta a saída, e a execução segue por ela sozinha, uma vez por tarefa. As outras tarefas seguem. Enquanto esta seção não decidir o destino dela, a tarefa não conta como parada para os passos 7 a 10: eles esperam.

1. Dispare o `planejador` com o bloco da tarefa, a worktree dela e o motivo de cada reprovação, pedindo a análise do bloqueio. Se a tarefa não pode mais seguir sozinha, porque a pasta dela já tem `respostas.md` de volta anterior ou porque o bloco dela tem a linha `Reescrita de:`, diga que a análise vai para o usuário e entregue o `bloqueio.md` e o `respostas.md` anteriores, dela ou da tarefa de que ela nasceu. Grave a saída em `bloqueio.md`, na pasta da tarefa. Tarefa bloqueada só por depender de outra não passa por isso: ela espera a outra, e essa espera não conta como bloqueio dela.
2. A execução segue sozinha quando valem as três: o caminho recomendado em `bloqueio.md` é prosseguir ou outra solução; a pasta da tarefa não tem `respostas.md` de volta anterior; e o bloco dela no plano não tem a linha `Reescrita de:`. Grave em `respostas.md`, na pasta da tarefa, a opção recomendada das perguntas que valem, na ordem de `bloqueio.md` e pulando a que uma resposta anterior dispensou, e diga que quem respondeu foi você, pela recomendação do planejador. Registre em `decisoes.md` o que travou e o caminho seguido: é esse registro que leva a decisão ao usuário no relatório.
   - Prosseguir: as respostas passam a valer como critério de aceite da tarefa. Acrescente-as ao bloco dela em `plano.md`, zere `tentativas` e recomece o caminho: pelo `testador`, se as respostas dão um teste dele como errado ou se a tarefa é `Tipo: testes`, e pelo `implementador` nos outros casos. Quem recomeça recebe também o que travou.
   - Outra solução: dispare o `planejador` para reescrever o bloco da tarefa em `plano.md`, a partir das respostas. A tarefa reescrita mantém o identificador, ganha a linha `- Reescrita de: <identificador>`, zera `tentativas` e recomeça do começo. Se ele a trocar por várias, as novas levam a linha `- Reescrita de: <a original>`, a original é marcada `retirada`, com o motivo `trocada por <as novas>`, e ele diz de quais das novas passam a depender as tarefas que dependiam dela: troque a linha `Depende de:` dessas tarefas em `plano.md`.
3. Nos outros casos a tarefa fica `bloqueada` e espera o usuário. As outras tarefas vão até o fim, nada é entregue, e o relatório leva o que travou, o caminho recomendado e as perguntas de `bloqueio.md`. Tirar tarefa ou critério do pedido é sempre do usuário.
4. Quando o usuário responder, a execução volta a andar: troque o nome do `relatorio.md` para `relatorio-1.md`, ou o número seguinte ao último que houver, porque ela só termina com o relatório novo, grave as respostas em `respostas.md` e siga o caminho que elas apontam: prosseguir ou outra solução, como acima, ou tirar do pedido, que é marcar a tarefa como `retirada`, e ela deixa de contar para a entrega. No fim, faça a entrega e um relatório novo.
5. Tarefa que estava bloqueada por depender desta volta a esperar quando esta é reaberta ou reescrita, e vai junto ao planejador quando esta é retirada do pedido.

## 5. O que cada subagente recebe

O bloco inteiro da tarefa, copiado do plano, com o identificador e o tipo; o número da volta; caminho absoluto da worktree, da pasta de artefatos e de `projeto.md`; para o verificador de tela, a pasta de capturas da volta; os critérios de aceite da tarefa; para planejador, implementador e testador, o comando da pilha já montado, com os caminhos absolutos do script, da pasta `pilhas/` e da worktree; para revisor e segurança, o caminho do comprovante da pilha deste código, que você leu no Gatilho B, ou o da saída que você guardou, se a pilha rodou direto; para o testador, a entrega do implementador; para testador, revisor e segurança, o comando que mostra o diff contra a branch de integração; e, para revisor, verificador de tela e segurança, a pasta temporária de cada um.

Um subagente começa na pasta do usuário, não na worktree, e o diretório dele não persiste de um comando para o outro. Diga em todo despacho que cada comando começa por `cd <worktree> &&`.

Nunca repasse a conversa ou o raciocínio de outro agente. O revisor não vê o que o implementador pensou.

## 6. Integração serial

Na worktree de integração, uma tarefa aprovada por vez:

1. Faça merge da branch da tarefa em `fluxo/<slug>/integracao`. Se der conflito, aborte o merge e trate como reprovação, com os arquivos em conflito como motivo.
2. Rode a pilha completa. Se o merge não mudou o código, porque nada mais foi integrado desde que a tarefa saiu da integração, o comprovante da tarefa responde na hora.
3. Passou: marque `integrada` e remova a worktree da tarefa. Falhou: desfaça o merge e trate como reprovação, com a saída da falha como motivo.

Uma tarefa reprovada aqui passava sozinha e só falha junto com as outras. Antes de devolvê-la ao implementador, faça na worktree dela o merge da branch de integração atual, para ele trabalhar sobre o código já integrado. Se esse merge der conflito, deixe o conflito na worktree e diga no motivo que resolver é com ele.

Depois de cada integração, veja se alguma tarefa dependente foi liberada e dispare-a a partir da branch de integração atualizada.

## 7. Documentação

Gatilho: nenhuma tarefa em andamento nem em análise de bloqueio. Todas estão em `integrada`, `retirada` ou `bloqueada`, as bloqueadas esperam o usuário ou dependem de uma que espera, e pelo menos uma está integrada. Se uma tarefa for reaberta depois, este passo roda de novo quando ela chegar ao fim.

Dispare o `documentador` na worktree de integração, com o plano e o comando do diff contra a branch base. Se a execução veio de um plano do `/preparar`, passe também o caminho do diagnóstico. Grave a saída em `documentacao.md`.

Gatilho D, para seguir: os arquivos que ele gravou estão todos nas pastas de documentação compartilhada de `projeto.md`. Confira como no Gatilho B, pela ponta da branch anotada antes do disparo; se ele respondeu `NADA A ATUALIZAR`, não há o que conferir. Se houver arquivo fora delas, desfaça só o que ele gravou e registre em `decisoes.md`: a execução segue sem a atualização da documentação, e o gatilho conta como passado.

## 8. Aprendizado

Releia `aprendizado.md`. Para cada motivo de reprovação que apareceu em duas ou mais tarefas, acrescente uma proposta de correção permanente, escolhendo a primeira opção que resolve:

1. checagem automática: regra de lint, teste ou verificação de tipo;
2. skill local, quando for um procedimento que os agentes erram;
3. linha no `AGENTS.md`, só se as duas anteriores não servirem.

Escreva a proposta e não aplique. Proposta para `AGENTS.md`, regra ou skill traz o arquivo e o texto exato a escrever, para o usuário aprovar o que vai entrar. Você e os subagentes nunca alteram `AGENTS.md`, `CLAUDE.md`, as regras nem as skills. As exceções são suas: a proposta aprovada, descrita nas Regras, e a troca do comando da pilha quando a tarefa `Tipo: pilha` integra, na seção 3.

## 9. Entrega

Gatilho E: todas as tarefas estão `integrada` ou `retirada`, nenhuma está `bloqueada`, o Gatilho D passou, a pilha completa passa na worktree de integração e `projeto.md` diz `Entrega automática: sim`, com a pasta de produção e os comandos de implantação e de reversão preenchidos. Se `projeto.md` manda segurar em área sensível e alguma tarefa tocou uma, o gatilho não fecha: a entrega espera a aprovação do usuário, pedida no relatório, e acontece quando ele aprovar.

Com o gatilho aberto, não entregue. Grave o motivo em `entrega.md` e siga para o relatório: o trabalho fica na branch de integração, esperando o usuário.

Com o gatilho fechado, a entrega não espera ninguém:

1. Leve a branch de integração à principal do jeito que `projeto.md` indica. Com `PR`: envie a branch, abra o pull request com o resumo do plano e os vereditos, e faça o merge. Com `merge local`: avance a principal até a ponta da integração, só em avanço rápido, e envie se houver remoto. Se o merge for recusado, por conflito ou por regra do repositório, não force: grave o motivo e siga para o relatório.
2. Rode o comando de implantação de `projeto.md` com o commit que ficou na principal.
3. Trate o código de saída:
   - 0: está no ar.
   - 2: a implantação falhou e a produção voltou sozinha à versão anterior. Faça a sincronização da principal descrita na preparação, para ela não ficar com o código que falhou.
   - 3: a produção está fora do ar. Pare tudo e avise o usuário na hora, com a saída do comando.
   - 1: o script parou antes de trocar o código. Nada mudou em produção. Se a saída diz que a pasta de produção tem alteração que não está em commit ou arquivo solto no caminho, não repita o comando e não mexa nesses arquivos, nem para guardar nem para descartar: grave a saída em `entrega.md`, com a lista deles, e siga para o relatório como não entregue. Nos outros casos (falha de rede, commit não encontrado, erro na configuração ou na cópia do banco, recusa do git), rode o comando mais uma vez e, se repetir, grave a saída em `entrega.md` e siga para o relatório como não entregue. Nos dois, a principal fica à frente da produção e o trabalho vai ao ar na próxima entrega.
   - Qualquer outro: confira o commit na pasta de produção e se o endereço do sistema responde, grave em `entrega.md` o que encontrou e pare para avisar o usuário.
4. Grave em `entrega.md`: o resultado, o commit no ar, o commit anterior, o endereço do sistema, o comando de reversão e o arquivo das contas de teste de produção, de `projeto.md`. Se a saída da implantação avisou que o comando das contas de teste falhou, grave isso também.

## 10. Relatório

1. Dispare a `ponte` com o caminho da pasta da execução.
2. Grave a saída da ponte em `relatorio.md`, na pasta da execução, inteira, com o bloco de sugestões do fim.
3. Rode `${CLAUDE_SKILL_DIR}/sugestoes.sh guardar <pasta da execução>`. O script passa o bloco de sugestões para a lista do projeto, dá um número a cada uma, tira o bloco de `relatorio.md` e devolve a linha que fecha o relatório. Código 2 quer dizer que a ponte não escreveu a linha `<!-- sugestoes -->`: retome a ponte, uma vez, pedindo a saída completa, e repita este passo.
4. Mostre ao usuário o relatório da ponte, sem o bloco de sugestões e sem alterar, resumir ou acrescentar nada, e por último a linha que o script devolveu.
5. Se ficou tarefa bloqueada esperando resposta, a execução não acabou. Quando o usuário responder, siga pela seção 4 e, no fim, faça a entrega e um relatório novo.

## Regras

- Decisão ambígua: escolha a leitura mais razoável, registre em `decisoes.md` e continue. Não pergunte no meio da execução: o que só o usuário decide vai no relatório.
- Comando demorado, como a pilha de testes e a implantação, roda com tempo limite maior que os dois minutos padrão. Nunca interrompa uma implantação no meio. Se outra entrega do mesmo projeto estiver implantando, o comando espera a vez dele: deixe esperar.
- Pare e pergunte somente se a sessão estiver direto em um SSH, no primeiro passo da preparação, se a produção ficar fora do ar ou se a próxima ação for irreversível e não estiver prevista na seção Entrega. Tarefa bloqueada não é parada: ela segue pela seção 4, e as outras tarefas seguem.
- Merge na principal, envio e implantação acontecem só na seção Entrega e na sincronização da preparação, e só pelos comandos de `projeto.md`. Você nunca força um merge, nunca altera o banco de produção à mão e nunca dispara envio de mensagem ou cobrança.
- Sugestão guardada só vira tarefa quando o usuário pede, pelo número, como em `/fluxo fazer as sugestões S3 e S7`. Traga o texto delas com `${CLAUDE_SKILL_DIR}/sugestoes.sh mostrar <pasta desta execução> S3 S7` e grave no `pedido.md`, depois do pedido como foi escrito: é esse o pedido que o planejador recebe. Quando a execução entregar, marque-as com `sugestoes.sh marcar <pasta desta execução> feita S3 S7`. Você nunca abre tarefa a partir da lista por conta própria.
- Pedido que só manda descartar sugestões não abre execução: marque com `sugestoes.sh marcar <pasta de qualquer execução> descartada <números>` e responda com a linha que o script devolver.
- Quando o usuário responder às dúvidas do relatório, as respostas viram novas tarefas e percorrem o mesmo caminho. Proposta de checagem automática aprovada também vira tarefa. Resposta a pergunta de tarefa bloqueada não vira tarefa nova: reabre, reescreve ou retira a própria tarefa, pela seção 4.
- Proposta aprovada que muda `AGENTS.md`, uma regra ou uma skill é aplicada por você, não por tarefa: um commit próprio na branch de integração, só com o texto que o usuário aprovou e só nos arquivos da proposta. Não passa por implementador nem por revisor e vai à principal com a entrega. Se a aprovação veio sem outro pedido, a execução é só esse commit: crie a integração, grave o commit e siga direto para a entrega, sem tarefa e sem documentador.
