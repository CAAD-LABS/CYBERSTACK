#!/usr/bin/env bash
# Exercita sugestoes.sh, o script que passa as sugestões do relatório da ponte para a
# lista do projeto, numera e marca. Monta, em uma pasta temporária, a pasta de execuções
# de um projeto de brinquedo, com relatórios como a ponte escreve.
#
# Uso: testes/sugestoes.sh [caminho do sugestoes.sh]
#      Sem argumento, testa .claude/skills/fluxo/sugestoes.sh.
# Saída: 0 se todas as conferências passam, 1 se alguma falha.
set -uo pipefail

AQUI=$(cd "$(dirname "$0")/.." && pwd)
SCRIPT=$(realpath "${1:-$AQUI/.claude/skills/fluxo/sugestoes.sh}")
[ -f "$SCRIPT" ] || { echo "Não achei $SCRIPT" >&2; exit 1; }

T=$(mktemp -d "${TMPDIR:-/tmp}/cyberstack-sugestoes.XXXXXX")
trap 'rm -rf "$T"' EXIT
E="$T/projeto/.cyberstack/execucoes"
LISTA="$E/sugestoes.md"
mkdir -p "$E"

feitos=0
falhas=0
saida=""
codigo=0

confere() { # confere "<o que se espera>" <comando que devolve 0 quando é verdade>
  feitos=$((feitos + 1))
  if "${@:2}"; then
    echo "  ok      $1"
  else
    echo "  FALHOU  $1"
    falhas=$((falhas + 1))
  fi
}
igual() { [ "$1" = "$2" ]; }
contem() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }
nao_contem() { ! contem "$1" "$2"; }
tem_linha() { grep -qxF -- "$2" "$1"; }
conta() { grep -c -- "$2" "$1" 2> /dev/null || true; }
roda() { saida=$("$SCRIPT" "$@" 2>&1); codigo=$?; }

relatorio() { # relatorio <execução> <sugestão>...: um relatório com o bloco no fim
  local pasta="$E/$1"
  shift
  mkdir -p "$pasta"
  {
    echo "# Relatório: exemplo"
    echo
    echo "## 6. Dúvidas"
    echo "Nenhuma"
    echo "Sugestões que foram para a lista: $#."
    echo
    echo "Este relatório fica salvo em $pasta/relatorio.md."
    echo
    echo "<!-- sugestoes -->"
    for item in "$@"; do echo "- $item"; done
  } > "$pasta/relatorio.md"
}

echo
echo "1. Primeira execução: a lista nasce e as sugestões ganham número"
relatorio 2026-01-10-exportar \
  'T1 · segurança: `app.py:120`: a rota aceita arquivo sem limite de tamanho' \
  'T1 · revisor: `app.py:88`: o nome `x` não diz o que guarda' \
  'T2 · testador: o teste da exportação não cobre arquivo vazio'
roda guardar "$E/2026-01-10-exportar"
confere "código 0" igual "$codigo" 0
confere "a lista foi criada" [ -f "$LISTA" ]
confere "a lista explica como usar" contem "$(cat "$LISTA")" '/fluxo fazer as sugestões S3 e S7'
confere "há a seção da execução" tem_linha "$LISTA" '## 2026-01-10-exportar'
confere "a primeira é a S1, aberta" tem_linha "$LISTA" '- [ ] **S1** · T1 · segurança: `app.py:120`: a rota aceita arquivo sem limite de tamanho'
confere "a terceira é a S3" contem "$(cat "$LISTA")" '**S3** · T2 · testador'
confere "a linha de resumo diz quantas e quais" contem "$saida" '3 novas, de S1 a S3, da mais séria para a menos'
confere "a linha de resumo diz onde está a lista" contem "$saida" "$LISTA"
confere "a linha de resumo ensina a pedir" contem "$saida" '/fluxo fazer as sugestões S1 e S2'
confere "o bloco saiu do relatório" nao_contem "$(cat "$E/2026-01-10-exportar/relatorio.md")" '<!-- sugestoes -->'
confere "as sugestões saíram do relatório" nao_contem "$(cat "$E/2026-01-10-exportar/relatorio.md")" 'sem limite de tamanho'
confere "o relatório termina com a linha de resumo" igual "$(tail -n 1 "$E/2026-01-10-exportar/relatorio.md")" "$saida"
confere "o resto do relatório ficou como estava" contem "$(cat "$E/2026-01-10-exportar/relatorio.md")" 'Sugestões que foram para a lista: 3.'
confere "não ficou arquivo de trava nem provisório" igual "$(ls -A "$E" | tr '\n' ' ')" "2026-01-10-exportar sugestoes.md "

