"""Dados de mentira para a bancada (mac/scripts/isolado.sh). `cofre <pasta>` escreve um Brain pequeno;
`nucleo` cria agentes, rotinas e um precedente pela API do núcleo isolado ($URL e $TOKEN).

METIS_BANCADA_SPRITES=<pasta> usa as sprites `<id do agente>.png` dela; sem isso, a sprite modelo.
"""

import json
import os
import random
import sys
import urllib.request
from pathlib import Path

AQUI = Path(__file__).resolve().parent
PROJETOS = {
    "Loja": ("construindo", "Trabalho", ["Trocar o checkout pelo novo #em-andamento", "Conferir [[Entrega da mensagem é do núcleo|a entrega]] com o Codex", "Medir a abertura"]),
    "Funis": ("construindo", "Clientes", ["Página de obrigado com o código do grupo"]),
    "Portal do Aluno": ("em-producao", "Trabalho", ["Aviso de fim de trial #em-teste", "Recuperar senha pelo WhatsApp"]),
    "Agente SDR": ("planejando", "Clientes", ["Escrever o playbook da primeira conversa"]),
    "Estudo de Swift": ("pausado", "Carreira", ["Terminar o capítulo de concorrência"]),
    "Newsletter": ("em-producao", "Pessoal", []),
}
AGENTES = [("Aurora", "Interface e design", "#bd93f9"), ("Dédalo", "Constrói e refatora", "#82a0ff"), ("Paladino", "Revisa e testa", "#7ee2a8"),
           ("Sócrates", "Estudo", "#ffb86c"), ("Hermes", "Recados e tarefas", "#ff79c6")]


def cofre(pasta: Path) -> None:
    sorte = random.Random(7)
    notas = []
    for nome, (estagio, area, tarefas) in PROJETOS.items():
        d = pasta / "01-PROJETOS" / nome
        d.mkdir(parents=True, exist_ok=True)
        linhas = "\n".join(f"- [ ] {t}" for t in tarefas)
        (d / f"{nome}.md").write_text(
            f"---\ntipo: projeto\nstatus: ativo\narea: \"[[{area}]]\"\ndiretorio: \"{'~/projetos/loja' if nome == 'Loja' else ''}\"\natualizado: 2026-12-{sorte.randint(10, 22)}\nestagio: {estagio}\n---\n# {nome}\n\n## ✅ Próximas ações\n\n{linhas}\n- [x] Primeira versão\n", encoding="utf-8")
        for i in range(sorte.randint(3, 7)):
            titulo = f"{sorte.choice(['Fila', 'Cache', 'Login', 'Aviso', 'Relatório', 'Webhook'])} de {nome} {i + 1}"
            notas.append((nome, titulo))
            citada = sorte.choice(notas)
            (d / f"{titulo}.md").write_text(f"---\ntipo: {sorte.choice(['decisao', 'aprendizado', 'entrega'])}\nprojeto: \"[[{nome}]]\"\nstatus: aceita\ndata: 2026-12-01\n---\n# {titulo}\n\nLigada a [[{citada[1]}]] e a [[{nome}]].\n", encoding="utf-8")
    (pasta / "HOME.md").write_text("# HOME\n" + "\n".join(f"- [[{n}]]" for n in PROJETOS), encoding="utf-8")


def pedir(metodo: str, caminho: str, corpo=None, tipo="application/json"):
    dados = corpo if isinstance(corpo, bytes) else json.dumps(corpo or {}).encode()
    pedido = urllib.request.Request(os.environ["URL"] + caminho, dados, {"X-Harness-Token": os.environ["TOKEN"], "Content-Type": tipo}, method=metodo)
    with urllib.request.urlopen(pedido, timeout=10) as r:
        lido = r.read()
    return json.loads(lido) if lido else None


def nucleo() -> None:
    pasta = os.environ.get("METIS_BANCADA_SPRITES")
    modelo = AQUI.parents[2] / "core/src/harness_core/assets/sprite-modelo.png"
    for nome, papel, cor in AGENTES:
        a = pedir("POST", "/agents", {"name": nome, "description": papel, "color": cor, "prompt": f"{papel}."})
        sprite = Path(pasta).expanduser() / f"{a['id']}.png" if pasta else modelo
        pedir("POST", f"/agents/{a['id']}/sprite", (sprite if sprite.exists() else modelo).read_bytes(), "image/png")
    pedir("POST", "/rotinas", {"name": "Check-in de estudo", "agent": "socrates", "days": list(range(7)), "time": "09:00", "prompt": "oi", "notify": False})
    pedir("POST", "/rotinas", {"name": "Fechar o dia", "agent": "hermes", "days": list(range(7)), "time": "23:50", "prompt": "oi", "notify": False})


if sys.argv[1] == "cofre":
    cofre(Path(sys.argv[2]))
else:
    nucleo()
