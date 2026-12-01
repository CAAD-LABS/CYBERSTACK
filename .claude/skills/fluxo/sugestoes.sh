#!/usr/bin/env bash
# Guarda as sugestões de uma execução do /fluxo na lista do projeto, para que nenhuma
# vire tarefa sem o usuário pedir.
#
# O relatório da ponte termina com um bloco de sugestões: o que o revisor, a segurança e
# os outros agentes apontaram e que não travava a entrega nem mudava o que foi pedido.
# Este script passa o bloco para a lista do projeto, dá um número a cada sugestão e
# devolve a linha que fecha o relatório.
#
# A lista fica ao lado das pastas das execuções, em .cyberstack/execucoes/sugestoes.md,
# fora do git. É um arquivo de texto do usuário, com uma sugestão por linha:
#   - [ ] **S12** · T3 · segurança: <o ponto>
# [ ] é aberta, [x] é feita e [-] é descartada. O número nunca é reaproveitado.
#
# Uso: sugestoes.sh guardar <pasta da execução>
#        Lê <pasta>/relatorio.md, acrescenta à lista o que estiver depois da linha
#        `<!-- sugestoes -->`, tira o bloco do relatório e põe no lugar a linha de
#        resumo, que também sai na saída padrão. Rodar de novo não repete sugestão.
#      sugestoes.sh mostrar <pasta da execução> [S<n>...]
#        Sem número, mostra as abertas. Com números, mostra essas.
#      sugestoes.sh marcar <pasta da execução> feita|descartada S<n>...
#        Fecha as sugestões dadas, anotando a execução.
#
# Saída: 0 feito
#        1 erro de uso, arquivo que falta ou número que não existe
#        2 em `guardar`: o relatório não traz o bloco de sugestões; nada foi alterado
set -u

uso() { sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//' >&2; }

acao="${1:-}"
pasta="${2:-}"
case "$acao" in
  guardar|mostrar|marcar) ;;
  *) uso; exit 1 ;;
esac
[ -n "$pasta" ] && [ -d "$pasta" ] || { echo "Pasta da execução não encontrada: ${pasta:-<vazia>}" >&2; exit 1; }
pasta=$(cd "$pasta" && pwd)
lista="$(dirname "$pasta")/sugestoes.md"
shift 2

# Uma alteração da lista por vez: duas execuções podem terminar juntas. A trava é na
# pasta das execuções, para não deixar arquivo de trava para trás.
exec 9< "$(dirname "$pasta")"
flock 9

python3 - "$acao" "$pasta" "$lista" "$@" <<'PYTHON'
import os
import re
import sys
import tempfile

acao, pasta, lista = sys.argv[1:4]
resto = sys.argv[4:]
execucao = os.path.basename(pasta)
MARCA = "<!-- sugestoes -->"
ITEM = re.compile(r"^- \[([ x-])\] \*\*S(\d+)\*\* · (.*)$")
CABECALHO = (
    "# Sugestões guardadas\n"
    "\n"
    "O que o revisor, a segurança e os outros agentes apontaram e que não travava a entrega\n"
    "nem mudava o que foi pedido. Nada daqui vira tarefa sozinho.\n"
    "\n"
    "- Para fazer alguma: `/fluxo fazer as sugestões S3 e S7`.\n"
    "- Para descartar: `/fluxo descartar as sugestões S4 e S5`, ou apague a linha.\n"
    "- `[ ]` aberta, `[x]` feita, `[-]` descartada. O número não é reaproveitado.\n"
)


def falha(texto, codigo=1):
    print(texto, file=sys.stderr)
    sys.exit(codigo)


def le(caminho):
    with open(caminho, encoding="utf-8") as arquivo:
        return arquivo.read()


def grava(caminho, texto):
    """Troca o arquivo de uma vez, para ele nunca ficar pela metade."""
    pasta_do_arquivo = os.path.dirname(caminho)
    descritor, provisorio = tempfile.mkstemp(dir=pasta_do_arquivo, prefix=".sugestoes-")
    with os.fdopen(descritor, "w", encoding="utf-8") as arquivo:
        arquivo.write(texto)
    if os.path.exists(caminho):
        os.chmod(provisorio, os.stat(caminho).st_mode & 0o777)
    else:
        os.chmod(provisorio, 0o644)
    os.replace(provisorio, caminho)


def linhas_da_lista():
    return le(lista).split("\n") if os.path.exists(lista) else []


def junta(texto):
    return " ".join(texto.split())


def plural(n, um, varios):
    return "%d %s" % (n, um if n == 1 else varios)


def abertas(linhas):
    return sum(1 for linha in linhas if (ITEM.match(linha) or [None, ""])[1] == " ")


def maior_numero(linhas):
    numeros = [int(m.group(2)) for m in map(ITEM.match, linhas) if m]
    return max(numeros) if numeros else 0


def numeros_pedidos(argumentos):
    pedidos = []
    for argumento in argumentos:
        m = re.fullmatch(r"[Ss](\d+)", argumento)
        if not m:
            falha("Não entendi '%s'. O número de uma sugestão é como S12." % argumento)
        pedidos.append(int(m.group(1)))
    return pedidos


