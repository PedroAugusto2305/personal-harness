#!/usr/bin/env python3
"""Mede memória e CPU de um app enquanto ele mostra uma tela (F0, critério 6 e 2).

    python3 prova/medir.py --nome swift  -- .build/debug/MetisNativo --tela sistema
    python3 prova/medir.py --nome react  -- .build/debug/metis-medida-web http://127.0.0.1:1420/ --js ...

Sobe o comando, espera --assentar segundos, e durante --janela segundos lê a cada 2 s:
memória (phys_footprint pelo `footprint`, a mesma coluna "Memória" do Monitor de Atividade)
e o tempo de CPU somado. Conta o processo do comando e, se ele imprimir `webcontent_pid: N`,
também o processo do WebKit daquela página e o processo de GPU do WebKit que nasceu com ele.
"""
import argparse, json, re, subprocess, sys, time


def footprint_mb(pid: int) -> float | None:
    try:
        saida = subprocess.run(["footprint", "-p", str(pid)], capture_output=True, text=True, timeout=20).stdout
    except Exception:
        return None
    m = re.search(r"Footprint:\s*([\d.]+)\s*(KB|MB|GB)", saida)
    if not m:
        return None
    valor, unidade = float(m.group(1)), m.group(2)
    return valor / 1024 if unidade == "KB" else valor * 1024 if unidade == "GB" else valor


def cpu_segundos(pid: int) -> float | None:
    saida = subprocess.run(["ps", "-o", "time=", "-p", str(pid)], capture_output=True, text=True).stdout.strip()
    if not saida:
        return None
    partes = saida.replace(",", ".").split(":")
    total = 0.0
    for p in partes:
        total = total * 60 + float(p)
    return total


def gpu_do_webkit(depois_de: float) -> list[int]:
    """Processos de GPU e de rede do WebKit que nasceram depois do comando (os da nossa janela)."""
    import os
    saida = subprocess.run(["ps", "-axo", "pid=,lstart=,command="], capture_output=True, text=True,
                           env={**os.environ, "LC_ALL": "C"}).stdout
    achados = []
    for linha in saida.splitlines():
        if "com.apple.WebKit.GPU" not in linha and "com.apple.WebKit.Networking" not in linha:
            continue
        partes = linha.split(None, 6)
        try:
            inicio = time.mktime(time.strptime(" ".join(partes[1:6]), "%a %b %d %H:%M:%S %Y"))
        except ValueError:
            continue
        if inicio >= depois_de - 1:
            achados.append(int(partes[0]))
    return achados


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--nome", required=True)
    p.add_argument("--assentar", type=float, default=15)
    p.add_argument("--janela", type=float, default=30)
    p.add_argument("comando", nargs=argparse.REMAINDER)
    a = p.parse_args()
    comando = a.comando[1:] if a.comando and a.comando[0] == "--" else a.comando
    inicio = time.time()
    proc = subprocess.Popen(comando, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
    pids = {"app": proc.pid}
    fim_assentar = time.time() + a.assentar
    import selectors
    sel = selectors.DefaultSelector()
    sel.register(proc.stdout, selectors.EVENT_READ)
    while time.time() < fim_assentar:
        for _ in sel.select(timeout=0.5):
            linha = proc.stdout.readline()
            m = re.match(r"webcontent_pid: (\d+)", linha)
            if m:
                pids["webcontent"] = int(m.group(1))
    if "webcontent" in pids:
        for i, g in enumerate(gpu_do_webkit(inicio)):
            pids[f"webkit_aux{i}"] = g
    amostras = {nome: [] for nome in pids}
    cpu_inicio = {nome: cpu_segundos(pid) for nome, pid in pids.items()}
    cpu_ultimo = dict(cpu_inicio)
    saida_do_comando = []
    t0 = time.time()
    # Até o fim da janela ou até o comando terminar sozinho (a reprodução fecha o app no fim).
    while time.time() - t0 < a.janela and proc.poll() is None:
        for nome, pid in pids.items():
            mb = footprint_mb(pid)
            if mb is not None:
                amostras[nome].append(mb)
            cpu = cpu_segundos(pid)
            if cpu is not None:
                cpu_ultimo[nome] = cpu
        for _ in sel.select(timeout=1):
            linha = proc.stdout.readline()
            if linha.startswith(("reproducao:", "resultado:")):
                saida_do_comando.append(linha.strip())
    duracao = time.time() - t0
    resultado = {"nome": a.nome, "janela_s": round(duracao, 1), "processos": {}}
    total_mb = total_cpu = 0.0
    for nome, pid in pids.items():
        fim = cpu_segundos(pid) or cpu_ultimo[nome]
        resultado["processos"].setdefault(nome, {})
        cpu = ((fim - cpu_inicio[nome]) / duracao * 100) if fim is not None and cpu_inicio[nome] is not None else None
        mb = sorted(amostras[nome])[len(amostras[nome]) // 2] if amostras[nome] else None
        resultado["processos"][nome] = {"pid": pid, "memoria_mb_mediana": mb and round(mb, 1),
                                        "memoria_mb_max": amostras[nome] and round(max(amostras[nome]), 1),
                                        "cpu_pct_media": cpu and round(cpu, 2),
                                        "cpu_s": (fim - cpu_inicio[nome]) if fim is not None and cpu_inicio[nome] is not None else None}
        total_mb += mb or 0
        total_cpu += cpu or 0
    resultado["total"] = {"memoria_mb": round(total_mb, 1), "cpu_pct": round(total_cpu, 2)}
    resto = proc.stdout.read() if proc.poll() is not None else ""
    saida_do_comando += [l.strip() for l in resto.splitlines() if l.startswith(("reproducao:", "resultado:"))]
    resultado["saida"] = saida_do_comando
    proc.terminate()
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        proc.kill()
    print(json.dumps(resultado, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
