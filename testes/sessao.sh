#!/usr/bin/env bash
# Exercita sessao.sh, o script que diz se a sessão do Claude Code sobrevive à queda da
# conexão. Cada caso entrega uma árvore de processos inventada, do processo mais próximo
# ao mais distante, e confere a resposta.
#
# Uso: testes/sessao.sh [caminho do sessao.sh]
#      Sem argumento, testa .claude/skills/fluxo/sessao.sh.
# Saída: 0 se todas as conferências passam, 1 se alguma falha.
set -uo pipefail

AQUI=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT=$(realpath "${1:-$AQUI/.claude/skills/fluxo/sessao.sh}")
[ -f "$SCRIPT" ] || { echo "Não achei $SCRIPT" >&2; exit 1; }

feitos=0
falhas=0

caso() { # caso <código esperado> "<descrição>" <nome>...
  local esperado="$1" descricao="$2" codigo
  shift 2
  "$SCRIPT" --cadeia "$@" > /dev/null
  codigo=$?
  feitos=$((feitos + 1))
  if [ "$codigo" -eq "$esperado" ]; then
    echo "  ok      $descricao"
  else
    echo "  FALHOU  $descricao: esperava $esperado, veio $codigo"
    falhas=$((falhas + 1))
  fi
}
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

echo
echo "1. Sessão que morre com a conexão"
caso 1 "claude aberto direto no SSH" bash claude bash sshd sshd systemd
caso 1 "OpenSSH novo, com sshd-session" bash claude bash sshd-session sshd systemd
caso 1 "tmux da máquina de quem conecta não protege: aqui só existe o sshd" bash claude zsh sshd systemd
caso 1 "sudo e su no caminho" bash claude bash su sudo bash sshd systemd

echo
echo "2. Sessão que sobrevive"
caso 0 "dentro do tmux aberto pelo SSH" bash claude bash "tmux: server" systemd
caso 0 "dentro do screen" bash claude bash SCREEN systemd
caso 0 "dentro do screen, nome em minúsculas" bash claude bash screen init
caso 0 "tmux dentro de tmux" bash claude bash "tmux: server" bash "tmux: server" systemd
caso 0 "terminal da própria máquina" bash claude bash gnome-terminal- systemd
caso 0 "servidor de IDE, sem SSH acima" bash claude node orca-server systemd
caso 0 "serviço do systemd" bash claude systemd
caso 0 "mosh" bash claude bash mosh-server systemd
caso 0 "ssh para outra máquina de dentro do tmux daqui não é sshd" bash claude bash ssh "tmux: server" systemd
caso 0 "lista vazia" ""

echo
echo "3. A mensagem"
saida=$("$SCRIPT" --cadeia bash claude bash sshd systemd)
confere "explica o risco" contem "$saida" "Se a conexão cair, a sessão"
confere "ensina a abrir o tmux" contem "$saida" "tmux new -s fluxo"
confere "ensina a reabrir a sessão" contem "$saida" "claude --resume"
saida=$("$SCRIPT" --cadeia bash claude bash "tmux: server" systemd)
confere "protegida: uma linha só" [ "$(printf '%s\n' "$saida" | wc -l)" -eq 1 ]

echo
echo "4. Olhando a máquina de verdade"
"$SCRIPT" > /dev/null
codigo=$?
confere "responde 0 ou 1, sem erro" [ "$codigo" -eq 0 -o "$codigo" -eq 1 ]

echo
if [ "$falhas" -eq 0 ]; then
  echo "Tudo certo: $feitos conferências."
  exit 0
fi
echo "$falhas de $feitos conferências falharam."
exit 1
