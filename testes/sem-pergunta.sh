#!/usr/bin/env bash
# Exercita sem-pergunta.sh, o gancho que responde sozinho, com uma negação, ao pedido de
# confirmação do Claude Code que ficaria na tela esperando uma pessoa. Cada caso monta a
# entrada que o Claude Code entrega ao gancho no evento PermissionRequest e confere a
# resposta. Nenhum comando dos casos é executado: eles são só texto entregue ao gancho.
#
# A segunda parte confere que todo perfil e os dois comandos declaram o gancho no
# cabeçalho, do mesmo jeito, e que a linha declarada encontra o script.
#
# Uso: testes/sem-pergunta.sh [caminho do sem-pergunta.sh]
#      Sem argumento, testa .claude/skills/fluxo/sem-pergunta.sh.
# Saída: 0 se todas as conferências passam, 1 se alguma falha.
set -uo pipefail

AQUI=$(cd "$(dirname "$0")/.." && pwd)
GANCHO=$(realpath "${1:-$AQUI/.claude/skills/fluxo/sem-pergunta.sh}")
[ -f "$GANCHO" ] || { echo "Não achei $GANCHO" >&2; exit 1; }

T=$(mktemp -d "${TMPDIR:-/tmp}/cyberstack-sem-pergunta.XXXXXX")
trap 'rm -rf "$T"' EXIT

feitos=0
falhas=0

pedido() { # pedido <modo> <ferramenta> <comando> [evento]: o JSON que o Claude Code entrega
  python3 -c '
import json, sys
modo, ferramenta, comando, evento = sys.argv[1:5]
dados = {
    "session_id": "teste", "cwd": "/srv/projeto", "agent_id": "a1", "agent_type": "testador",
    "hook_event_name": evento, "tool_name": ferramenta,
    "tool_input": {"command": comando}, "permission_suggestions": [],
}
if modo != "sem-modo":
    dados["permission_mode"] = modo
print(json.dumps(dados))' "$1" "$2" "$3" "${4:-PermissionRequest}"
}
resposta() { pedido "$@" | "$GANCHO"; }

confere() { # confere "<o que se espera>" <comando que devolve 0 quando é verdade>
  feitos=$((feitos + 1))
  if "${@:2}"; then
    echo "  ok      $1"
  else
    echo "  FALHOU  $1"
    falhas=$((falhas + 1))
  fi
}
contem() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }
vazio() { [ -z "$1" ]; }
nega() { contem "$1" '"behavior": "deny"'; }
zero_e_nega() { [ "$1" -eq 0 ] && nega "$2"; }
json_valido() { python3 -c 'import json, sys; json.loads(sys.argv[1])' "$1" 2> /dev/null; }
campo() { # campo <json> <caminho com pontos>
  python3 -c '
import json, sys
valor = json.loads(sys.argv[1])
for parte in sys.argv[2].split("."):
    valor = valor[parte]
print(valor)' "$1" "$2"
}

# Os dois comandos que, em uso real, deixaram agentes parados por horas.
DEPOIS_DO_CD='S=/tmp/sessao/revisor; mkdir -p $S/b && cd $S/b && rm -rf * && mkdir contas'
SOB_VARIAVEL='cd /srv/projeto && D=/tmp/sessao/T5t; rm -f $D/*'

echo
echo "1. No modo sem permissões, o pedido é negado na hora"
saida=$(resposta bypassPermissions Bash "$DEPOIS_DO_CD")
confere "rm com curinga depois de cd: negado" nega "$saida"
confere "a resposta é JSON válido" json_valido "$saida"
confere "o evento da resposta é PermissionRequest" [ "$(campo "$saida" hookSpecificOutput.hookEventName)" = "PermissionRequest" ]
confere "a decisão é negar" [ "$(campo "$saida" hookSpecificOutput.decision.behavior)" = "deny" ]
mensagem=$(campo "$saida" hookSpecificOutput.decision.message)
confere "a mensagem diz que nada foi executado" contem "$mensagem" "nenhuma parte do comando foi executada"
confere "a mensagem diz o motivo provável" contem "$mensagem" "com curinga"
confere "a mensagem ensina a forma que passa" contem "$mensagem" 'find <caminho por extenso> -mindepth 1 -delete'
confere "a mensagem diz o que fazer se não houver outro jeito" contem "$mensagem" "diga na sua saída o que ficou por fazer"
saida=$(resposta bypassPermissions Bash "$SOB_VARIAVEL")
confere "rm com curinga debaixo de variável: negado" nega "$saida"

