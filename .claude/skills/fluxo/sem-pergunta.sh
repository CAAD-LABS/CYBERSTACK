#!/usr/bin/env bash
# Gancho PermissionRequest do Claude Code: responde sozinho, com uma negação, ao pedido
# de confirmação que ficaria na tela esperando uma pessoa.
#
# Mesmo no modo sem permissões, o Claude Code para e pede confirmação em alguns casos.
# Os dois que apareceram em uso real são de `rm` com curinga: sozinho depois de um `cd`
# (`cd pasta && rm -rf *`) e debaixo de variável (`rm -f $D/*`). O pedido de um subagente
# em segundo plano aparece na sessão principal e não tem tempo limite: sem ninguém no
# terminal, a tarefa fica parada até alguém voltar.
#
# Com este gancho, quem chamou recebe a negação na hora, com o motivo, e refaz o
# comando de um jeito que não pede confirmação. O gancho não aprova nada: só responde
# "não" ao que o Claude Code já decidiu perguntar.
#
# Ele age quando a sessão está no modo sem permissões ou no automático, em que ninguém
# é esperado para responder. Nos modos em que o usuário aprova cada coisa à mão, não
# responde nada, e o pedido aparece para ele como sempre. Também não responde pela
# ferramenta de pergunta ao usuário: essa existe para falar com ele.
#
# Vai no cabeçalho de cada perfil e dos dois comandos, no evento PermissionRequest.
# Entrada: o JSON do gancho, pela entrada padrão.
# Saída:   o JSON de negação, ou nada. O código de saída é sempre 0.
set -u

python3 -c '
import json, sys

try:
    dados = json.load(sys.stdin)
except ValueError:
    sys.exit(0)
if not isinstance(dados, dict) or dados.get("hook_event_name") != "PermissionRequest":
    sys.exit(0)
if dados.get("permission_mode") not in ("bypassPermissions", "auto", "dontAsk"):
    sys.exit(0)

ferramenta = dados.get("tool_name") or "esta ferramenta"
# Ferramenta que existe para conversar com o usuário não é pedido de confirmação.
if ferramenta in ("AskUserQuestion", "ExitPlanMode"):
    sys.exit(0)
if ferramenta == "Bash":
    motivo = (
        "Negado na hora, e nenhuma parte do comando foi executada: ele faria o Claude Code "
        "parar e pedir confirmação a uma pessoa, e ninguém está no terminal para responder. "
        "Quase sempre o motivo é `rm` ou `rmdir` com curinga: sozinho depois de um `cd` "
        "(`cd pasta && rm -rf *`) ou debaixo de variável (`rm -f $D/*`). Refaça a remoção "
        "com o caminho escrito por extenso, absoluto e sem curinga. Para esvaziar uma pasta: "
        "`find <caminho por extenso> -mindepth 1 -delete`. Não repita o mesmo formato, que "
        "seria negado de novo. Se não houver outro jeito, siga sem essa parte e diga na sua "
        "saída o que ficou por fazer."
    )
else:
    motivo = (
        "Negado na hora, e nada foi feito: esta chamada de %s faria o Claude Code parar e "
        "pedir confirmação a uma pessoa, e ninguém está no terminal para responder. Faça de "
        "outro jeito, que não peça confirmação. Se não houver, siga sem essa parte e diga "
        "na sua saída o que ficou por fazer." % ferramenta
    )

print(json.dumps({
    "hookSpecificOutput": {
        "hookEventName": "PermissionRequest",
        "decision": {"behavior": "deny", "message": motivo},
    }
}, ensure_ascii=False))
' 2> /dev/null

exit 0
