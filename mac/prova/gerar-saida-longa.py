#!/usr/bin/env python3
"""Gera uma saída de terminal longa e colorida, parecida com um `cat` de log ou um build
verboso (F0, critério 2): 16 cores, 256 cores, cor de 24 bits, negrito, acentos e caracteres
largos, em linhas de tamanhos variados.

    python3 prova/gerar-saida-longa.py saida.bin [megabytes=8]
"""
import random
import sys

destino = sys.argv[1]
alvo = int(float(sys.argv[2] if len(sys.argv) > 2 else 8) * 1024 * 1024)
random.seed(7)
palavras = ["compilando", "módulo", "ação", "núcleo", "terminal", "sessão", "✓", "⚠", "日本語", "→", "MÊTIS",
            "src/harness_core/app.py", "linha", "teste", "passou", "falhou", "aviso", "erro", "ok", "build"]
partes = []
total = n = 0
while total < alvo:
    n += 1
    tipo = n % 5
    texto = " ".join(random.choice(palavras) for _ in range(random.randint(3, 14)))
    if tipo == 0:
        linha = f"\x1b[1;3{n % 8}m[{n:07d}]\x1b[0m {texto}"
    elif tipo == 1:
        linha = f"\x1b[38;5;{n % 256}m{texto}\x1b[0m \x1b[48;5;{(n * 7) % 256}m {n} \x1b[0m"
    elif tipo == 2:
        r, g, b = n % 256, (n * 3) % 256, (n * 7) % 256
        linha = f"\x1b[38;2;{r};{g};{b}m{texto}\x1b[0m"
    elif tipo == 3:
        linha = f"  \x1b[2m{n}\x1b[22m │ {texto} \x1b[4msublinhado\x1b[24m"
    else:
        linha = texto
    dados = (linha + "\r\n").encode()
    partes.append(dados)
    total += len(dados)
open(destino, "wb").write(b"".join(partes))
print(f"{destino}: {total / 1048576:.1f} MB, {n} linhas")