echo
echo "2. Vale para o modo automático e para qualquer ferramenta"
saida=$(resposta auto Bash "$DEPOIS_DO_CD")
confere "modo automático: negado" nega "$saida"
saida=$(resposta dontAsk Bash "$DEPOIS_DO_CD")
confere "modo que nunca pergunta: negado" nega "$saida"
saida=$(resposta bypassPermissions Write "")
confere "outra ferramenta: negado" nega "$saida"
mensagem=$(campo "$saida" hookSpecificOutput.decision.message)
confere "outra ferramenta: a mensagem diz qual" contem "$mensagem" "chamada de Write"
confere "outra ferramenta: a mensagem não fala de rm" [ "${mensagem#*rm -rf}" = "$mensagem" ]

echo
echo "3. Nos modos em que o usuário aprova à mão, o gancho não responde"
for modo in default acceptEdits plan manual sem-modo; do
  saida=$(resposta "$modo" Bash "$DEPOIS_DO_CD")
  confere "modo $modo: saída vazia, o pedido aparece para o usuário" vazio "$saida"
done

saida=$(resposta bypassPermissions AskUserQuestion "")
confere "pergunta ao usuário, no modo sem permissões: o gancho não responde" vazio "$saida"
saida=$(resposta auto ExitPlanMode "")
confere "saída do modo de plano: o gancho não responde" vazio "$saida"

echo
echo "4. O gancho só responde a pedido de confirmação"
saida=$(resposta bypassPermissions Bash "$DEPOIS_DO_CD" PreToolUse)
confere "ligado por engano antes de toda chamada: não nega nada" vazio "$saida"
saida=$(resposta bypassPermissions Bash "ls" PostToolUse)
confere "ligado por engano depois da chamada: saída vazia" vazio "$saida"

