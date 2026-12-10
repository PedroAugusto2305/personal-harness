#!/usr/bin/env python3
"""Compara a tela do SwiftTerm com a do xterm.js para os mesmos bytes (F0, critério 1).

    python3 comparar.py BASE.swiftterm.json BASE.xterm.json

Diz, linha a linha, onde o texto difere, e conta as células com cor ou estilo diferente.
Sai com 0 quando a tela é igual (texto, modos e atributos), 1 quando não.
"""
import json
import sys


def celulas(faixas, cols):
    """Faixas [coluna, frente, fundo, estilos] → atributo de cada coluna."""
    out = [None] * cols
    for i, (x, fg, bg, st) in enumerate(faixas):
        fim = faixas[i + 1][0] if i + 1 < len(faixas) else cols
        for c in range(x, fim):
            out[c] = (fg, bg, st)
    return out


def main() -> int:
    a = json.load(open(sys.argv[1]))
    b = json.load(open(sys.argv[2]))
    problemas = []
    for chave in ("alternada", "cursor", "colagem_entre_marcas", "mouse", "cursor_de_aplicacao"):
        if a.get(chave) != b.get(chave):
            problemas.append(f"modo {chave}: swiftterm={a.get(chave)} xterm={b.get(chave)}")
    linhas_dif = 0
    # Célula nunca escrita (o programa pulou a coluna com movimento de cursor): o SwiftTerm a
    # devolve como "\0" e o xterm.js como espaço; na tela as duas são um espaço em branco.
    limpa = lambda texto: texto.replace("\x00", " ").rstrip()
    for y, (la, lb) in enumerate(zip(map(limpa, a["linhas"]), map(limpa, b["linhas"]))):
        if la != lb:
            linhas_dif += 1
            if linhas_dif <= 8:
                problemas.append(f"linha {y}:\n  swiftterm: {la!r}\n  xterm.js : {lb!r}")
    cols = a["cols"]
    attr_dif = 0
    exemplos = []
    for y, (fa, fb) in enumerate(zip(a["faixas"], b["faixas"])):
        ca, cb = celulas(fa, cols), celulas(fb, cols)
        for x in range(cols):
            if ca[x] is not None and cb[x] is not None and ca[x] != cb[x]:
                attr_dif += 1
                if len(exemplos) < 6:
                    exemplos.append(f"  ({x},{y}) swiftterm={ca[x]} xterm={cb[x]} texto={a['linhas'][y][x:x+12]!r}")
    total = cols * a["rows"]
    print(f"linhas com texto diferente: {linhas_dif} de {a['rows']}")
    print(f"células com cor/estilo diferente: {attr_dif} de {total}")
    for p in problemas:
        print(p)
    if exemplos:
        print("exemplos de atributo diferente:")
        print("\n".join(exemplos))
    return 0 if not problemas and attr_dif == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