echo
echo "2. Rodar de novo não repete nada"
antes=$(cat "$LISTA")
roda guardar "$E/2026-01-10-exportar"
confere "código 0" igual "$codigo" 0
confere "a lista ficou igual" igual "$(cat "$LISTA")" "$antes"
confere "devolve a mesma linha de resumo" contem "$saida" '3 novas, de S1 a S3'

echo
echo "3. Segunda execução: a numeração continua"
relatorio 2026-01-12-painel 'T1 · revisor: `painel.py:30`: consulta repetida dentro do laço'
roda guardar "$E/2026-01-12-painel"
confere "uma nova, a S4" contem "$saida" '1 nova, a S4'
confere "o pedido de exemplo é no singular" contem "$saida" '/fluxo fazer a sugestão S4'
confere "quatro abertas na lista" contem "$saida" '4 abertas na lista'
confere "seção própria, depois da primeira" igual "$(grep -n '^## ' "$LISTA" | cut -d: -f2 | tr '\n' '|')" '## 2026-01-10-exportar|## 2026-01-12-painel|'

echo
echo "4. Execução retomada: relatório novo traz as antigas e uma nova"
relatorio 2026-01-10-exportar \
  'T1 · segurança: `app.py:120`: a rota aceita arquivo sem limite de tamanho' \
  'T3 · revisor: `exporta.py:12`: o separador está fixo no código' \
  'T1   ·   revisor:   `app.py:88`:   o nome `x` não diz o que guarda'
roda guardar "$E/2026-01-10-exportar"
confere "só a nova entra, como S5" contem "$saida" '1 nova, a S5'
confere "a repetida com outro espaçamento não entra de novo" igual "$(conta "$LISTA" 'não diz o que guarda')" 1
confere "a nova fica na seção da execução dela" igual "$(awk '/^## 2026-01-10-exportar/{d=1;next} /^## /{d=0} d && /S5/' "$LISTA" | wc -l)" 1
confere "a seção da outra execução continua inteira" contem "$(cat "$LISTA")" '**S4** · T1 · revisor: `painel.py:30`'

echo
echo "5. Nada a guardar"
relatorio 2026-01-13-vazia
roda guardar "$E/2026-01-13-vazia"
confere "bloco vazio: nenhuma nova" contem "$saida" 'Sugestões guardadas: nenhuma nova. 5 abertas na lista'
confere "bloco vazio: não cria seção" nao_contem "$(cat "$LISTA")" '2026-01-13-vazia'
relatorio 2026-01-14-nenhuma 'Nenhuma.'
roda guardar "$E/2026-01-14-nenhuma"
confere "a palavra nenhuma não vira sugestão" contem "$saida" 'nenhuma nova'
mkdir -p "$T/outro/.cyberstack/execucoes"
E2="$T/outro/.cyberstack/execucoes"
mkdir -p "$E2/2026-02-01-a"
printf '# Relatório\n\n<!-- sugestoes -->\n' > "$E2/2026-02-01-a/relatorio.md"
roda guardar "$E2/2026-02-01-a"
confere "projeto sem lista e sem sugestão: nenhuma" igual "$saida" 'Sugestões guardadas: nenhuma.'
confere "projeto sem lista e sem sugestão: a lista não é criada" [ ! -e "$E2/sugestoes.md" ]

echo
echo "6. Relatório sem o bloco"
mkdir -p "$E/2026-01-15-sem-bloco"
printf '# Relatório\n\n## 6. Dúvidas\nNenhuma\n' > "$E/2026-01-15-sem-bloco/relatorio.md"
antes=$(cat "$E/2026-01-15-sem-bloco/relatorio.md")
roda guardar "$E/2026-01-15-sem-bloco"
confere "código 2" igual "$codigo" 2
confere "diz que a ponte não escreveu o bloco" contem "$saida" 'a ponte não escreveu o bloco de sugestões'
confere "o relatório não foi alterado" igual "$(cat "$E/2026-01-15-sem-bloco/relatorio.md")" "$antes"
mkdir -p "$E/2026-01-16-sem-relatorio"
roda guardar "$E/2026-01-16-sem-relatorio"
confere "sem relatorio.md: código 1" igual "$codigo" 1

echo
echo "7. Mostrar"
roda mostrar "$E/2026-01-12-painel"
confere "sem número: as cinco abertas" igual "$(printf '%s\n' "$saida" | grep -c '^- \[ \]')" 5
roda mostrar "$E/2026-01-12-painel" S2 S4
confere "com números: só essas, na ordem pedida" igual "$(printf '%s\n' "$saida" | sed 's/.*\*\*\(S[0-9]*\)\*\*.*/\1/' | tr '\n' ' ')" 'S2 S4 '
roda mostrar "$E/2026-01-12-painel" s3
confere "aceita o número em minúscula" contem "$saida" '**S3**'
roda mostrar "$E/2026-01-12-painel" S2 S99
confere "número que não existe: código 1" igual "$codigo" 1
confere "diz qual não existe" contem "$saida" 'Não existe na lista: S99'
roda mostrar "$E/2026-01-12-painel" 12
confere "número sem o S: código 1" igual "$codigo" 1