echo
echo "5. Erro do gancho nunca segura uma chamada"
saida=$(printf 'isto não é JSON' | "$GANCHO"); codigo=$?
confere "entrada inválida: código 0 e saída vazia" [ "$codigo$saida" = "0" ]
saida=$(printf '' | "$GANCHO"); codigo=$?
confere "entrada vazia: código 0 e saída vazia" [ "$codigo$saida" = "0" ]
saida=$(printf '[1, 2]' | "$GANCHO"); codigo=$?
confere "JSON que não é objeto: código 0 e saída vazia" [ "$codigo$saida" = "0" ]
saida=$(printf '{"hook_event_name": "PermissionRequest", "permission_mode": "bypassPermissions"}' | "$GANCHO"); codigo=$?
confere "pedido sem o nome da ferramenta: código 0 e ainda nega" zero_e_nega "$codigo" "$saida"
grande=$(python3 -c 'print("echo " + "x" * 300000 + "; cd /w && rm -rf *")')
saida=$(resposta_grande() { python3 -c '
import json, sys
print(json.dumps({"hook_event_name": "PermissionRequest", "permission_mode": "bypassPermissions",
                  "tool_name": "Bash", "tool_input": {"command": sys.stdin.read()}}))' | "$GANCHO"; }
  printf '%s' "$grande" | resposta_grande)
confere "comando de 300 mil caracteres: negado do mesmo jeito" nega "$saida"

echo
echo "6. Todo perfil e os dois comandos declaram o gancho, do mesmo jeito"
linha_de() { # a linha `command:` do cabeçalho do arquivo
  awk 'NR == 1 && $0 == "---" { dentro = 1; next } dentro && $0 == "---" { exit } dentro && /^ *command: / { print }' "$1"
}
referencia=$(linha_de "$AQUI/.claude/skills/fluxo/SKILL.md")
confere "o /fluxo declara o gancho" contem "$referencia" "skills/fluxo/sem-pergunta.sh"
declarados=0
for arquivo in "$AQUI"/.claude/agents/*.md "$AQUI"/.claude/skills/*/SKILL.md; do
  nome=${arquivo#"$AQUI"/.claude/}
  cabecalho=$(awk 'NR == 1 && $0 == "---" { dentro = 1; next } dentro && $0 == "---" { exit } dentro { print }' "$arquivo")
  confere "$nome: evento PermissionRequest no cabeçalho" contem "$cabecalho" "  PermissionRequest:"
  confere "$nome: a mesma linha de comando do /fluxo" [ "$(linha_de "$arquivo")" = "$referencia" ]
  declarados=$((declarados + 1))
done
confere "são 11 arquivos: 9 perfis e 2 comandos" [ "$declarados" -eq 11 ]

echo
echo "7. A linha declarada encontra o script, no projeto ou na pasta pessoal"
comando=$(python3 -c '
import sys
linha = sys.argv[1].split("command: ", 1)[1].strip()
print(linha[1:-1] if linha[:1] == linha[-1:] and linha[:1] in "\x27\x22" else linha)' "$referencia")
mkdir -p "$T/projeto/.claude/skills/fluxo" "$T/casa/.claude/skills/fluxo" "$T/vazio" "$T/config/skills/fluxo"
cp "$GANCHO" "$T/projeto/.claude/skills/fluxo/sem-pergunta.sh"
cp "$GANCHO" "$T/casa/.claude/skills/fluxo/sem-pergunta.sh"
cp "$GANCHO" "$T/config/skills/fluxo/sem-pergunta.sh"
entrada=$(pedido bypassPermissions Bash "$DEPOIS_DO_CD")
saida=$(printf '%s' "$entrada" | env -u CLAUDE_CONFIG_DIR CLAUDE_PROJECT_DIR="$T/projeto" HOME="$T/vazio" sh -c "$comando")
confere "stack instalada no projeto: negado" nega "$saida"
saida=$(printf '%s' "$entrada" | env -u CLAUDE_CONFIG_DIR CLAUDE_PROJECT_DIR="$T/vazio" HOME="$T/casa" sh -c "$comando")
confere "stack instalada na pasta pessoal: negado" nega "$saida"
saida=$(printf '%s' "$entrada" | env CLAUDE_CONFIG_DIR="$T/config" CLAUDE_PROJECT_DIR="$T/vazio" HOME="$T/vazio" sh -c "$comando")
confere "pasta pessoal em outro lugar (CLAUDE_CONFIG_DIR): negado" nega "$saida"
saida=$(printf '%s' "$entrada" | env -u CLAUDE_CONFIG_DIR CLAUDE_PROJECT_DIR="$T/vazio" HOME="$T/vazio" sh -c "$comando"); codigo=$?
confere "script não encontrado: código 0 e saída vazia" [ "$codigo$saida" = "0" ]
chmod -x "$T/casa/.claude/skills/fluxo/sem-pergunta.sh"
saida=$(printf '%s' "$entrada" | env -u CLAUDE_CONFIG_DIR CLAUDE_PROJECT_DIR="$T/vazio" HOME="$T/casa" sh -c "$comando"); codigo=$?
confere "script sem permissão de execução: código 0 e saída vazia" [ "$codigo$saida" = "0" ]

echo
if [ "$falhas" -eq 0 ]; then
  echo "Tudo certo: $feitos conferências."
  exit 0
fi
echo "$falhas de $feitos conferências falharam."
exit 1