def guardar():
    relatorio = os.path.join(pasta, "relatorio.md")
    if not os.path.isfile(relatorio):
        falha("Não achei %s." % relatorio)
    texto = le(relatorio)
    linhas_do_relatorio = texto.split("\n")
    posicoes = [i for i, linha in enumerate(linhas_do_relatorio) if linha.strip() == MARCA]
    if not posicoes:
        fechos = [l for l in linhas_do_relatorio if l.startswith("Sugestões guardadas: ")]
        if fechos:
            print(fechos[-1])
            return
        falha("O relatório não traz a linha `%s`: a ponte não escreveu o bloco de sugestões. "
              "Nada foi alterado." % MARCA, 2)
    corte = posicoes[0]
    novas = []
    for linha in linhas_do_relatorio[corte + 1:]:
        if not linha.startswith("- "):
            continue
        item = junta(linha[2:])
        if item and item.lower().rstrip(".") not in ("nenhuma", "nenhum", "nada"):
            novas.append(item)

    linhas = linhas_da_lista()
    titulo = "## " + execucao
    inicio = next((i for i, linha in enumerate(linhas) if linha.strip() == titulo), None)
    if inicio is None:
        fim = None
        ja_guardadas = set()
    else:
        fim = next((i for i in range(inicio + 1, len(linhas)) if linhas[i].startswith("## ")),
                   len(linhas))
        ja_guardadas = {junta(m.group(3)) for m in map(ITEM.match, linhas[inicio:fim]) if m}

    proximo = maior_numero(linhas) + 1
    acrescimo = []
    vistas = set(ja_guardadas)
    for item in novas:
        if item in vistas:
            continue
        vistas.add(item)
        acrescimo.append("- [ ] **S%d** · %s" % (proximo + len(acrescimo), item))

    if acrescimo:
        if not linhas:
            linhas = CABECALHO.split("\n")
        if inicio is None:
            while linhas and not linhas[-1].strip():
                linhas.pop()
            linhas += ["", titulo, ""] + acrescimo + [""]
        else:
            ultimo = fim
            while ultimo > inicio + 1 and not linhas[ultimo - 1].strip():
                ultimo -= 1
            linhas[ultimo:ultimo] = acrescimo
        grava(lista, "\n".join(linhas).rstrip("\n") + "\n")

    total = abertas(linhas)
    if acrescimo:
        primeiro, ultimo_numero = proximo, proximo + len(acrescimo) - 1
        if len(acrescimo) == 1:
            quais = "1 nova, a S%d" % primeiro
            exemplo = "/fluxo fazer a sugestão S%d" % primeiro
        else:
            quais = "%d novas, de S%d a S%d, da mais séria para a menos" % (
                len(acrescimo), primeiro, ultimo_numero)
            exemplo = "/fluxo fazer as sugestões S%d e S%d" % (primeiro, primeiro + 1)
        fecho = "Sugestões guardadas: %s. %s na lista: %s. Para fazer alguma: `%s`." % (
            quais, plural(total, "aberta", "abertas").capitalize(), lista, exemplo)
    elif total:
        fecho = "Sugestões guardadas: nenhuma nova. %s na lista: %s." % (
            plural(total, "aberta", "abertas").capitalize(), lista)
    else:
        fecho = "Sugestões guardadas: nenhuma."

    corpo = "\n".join(linhas_do_relatorio[:corte]).rstrip("\n")
    grava(relatorio, corpo + "\n\n" + fecho + "\n")
    print(fecho)


def mostrar():
    linhas = linhas_da_lista()
    itens = {int(m.group(2)): linha for linha, m in ((l, ITEM.match(l)) for l in linhas) if m}
    if not resto:
        em_aberto = [linha for linha in linhas if (ITEM.match(linha) or [None, ""])[1] == " "]
        if not em_aberto:
            print("Nenhuma sugestão aberta.")
        for linha in em_aberto:
            print(linha)
        return
    pedidos = numeros_pedidos(resto)
    faltam = [n for n in pedidos if n not in itens]
    if faltam:
        falha("Não existe na lista: %s." % ", ".join("S%d" % n for n in faltam))
    for n in pedidos:
        print(itens[n])


def marcar():
    if not resto or resto[0] not in ("feita", "descartada"):
        falha("Diga `feita` ou `descartada` e os números, como em: marcar <pasta> feita S3 S7.")
    estado, pedidos = resto[0], numeros_pedidos(resto[1:])
    if not pedidos:
        falha("Faltou dizer quais sugestões, como S3 S7.")
    linhas = linhas_da_lista()
    onde = {int(m.group(2)): i for i, m in ((i, ITEM.match(l)) for i, l in enumerate(linhas)) if m}
    faltam = [n for n in pedidos if n not in onde]
    if faltam:
        falha("Não existe na lista: %s. Nada foi marcado." % ", ".join("S%d" % n for n in faltam))
    sinal = "x" if estado == "feita" else "-"
    mudou = []
    for n in pedidos:
        m = ITEM.match(linhas[onde[n]])
        if m.group(1) != " ":
            continue
        linhas[onde[n]] = "- [%s] **S%d** · %s (%s em %s)" % (sinal, n, m.group(3), estado, execucao)
        mudou.append(n)
    if mudou:
        grava(lista, "\n".join(linhas).rstrip("\n") + "\n")
    quantas = plural(len(mudou), "sugestão marcada", "sugestões marcadas")
    print("%s como %s. %s na lista." % (
        quantas.capitalize(), estado, plural(abertas(linhas), "aberta", "abertas").capitalize()))


{"guardar": guardar, "mostrar": mostrar, "marcar": marcar}[acao]()
PYTHON
exit $?
