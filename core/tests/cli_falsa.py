"""CLI de mentira para os testes do terminal (v1.8.0): abre devagar como o Claude e o Codex.

Uso: python cli_falsa.py <arquivo> <segundos até o modo cru> [menu] [tela:<arquivo>] [ocupada:<arquivo>]

Fica no modo cozido pelo tempo pedido (o texto que chega aí se perde, como numa CLI abrindo),
troca para o modo cru descartando o que chegou (TCSAFLUSH), liga a colagem entre marcas e grava
no arquivo tudo o que recebe, lendo devagar. Com "menu", desenha um menu na abertura. Com
"tela", escreve os bytes do arquivo (a saída gravada de uma CLI de verdade) e nada mais. Com
"ocupada", fica desenhando a tela desde que abre até o arquivo existir e joga fora o que chega,
como o Codex ligando os MCPs depois da revisão de hooks. O sinal é um arquivo, e não um tempo: com a
máquina carregada, a CLI abria tarde e o intervalo não caía onde o teste esperava.
"""

import os
import select
import sys
import termios
import time
import tty

out, wait = sys.argv[1], float(sys.argv[2])
time.sleep(wait)
tty.setraw(0, termios.TCSAFLUSH)
sys.stdout.write("\x1b[?2004h\x1b[?1h")
release = next((arg.removeprefix("ocupada:") for arg in sys.argv[3:] if arg.startswith("ocupada:")), "")
if "menu" in sys.argv[3:]:
    sys.stdout.write("\r\n ❯ 1. Yes, I trust this folder\r\n   2. No, exit\r\n Enter to confirm · Esc to cancel\r\n")
screens = [arg[5:] for arg in sys.argv[3:] if arg.startswith("tela:")]
if not screens:
    sys.stdout.write("pronta\r\n")
sys.stdout.flush()
for screen in screens:
    with open(screen, "rb") as recorded:
        sys.stdout.buffer.write(recorded.read())
    sys.stdout.buffer.flush()
with open(out, "wb") as f:
    while True:
        if release and not os.path.exists(release):
            sys.stdout.write(f"\r⠋ abrindo {time.monotonic():.2f}")  # o spinner que redesenha a tela
            sys.stdout.flush()
            if select.select([0], [], [], 0.05)[0]:
                os.read(0, 4096)  # o que chega aqui some
            continue
        if not select.select([0], [], [], 0.05)[0]:
            continue
        data = os.read(0, 4096)
        if not data:
            break
        f.write(data)
        f.flush()
        time.sleep(0.001)
