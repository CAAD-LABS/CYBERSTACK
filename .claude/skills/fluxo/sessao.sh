#!/usr/bin/env bash
# Diz se a sessão do Claude Code que chamou este script sobrevive à queda da conexão de
# quem a abriu.
#
# Uma sessão aberta direto em um SSH morre quando a conexão cai, e leva junto os
# subagentes e as pilhas de teste em andamento. Dentro do tmux ou do screen ela
# continua, e continua também quando não nasceu de um SSH: terminal da própria máquina,
# servidor de IDE, serviço.
#
# O script sobe pela árvore de processos, do shell que o chamou até o primeiro processo
# da máquina. Se encontra o tmux ou o screen antes de um sshd, a sessão está protegida.
# Se encontra o sshd primeiro, não está.
#
# Uso: sessao.sh
#      sessao.sh --cadeia <nome>...   decide pela lista de nomes de processo recebida, do
#                                     mais próximo ao mais distante, em vez de olhar a
#                                     máquina. Serve ao teste.
# Saída: 0 a sessão sobrevive à queda da conexão, ou não dá para saber
#        1 a sessão está direto em um SSH; a saída explica como reabrir protegida
set -u

cadeia_real() { # os nomes dos processos acima deste script, um por linha
  local pid=$$ pai nome voltas=0
  while [ "$pid" -gt 1 ] && [ "$voltas" -lt 64 ]; do
    pai=$(ps -o ppid= -p "$pid" 2> /dev/null | tr -d ' ')
    nome=$(ps -o comm= -p "$pid" 2> /dev/null)
    [ -n "$pai" ] || break
    printf '%s\n' "$nome"
    pid=$pai
    voltas=$((voltas + 1))
  done
}

decide() { # lê os nomes pela entrada padrão; 0 protegida ou sem SSH, 1 direto no SSH
  local nome
  while IFS= read -r nome; do
    case "$nome" in
      tmux*|screen*|SCREEN*|dtach*|abduco*|zellij*|mosh-server*) return 0 ;;
      sshd*) return 1 ;;
    esac
  done
  return 0
}

if [ "${1:-}" = "--cadeia" ]; then
  shift
  printf '%s\n' "$@" | decide
  resultado=$?
else
  cadeia_real | decide
  resultado=$?
fi

if [ "$resultado" -eq 0 ]; then
  echo "A sessão não depende de uma conexão SSH aberta."
  exit 0
fi

cat <<'FIM'
Esta sessão está direto em uma conexão SSH, fora do tmux. Se a conexão cair, a sessão
morre e leva junto os agentes e as pilhas de teste em andamento, e o trabalho fica
parado até alguém voltar.

Para rodar protegida:
  1. saia desta sessão;
  2. abra o tmux:            tmux new -s fluxo
  3. dentro dele, reabra:    claude --resume <id desta sessão>
  4. repita o comando.

Com a sessão dentro do tmux, a conexão pode cair e você pode fechar o terminal: para
voltar a ver, `tmux attach -t fluxo`.
FIM
exit 1