echo
echo "8. Marcar"
roda marcar "$E/2026-01-12-painel" feita S1 S4
confere "código 0" igual "$codigo" 0
confere "diz quantas marcou e quantas sobram" contem "$saida" '2 sugestões marcadas como feita. 3 abertas na lista.'
confere "a S1 ficou feita, com a execução anotada" tem_linha "$LISTA" '- [x] **S1** · T1 · segurança: `app.py:120`: a rota aceita arquivo sem limite de tamanho (feita em 2026-01-12-painel)'
roda marcar "$E/2026-01-12-painel" descartada S2
confere "a S2 ficou descartada" contem "$(grep 'S2\*\*' "$LISTA")" '- [-] **S2** ·'
confere "a descartada leva a anotação" contem "$(grep 'S2\*\*' "$LISTA")" '(descartada em 2026-01-12-painel)'
roda marcar "$E/2026-01-12-painel" feita S1
confere "marcar de novo a que já está fechada não muda nada" contem "$saida" '0 sugestões marcadas'
confere "a anotação não se repete" igual "$(grep 'S1\*\*' "$LISTA" | grep -o 'feita em' | wc -l)" 1
antes=$(cat "$LISTA")
roda marcar "$E/2026-01-12-painel" feita S3 S99
confere "número que não existe: código 1" igual "$codigo" 1
confere "número que não existe: nada é marcado" igual "$(cat "$LISTA")" "$antes"
roda marcar "$E/2026-01-12-painel" talvez S3
confere "estado desconhecido: código 1" igual "$codigo" 1
roda mostrar "$E/2026-01-12-painel"
confere "as fechadas saem da lista das abertas" igual "$(printf '%s\n' "$saida" | sed 's/.*\*\*\(S[0-9]*\)\*\*.*/\1/' | tr '\n' ' ')" 'S3 S5 '

echo
echo "9. O número de uma fechada não é reaproveitado"
relatorio 2026-01-20-outra 'T1 · revisor: `a.py:1`: mais uma'
roda guardar "$E/2026-01-20-outra"
confere "a próxima é a S6" contem "$saida" '1 nova, a S6'
confere "o resumo conta só as abertas" contem "$saida" '3 abertas na lista'

echo
echo "10. O texto da sugestão é guardado como veio"
relatorio 2026-01-21-texto 'T2 · segurança: `x.sh:3`: `rm -rf "$DIR"/*` | usa $HOME, 100% & <b>, acentuação e \barra'
roda guardar "$E/2026-01-21-texto"
confere "caracteres especiais preservados" tem_linha "$LISTA" '- [ ] **S7** · T2 · segurança: `x.sh:3`: `rm -rf "$DIR"/*` | usa $HOME, 100% & <b>, acentuação e \barra'

echo
echo "11. Duas execuções terminando juntas"
for n in 1 2 3 4 5 6; do
  relatorio "2026-01-3$n-junta" "T1 · revisor: junta $n, primeira" "T1 · revisor: junta $n, segunda"
done
for n in 1 2 3 4 5 6; do "$SCRIPT" guardar "$E/2026-01-3$n-junta" > /dev/null 2>&1 & done
wait
confere "as doze entraram" igual "$(conta "$LISTA" 'revisor: junta')" 12
confere "nenhum número repetido" igual "$(grep -o '\*\*S[0-9]*\*\*' "$LISTA" | sort | uniq -d | wc -l)" 0
confere "os números vão de S1 a S19, sem buraco" igual "$(grep -o '\*\*S[0-9]*\*\*' "$LISTA" | tr -dc '0-9\n' | sort -n | tr '\n' ' ')" "$(seq 1 19 | tr '\n' ' ')"

echo
echo "12. Erros de uso"
roda
confere "sem argumento: código 1" igual "$codigo" 1
roda apagar "$E/2026-01-12-painel"
confere "ação desconhecida: código 1" igual "$codigo" 1
roda guardar "$E/nao-existe"
confere "pasta que não existe: código 1" igual "$codigo" 1
confere "pasta que não existe: diz qual" contem "$saida" 'nao-existe'

echo
if [ "$falhas" -eq 0 ]; then
  echo "Tudo certo: $feitos conferências."
  exit 0
fi
echo "$falhas de $feitos conferências falharam."
exit 1
