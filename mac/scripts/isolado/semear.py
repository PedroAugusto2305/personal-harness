"""Dados de mentira para a bancada (mac/scripts/isolado.sh). `cofre <pasta>` escreve um Brain pequeno;
`nucleo` cria agentes, rotinas e um precedente pela API do núcleo isolado ($URL e $TOKEN).

`eventos <arquivo>` escreve a coluna Auto de mentira (uma tarefa rodando, uma na fila, um aviso e um lote).

METIS_BANCADA_SPRITES=<pasta> usa as sprites `<id do agente>.png` dela; sem isso, a sprite modelo.
"""

import json
import os
import random
import sys
import time
import urllib.request
from datetime import date, timedelta
from pathlib import Path

AQUI = Path(__file__).resolve().parent
HOJE = date.today()
_dia = lambda n: (HOJE + timedelta(days=n)).isoformat()
#: Linhas da nota como o plugin Tasks as escreve: prioridade, datas, rótulos, descrição e subtarefas recuadas.
PROJETOS = {
    "Loja": ("construindo", "Trabalho", [
        f"Trocar o checkout pelo novo #em-andamento #checkout #front ⏫ 🛫 {_dia(-3)} 📅 {_dia(2)}\n"
        "    O carrinho atual perde o cupom quando a pessoa volta uma página. Ver [[Entrega da mensagem é do núcleo|a decisão da entrega]].\n"
        "    \n    - manter o Pix como primeira opção\n    - medir a conversão antes e depois\n"
        "    - [x] Listar os casos do cupom\n    - [ ] Trocar a tela de pagamento\n    - [ ] Medir por uma semana",
        "Conferir [[Entrega da mensagem é do núcleo|a entrega]] com o Codex",
        f"Medir a abertura da vitrine no celular #desempenho 📅 {_dia(-1)}",
        "Aviso de estoque baixo no painel #front 🔺",
        "Cupom de primeira compra #checkout 🔼\n    - [ ] Regra\n    - [ ] Tela",
        "Busca por foto #ideia ⏬",
        "Etiqueta de envio em lote #em-teste #operacao"]),
    "Funis": ("construindo", "Clientes", ["Página de obrigado com o código do grupo #front", "Popup de saída #em-andamento #front"]),
    "Portal do Aluno": ("em-producao", "Trabalho", ["Aviso de fim de trial #em-teste #bug", "Recuperar senha pelo WhatsApp 🔼"]),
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
            f"---\ntipo: projeto\nstatus: ativo\narea: \"[[{area}]]\"\ndiretorio: \"{f'{pasta.parent}/projetos/loja' if nome == 'Loja' else ''}\"\natualizado: 2026-12-{sorte.randint(10, 22)}\nestagio: {estagio}\n---\n# {nome}\n\n## ✅ Próximas ações\n\n{linhas}\n- [x] Primeira versão\n", encoding="utf-8")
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


def eventos(arquivo: Path) -> None:
    """Os eventos `kanban.auto` e `kanban.lotes`, com os ids das tarefas do cofre: a tela os recebe por `--eventos`."""
    lidas = json.loads(urllib.request.urlopen(urllib.request.Request(os.environ["URL"] + "/kanban/tarefas", headers={"X-Harness-Token": os.environ["TOKEN"]}), timeout=10).read())
    loja = [t for t in lidas if t["projeto"] == "Loja" and t["state"] == "pendente"]
    agora, pasta = time.time(), "/tmp/worktrees/loja"
    base = {"projeto": "Loja", "criado": agora - 900, "cli": "claude", "modelo": "opus", "esforco": "high", "permissao": "auto", "onde": "worktree", "sessao": "", "pasta": "", "erro": "", "inicio": 0, "fim": 0, "lote": "", "paralelo": 0, "agente": ""}
    itens = [
        base | {"id": "i1", "tarefa": loja[0]["id"], "texto": loja[0]["text"], "agente": "aurora", "status": "rodando", "inicio": agora - 760, "sessao": os.environ.get("S1", ""), "pasta": f"{pasta}/auto-conferir"},
        base | {"id": "i2", "tarefa": loja[1]["id"], "texto": loja[1]["text"], "agente": "dedalo", "status": "fila"},
        base | {"id": "i3", "tarefa": "sumiu", "texto": "Recuperar o carrinho abandonado", "status": "erro", "erro": "A pasta do projeto não é um repositório git."},
        base | {"id": "i4", "tarefa": loja[2]["id"], "texto": loja[2]["text"], "agente": "aurora", "status": "rodando", "lote": "l1", "inicio": agora - 300},
        base | {"id": "i5", "tarefa": loja[3]["id"], "texto": loja[3]["text"], "agente": "paladino", "status": "feito", "lote": "l1"},
    ]
    parte = {"branch": "", "pasta": "", "sessao": "", "nota": "", "terminou": 0, "integrada": 0}
    lote = {"id": "l1", "projeto": "Loja", "criado": agora - 1200, "estrategia": "no-fim", "paralelo": 2, "status": "rodando", "base": "main", "base_oid": "a", "repo": pasta, "branch": "lote-l1", "pasta": pasta, "sessao": "", "atual": "", "aviso": "", "fim": 0, "ativo": True,
            "contagem": {}, "tarefas": [parte | {"tarefa": loja[2]["id"], "texto": loja[2]["text"], "item": "i4", "estado": "rodando"}, parte | {"tarefa": loja[3]["id"], "texto": loja[3]["text"], "item": "i5", "estado": "pronta"}]}
    arquivo.write_text("\n".join(json.dumps(e, ensure_ascii=False) for e in ({"type": "kanban.auto", "limite": 2, "rodando": 2, "na_fila": 1, "itens": itens}, {"type": "kanban.lotes", "lotes": [lote]})), encoding="utf-8")


if sys.argv[1] == "cofre":
    cofre(Path(sys.argv[2]))
elif sys.argv[1] == "eventos":
    eventos(Path(sys.argv[2]))
else:
    nucleo()
