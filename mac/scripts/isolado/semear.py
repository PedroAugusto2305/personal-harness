"""Dados de mentira para a bancada (mac/scripts/isolado.sh). `cofre <pasta>` escreve um Brain pequeno;
`artefatos <HOME> <projeto>` põe três publicações numa conversa; `nucleo` cria agentes, rotinas e um precedente pela API do núcleo isolado ($URL e $TOKEN).

`ajustes <HOME> <projeto>` põe duas contas, 30 dias de uso, comandos, atalhos, um tema e skills.
`eventos <arquivo>` escreve a coluna Auto de mentira (uma tarefa rodando, uma na fila, um aviso e um lote).

METIS_BANCADA_SPRITES=<pasta> usa as sprites `<id do agente>.png` dela; sem isso, a sprite modelo.
METIS_BANCADA_DOTS=<pasta> põe os dots de pelúcia dela (os mesmos nomes); sem isso, ficam os desenhados.
"""

import json
import os
import random
import shutil
import sqlite3
import subprocess
import sys
import time
import urllib.request
from datetime import date, datetime, timedelta, timezone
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
OBJETIVOS = {
    "Loja": "Vender pelo site próprio com o checkout em **duas telas** e o estoque certo em todos os canais, sem depender de planilha.",
    "Funis": "Montar funis de lançamento sem programar, com a página de obrigado ligada ao código do grupo.",
    "Portal do Aluno": "Entregar as aulas e os materiais num lugar só, com o progresso medido no servidor.",
}
ROADMAP = {
    "Anotações": "- O carrinho perde o cupom quando a pessoa volta uma página\n- O Pix responde por 62% dos pedidos\n- Ver [[Entrega da mensagem é do núcleo]] antes de mexer na fila",
    "Documentação": "### Como o pedido anda\n\n1. A vitrine reserva o estoque por 15 minutos\n2. O pagamento confirma pelo webhook\n3. A fila manda para a expedição\n\n| Canal | Estoque |\n|---|---|\n| Site | na hora |\n| Marketplace | a cada 5 min |",
    "Próximos passos": "- [x] Fechar o desenho do checkout\n- [ ] Trocar a tela de pagamento\n- [ ] Medir a conversão por uma semana",
}
#: O que dois agentes "publicaram": a MÊTIS acha nas conversas, como no uso de verdade.
PAINEL = """<!doctype html><html lang="pt-BR"><meta charset="utf-8"><title>Painel de conversão da Loja</title><style>
body{margin:0;font:16px/1.5 -apple-system,sans-serif;background:#f6f3ec;color:#26221b;padding:48px}h1{font:600 34px/1.1 Georgia,serif;margin:0 0 6px}p{margin:0 0 28px;color:#6b6354}
.g{display:grid;grid-template-columns:repeat(3,1fr);gap:16px}.g div{background:#fff;border-radius:14px;padding:20px}.g b{display:block;font-size:30px}svg{margin-top:28px;width:100%;height:220px;background:#fff;border-radius:14px}</style>
<h1>Conversão da Loja</h1><p>Checkout novo contra o antigo, 14 dias. <a href="https://exemplo.com.br/relatorio">Relatório inteiro</a></p>
<div class="g"><div>Visitas<b>18.240</b></div><div>Pedidos<b>742</b></div><div>Conversão<b id="c">…</b></div></div>
<svg viewBox="0 0 600 200" preserveAspectRatio="none"><polyline fill="none" stroke="#7a5cc4" stroke-width="3" points="0,160 80,150 160,140 240,120 320,118 400,80 480,70 560,44 600,40"/></svg>
<script>document.getElementById("c").textContent=(742/18240*100).toFixed(1).replace(".",",")+"%"</script></html>"""
AGENTES = [("Aurora", "Interface e design", "#bd93f9"), ("Dédalo", "Constrói e refatora", "#82a0ff"), ("Paladino", "Revisa e testa", "#7ee2a8"),
           ("Sócrates", "Estudo", "#ffb86c"), ("Hermes", "Recados e tarefas", "#ff79c6")]
#: Etapa 9a (METIS_BANCADA_AGENTES=1): a Casa cheia, com poses e efeitos.
MAIS_AGENTES = [("Agamenon", "Vendas e planilhas", "#ffb86c"), ("Imu", "Segurança", "#ff5555"), ("Platao", "Estudo", "#8be9fd"), ("Ronda", "Vigia da produção", "#f1fa8c")]
EFEITOS = {"Aurora": ["aura", "brilho"], "Dédalo": ["brilho", "faiscas"], "Imu": ["raios", "aura", "brilho"], "Agamenon": ["faiscas"], "Hermes": ["raios"]}


def artefatos(casa: Path, projeto: str) -> None:
    """Uma conversa do Claude com três publicações: uma inteira, uma que perdeu um arquivo e uma que não chegou."""
    agora = datetime.now().astimezone()
    pagina = casa / "prototipo.html"
    pagina.write_text('<!doctype html><meta charset="utf-8"><title>Checkout</title><link rel="stylesheet" href="estilo.css"><h1>Checkout em duas telas</h1><p>1. Endereço e frete</p><p>2. Pagamento</p>', encoding="utf-8")
    feitos = [("publish_version", {"content": PAINEL}, "Painel de conversão da Loja", 0),
              ("publish_files", {"files": [{"path": str(pagina), "as": "index.html"}, {"path": "/nao/existe.css", "as": "estilo.css"}]}, "Protótipo do checkout em duas telas", 1),
              ("publish_files", {"files": [{"path": "/nao/existe.html", "as": "index.html"}]}, "Mapa de estoque por canal", 9)]
    linhas = []
    for i, (ferramenta, entrada, titulo, dias) in enumerate(feitos):
        quando = (agora - timedelta(days=dias)).isoformat()
        resultado = json.dumps({"url": f"https://claude.ai/artifact/bancada-{i}abcdef", "title": titulo, "version": f"v{i}", "updated_at": quando})
        linhas.append({"cwd": projeto, "timestamp": quando, "message": {"role": "assistant", "content": [{"type": "tool_use", "id": f"toolu_a{i}", "name": f"mcp__claude-artifacts__{ferramenta}", "input": entrada | {"title": titulo}}]}})
        linhas.append({"cwd": projeto, "timestamp": quando, "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": f"toolu_a{i}", "content": resultado}]}})
    d = casa / ".claude/projects/bancada"
    d.mkdir(parents=True, exist_ok=True)
    (d / "publicou.jsonl").write_text("".join(json.dumps(linha, ensure_ascii=False) + "\n" for linha in linhas), encoding="utf-8")


def cofre(pasta: Path) -> None:
    sorte = random.Random(7)
    notas = []
    for nome, (estagio, area, tarefas) in PROJETOS.items():
        d = pasta / "01-PROJETOS" / nome
        d.mkdir(parents=True, exist_ok=True)
        linhas = "\n".join(f"- [ ] {t}" for t in tarefas)
        (d / f"{nome}.md").write_text(
            f"---\ntipo: projeto\nstatus: ativo\narea: \"[[{area}]]\"\ndiretorio: \"{f'{pasta.parent}/projetos/loja' if nome == 'Loja' else ''}\"\natualizado: 2026-12-{sorte.randint(10, 22)}\nestagio: {estagio}\n{f'prazo: {_dia(38)}' + chr(10) if nome == 'Loja' else ''}---\n# {nome}\n\n{f'> [!abstract] Objetivo{chr(10)}> {OBJETIVOS[nome]}{chr(10)}{chr(10)}' if nome in OBJETIVOS else ''}## ✅ Próximas ações\n\n{linhas}\n- [x] Primeira versão\n", encoding="utf-8")
        if nome in ("Loja", "Funis"):
            secoes = "\n".join(f"## {titulo}\n\n{texto if nome == 'Loja' else ''}\n" for titulo, texto in (ROADMAP | {"Ideias": ""}).items())
            (d / f"Roadmap de {nome}.md").write_text(f"---\ntipo: roadmap\nprojeto: \"[[{nome}]]\"\natualizado: {_dia(-1)}\n---\n# Roadmap de {nome}\n\n{secoes}", encoding="utf-8")
        for i in range(sorte.randint(3, 7)):
            titulo = f"{sorte.choice(['Fila', 'Cache', 'Login', 'Aviso', 'Relatório', 'Webhook'])} de {nome} {i + 1}"
            notas.append((nome, titulo))
            citada = sorte.choice(notas)
            (d / f"{titulo}.md").write_text(f"---\ntipo: {sorte.choice(['decisao', 'aprendizado', 'entrega'])}\nprojeto: \"[[{nome}]]\"\nstatus: aceita\ndata: 2026-12-01\n---\n# {titulo}\n\nLigada a [[{citada[1]}]] e a [[{nome}]].\n", encoding="utf-8")
    # METIS_BANCADA_NOTAS=1500: um vault do tamanho do de verdade, para medir o grafo.
    tipos = {"decisoes": "decisao", "aprendizados": "aprendizado", "entregas": "entrega", "incidentes": "incidente", "conceitos": "permanente"}
    for i in range(int(os.environ.get("METIS_BANCADA_NOTAS") or 0)):
        nome, (sub, tipo) = sorte.choice(list(PROJETOS)), sorte.choice(list(tipos.items()))
        titulo = f"{sorte.choice(['A fila', 'O cache', 'O login', 'O aviso', 'O relatório', 'A troca de versão', 'O índice', 'A barra'])} {sorte.choice(['espera a confirmação', 'guarda só o último', 'cai quando o token vence', 'sai pelo núcleo', 'mede antes de mudar'])} {i}"
        do_projeto = [t for n, t in notas if n == nome] or [nome]
        citadas = {sorte.choice(do_projeto) for _ in range(sorte.randint(1, 4))} | ({sorte.choice(notas)[1]} if sorte.random() < 0.2 else set())
        notas.append((nome, titulo))
        d = pasta / "01-PROJETOS" / nome / sub
        d.mkdir(parents=True, exist_ok=True)
        (d / f"{titulo}.md").write_text(f"---\ntipo: {tipo}\nprojeto: \"[[{nome}]]\"\nstatus: {sorte.choice(['aceita', 'proposta', 'resolvido'])}\ndata: {_dia(-sorte.randint(0, 200))}\ntags: [{sub}, nucleo]\n---\n# {titulo}\n\n> [!abstract] Resumo\n> No projeto {nome}, **{titulo.lower()}** porque o jeito antigo perdia dado quando duas sessões gravavam juntas.\n\n## Contexto\n\nVeja {', '.join(f'[[{c}]]' for c in citadas)} e [[{nome}]].\n\n- [x] medir\n- [ ] trocar\n\n| Antes | Depois |\n|---|---|\n| 12 s | 0,8 s |\n", encoding="utf-8")
    (pasta / "HOME.md").write_text("# HOME\n" + "\n".join(f"- [[{n}]]" for n in PROJETOS), encoding="utf-8")


def pedir(metodo: str, caminho: str, corpo=None, tipo="application/json"):
    dados = corpo if isinstance(corpo, bytes) else json.dumps(corpo or {}).encode()
    pedido = urllib.request.Request(os.environ["URL"] + caminho, dados, {"X-Harness-Token": os.environ["TOKEN"], "Content-Type": tipo}, method=metodo)
    with urllib.request.urlopen(pedido, timeout=10) as r:
        lido = r.read()
    return json.loads(lido) if lido else None


def nucleo() -> None:
    pasta = Path(os.environ["METIS_BANCADA_SPRITES"]).expanduser() if os.environ.get("METIS_BANCADA_SPRITES") else None
    modelo = AQUI.parents[2] / "core/src/harness_core/assets/sprite-modelo.png"
    muitos = os.environ.get("METIS_BANCADA_AGENTES") == "1"
    for nome, papel, cor in AGENTES + (MAIS_AGENTES if muitos else []):
        corpo = {"name": nome, "description": papel, "color": cor, "prompt": f"{papel}."}
        if muitos:
            corpo |= {"pain": "O que ficava para depois e nunca saía.", "model": "opus" if nome == "Dédalo" else "", "tipo": "estudo" if papel == "Estudo" else "trabalho",
                      "prompt": f"# {nome}\n\nVocê é {nome}, da equipe do Pedro. {papel}, sempre com um resultado que dá para conferir.\n\n## Como trabalha\n\n1. Lê o pedido e o projeto.\n2. Faz o menor passo que resolve.\n3. Confere e conta o que fez.\n"}
        a = pedir("POST", "/agents", corpo)
        pelucias = Path(os.environ["METIS_BANCADA_DOTS"]).expanduser() if os.environ.get("METIS_BANCADA_DOTS") else None
        if pelucias and (pelucias / f"{a['id']}.png").exists():
            pedir("POST", f"/agents/{a['id']}/sprite?look=dots", (pelucias / f"{a['id']}.png").read_bytes(), "image/png")
            for pose in pelucias.glob(f"{a['id']}-pose-*.png"):
                shutil.copy(pose, Path(os.environ["POSES"]).parent / "dots" / pose.name)
        if muitos and nome == "Ronda":
            continue  # sem sprite: o busto desenhado
        sprite = pasta / f"{a['id']}.png" if pasta else modelo
        pedir("POST", f"/agents/{a['id']}/sprite", next(p for p in (sprite, sprite.with_name("moneta.png"), modelo) if p.exists()).read_bytes(), "image/png")
        # As poses só saem do estúdio: aqui os arquivos vão direto para a pasta isolada.
        for pose in pasta.glob(f"{a['id']}-pose-*.png") if pasta else []:
            shutil.copy(pose, Path(os.environ["POSES"]) / pose.name)
        if muitos and nome in EFEITOS:
            pedir("PUT", f"/agents/{a['id']}/effects", {"effects": EFEITOS[nome], "color": "", "strength": "forte" if "raios" in EFEITOS[nome] else "normal"})
    pedir("POST", "/rotinas", {"name": "Check-in de estudo", "agent": "socrates", "days": list(range(7)), "time": "09:00", "prompt": "oi", "notify": False})
    pedir("POST", "/rotinas", {"name": "Fechar o dia", "agent": "hermes", "days": list(range(7)), "time": "23:50", "prompt": "oi", "notify": False})


def estudo(vault: Path, casa: Path) -> None:
    """Etapa 9b: um plano com cronograma e proposta, conceitos com respostas e uma pergunta para responder."""
    hoje = date.today()
    seg = hoje - timedelta(days=hoje.weekday())
    dia = lambda semana, d=0: (seg + timedelta(days=7 * semana + d)).isoformat()  # noqa: E731
    pedir("POST", "/estudo/planos", {"nome": "IA aplicada", "tema": "RAG e agentes", "inicio": dia(-2), "fim": dia(3, 6), "objetivo": "Pôr um **RAG** com avaliação em produção até o fim do período.", "nivel": "já usei APIs de modelos", "horas_semana": "5"})
    focos = [("Embeddings e busca", "busca funcionando nas notas"), ("Chunking", "comparação de três cortes"), ("RAG com pgvector", "resposta com fonte citada"), ("Avaliação", ""), ("", ""), ("Revisão e entrega", "demo gravada")]
    pedir("PUT", "/estudo/planos/IA%20aplicada/cronograma", {"semanas": [{"inicio": dia(i - 2), "fim": dia(i - 2, 6), "foco": f, "entrega": e} for i, (f, e) in enumerate(focos)]})
    pedir("POST", "/estudo/planos", {"nome": "Inglês para entrevistas", "tema": "conversação técnica", "inicio": dia(0), "fim": dia(7, 6), "objetivo": "", "nivel": "", "horas_semana": ""})
    pedir("PUT", "/estudo/foco", {"plano": "IA aplicada"})
    pedir("PUT", "/estudo/agente", {"id": "socrates"})
    for minutos, assunto in ((25, "RAG com pgvector"), (12, "Índices")):
        pedir("POST", "/estudo/blocos", {"minutos": minutos, "assunto": assunto})
    conceitos = [("Embeddings", 3, 5, 1, 3.8, 6, 1), ("Chunking", 2, 2, 3, 4.4, -1, 2), ("Índice HNSW", 1, 1, 2, 2.0, 0, 3), ("Reranking", 0, 0, 0, 0, None, 3), ("Avaliação de respostas", 2, 3, 1, 2.0, 4, 4), ("Similaridade de cosseno", 4, 7, 0, 4.6, 12, 1), ("Busca híbrida", 1, 0, 1, 3.0, 2, 3), ("Janela de contexto", 3, 4, 1, 4.0, 8, 2)]
    for nome, dominio, certas, erradas, confianca, revisao, semana in conceitos:
        c = pedir("POST", "/estudo/conceitos", {"nome": nome, "resumo": "", "semana": semana})
        nota = vault / c["caminho"]
        texto = nota.read_text(encoding="utf-8")
        campos = {"dominio": dominio, "acertos": certas, "erros": erradas, "confianca_media": confianca, "calibracao": round(abs((confianca - 1) / 4 - certas / max(1, certas + erradas)), 2), "proxima_revisao": (hoje + timedelta(days=revisao)).isoformat() if revisao is not None else ""}
        for chave, valor in campos.items():
            texto = "\n".join(f"{chave}: {valor}" if linha.startswith(f"{chave}:") else linha for linha in texto.split("\n"))
        if nome == "Índice HNSW":
            texto += """
## O que é

Um grafo em camadas: a busca começa na de cima, com poucos pontos, e desce até a base. Troca um pouco de precisão por muita velocidade. Compare com [[Similaridade de cosseno]] e com a [[Busca híbrida|busca híbrida]].

> [!tip] Quando usar
> Acima de uns **50 mil** vetores. Abaixo disso, a busca exata já responde em milissegundos.

```sql
create index on notas using hnsw (vetor vector_cosine_ops) with (m = 16, ef_construction = 64);
```

> [!pergunta] Previsão
> O que acontece com a busca se você aumentar o ef_search?
> - [ ] Fica mais rápida e menos precisa
> - [ ] Fica mais lenta e mais precisa
> - [ ] O índice precisa ser refeito

> [!warning] Cuidado
> Filtro por coluna depois do índice pode devolver menos linhas que o limite.
"""
        nota.write_text(texto, encoding="utf-8")
    pasta = casa / ".harness" / "estudo" / "propostas"
    pasta.mkdir(parents=True, exist_ok=True)
    base = [{"inicio": dia(i - 2), "fim": dia(i - 2, 6), "foco": f, "entrega": e} for i, (f, e) in enumerate(focos)]
    novas = [{**base[2], "entrega": "resposta com fonte citada e teste"}, {**base[3], "foco": "Avaliação com perguntas reais", "entrega": "30 perguntas com gabarito"}, {**base[4], "foco": "Reranking e busca híbrida", "entrega": "ganho medido no gabarito"}]
    proposta = {"autor": "Sócrates", "criada": time.time(), "pedido": "quero medir antes de otimizar", "resumo": "Puxei a avaliação para antes do reranking: sem gabarito, não dá para saber se a mudança ajudou.", "semanas": novas, "base": base}
    (pasta / "IA aplicada.json").write_text(json.dumps({"proposta": proposta, "do_agente": {base[3]["inicio"]: base[3]}}, ensure_ascii=False), encoding="utf-8")


def quadros(vault: Path) -> None:
    """Etapa 9d: um quadro com um cartão de cada tipo, no projeto Loja, com a conversa S1 viva e uma que já acabou."""
    d = vault / "01-PROJETOS" / "Loja"
    tarefa = next(t for t in pedir("GET", "/kanban/tarefas") if t["projeto"] == "Loja")
    marca = lambda m: "%%metis " + json.dumps(m, ensure_ascii=False) + "%%"  # noqa: E731
    sessao = lambda i, t, k="claude", **m: f"✻ **{t}**\n\nSessão da MÊTIS.\n\n{marca({'tipo': 'sessao', 'sessao': i, 'titulo': t, 'kind': k, 'cwd': str(vault.parent / 'projetos/loja'), **m})}"  # noqa: E731
    nota = next(p for p in sorted(d.glob("*.md")) if p.stem.startswith("Entrega da mensagem"))
    fora = next(p for p in sorted((vault / "01-PROJETOS" / "Funis").glob("*.md")) if p.stem != "Funis" and "Roadmap" not in p.stem)
    nos = [
        {"id": "a" * 16, "type": "group", "x": -40, "y": -60, "width": 780, "height": 560, "label": "Checkout novo", "color": "5"},
        {"id": "b" * 16, "type": "file", "file": str(nota.relative_to(vault)), "x": 0, "y": 0, "width": 320, "height": 150},
        {"id": "c" * 16, "type": "file", "file": str(fora.relative_to(vault)), "x": 0, "y": 200, "width": 320, "height": 150},
        {"id": "d" * 16, "type": "text", "text": sessao(os.environ["S1"], "Entrega da mensagem", agente="aurora"), "x": 860, "y": 0, "width": 440, "height": 360},
        {"id": "e" * 16, "type": "text", "text": f"**Tarefa** · Loja\n\n- [ ] {tarefa['text']}\n\n{marca({'tipo': 'tarefa', 'projeto': 'Loja', 'id': tarefa['id']})}", "x": 380, "y": 0, "width": 320, "height": 150},
        {"id": "f" * 16, "type": "text", "text": "## A dúvida\n\nPedir o **CEP** antes ou depois do frete?\n\n- antes: mostra o prazo cedo\n- depois: menos um campo no começo", "x": 380, "y": 200, "width": 320, "height": 220, "color": "3"},
        {"id": "1" * 16, "type": "link", "url": "http://localhost:3000/checkout?passo=2", "x": 860, "y": 420, "width": 340, "height": 120},
        {"id": "2" * 16, "type": "text", "text": sessao("sumiu", "Investigar o cupom"), "x": 1380, "y": 0, "width": 340, "height": 230},
    ]
    ligacoes = [
        {"id": "l1", "fromNode": "b" * 16, "fromSide": "right", "toNode": "e" * 16, "toSide": "left", "label": "define"},
        {"id": "l2", "fromNode": "c" * 16, "toNode": "f" * 16}, {"id": "l3", "fromNode": "e" * 16, "toNode": "d" * 16, "label": "quem faz"}, {"id": "l4", "fromNode": "f" * 16, "toNode": "1" * 16, "color": "3"},
    ]
    (d / "Checkout.canvas").write_text(json.dumps({"nodes": nos, "edges": ligacoes}, ensure_ascii=False, indent="\t"), encoding="utf-8")
    pedir("POST", "/quadros", {"projeto": "Funis", "nome": "Ideias"})


def automacoes(casa: Path) -> None:
    """Etapa 9e: uma automação publicada e ativa com o rascunho adiantado, uma parada na aprovação, uma com erro no teste,
    uma sem passos e uma que não abre. O passo do agente tem a saída fixada: nenhum agente roda de verdade."""
    p = lambda i, tipo, titulo, x, y, **m: {"id": i, "tipo": tipo, "titulo": titulo, "x": x, "y": y, **m}  # noqa: E731
    l = lambda de, para, ramo=None: {"de": de, "para": para, **({"ramo": ramo} if ramo else {})}  # noqa: E731

    def criar(nome, gatilho, passos, ligacoes, notas=(), descricao=""):
        a = pedir("POST", "/automacoes", {"nome": nome})
        desenho = {"nome": nome, "descricao": descricao, "gatilho": {"x": 0, "y": 0, **gatilho}, "passos": passos, "ligacoes": ligacoes, "notas": list(notas)}
        pedir("PUT", f"/automacoes/{a['id']}", {"desenho": desenho})
        return a["id"], desenho

    def testar(ident, fim=("ok", "erro")):
        n = pedir("POST", f"/automacoes/{ident}/testar", {})["execucao"]
        for _ in range(80):
            r = pedir("GET", f"/execucoes/{n}")
            if r["status"] in fim or any(x["status"] == "esperando" for x in r["steps"].values()):
                return r["status"]
            time.sleep(0.15)
        return "demorou"

    contar = "por_coluna = {}\nfor t in entrada:\n    por_coluna[t['state']] = por_coluna.get(t['state'], 0) + 1\n\nsaida = {'total': len(entrada), 'por_coluna': [{'coluna': c, 'tarefas': n} for c, n in sorted(por_coluna.items())]}\n"
    dia = [
        p("tarefas", "brain", "Tarefas do dia", 230, 0, acao="tarefas", projeto="Loja"),
        p("contar", "codigo", "Contar por coluna", 444, 0, linguagem="python", descricao="Contar as tarefas abertas de cada coluna", codigo=contar, tempo_limite_s=30),
        p("tem", "condicao", "Tem tarefa?", 658, 0, regra="{{Contar por coluna.total}} > 0"),
        p("resumo", "agente", "Escrever o resumo", 872, -90, cli="claude", agente="aurora", pedido="Com {{Tarefas do dia}}, escreva o que importa hoje em três linhas.", saida={"resumo": "texto", "urgentes": "numero"},
          fixado={"resumo": "Três entregas na Loja e uma revisão nos Funis. Comece pelo frete, que trava o checkout.", "urgentes": 1}),
        p("diario", "brain", "Anotar no diário", 1242, -90, acao="diario", texto="{{Escrever o resumo.resumo}}"),
        p("livre", "brain", "Dia livre no diário", 872, 130, acao="diario", texto="Nenhuma tarefa aberta."),
    ]
    ligar = [l("gatilho", "tarefas"), l("tarefas", "contar"), l("contar", "tem"), l("tem", "resumo", "sim"), l("tem", "livre", "não"), l("resumo", "diario")]
    nota = {"id": "n1", "titulo": "Por que às oito", "texto": "Antes da reunião das nove, para chegar sabendo o que trava.", "x": 230, "y": 190, "w": 260}
    bom, desenho = criar("Bom dia do kanban", {"tipo": "agendado", "dias": [0, 1, 2, 3, 4], "hora": "08:00", "recupera_min": 120}, dia, ligar, [nota])
    pedir("POST", f"/automacoes/{bom}/publicar", {})
    desenho["gatilho"]["hora"] = "07:45"
    desenho["passos"][3]["pedido"] += " Diga o que trava primeiro."
    pedir("PUT", f"/automacoes/{bom}", {"desenho": desenho})
    pedir("PUT", f"/automacoes/{bom}/ativa", {"ativa": True})
    print("automações:", bom, testar(bom), testar(bom))

    semana, _ = criar("Fechar a semana", {"tipo": "agendado", "dias": [4], "hora": "17:30"}, [
        p("feitas", "brain", "O que saiu", 230, 0, acao="buscar", termos="entrega", limite=5),
        p("ok", "aprovacao", "Aprovar o texto", 444, 0, mensagem="Mando o resumo da semana para o diário?", prazo_min=60),
        p("grava", "brain", "Gravar no diário", 658, 0, acao="diario", texto="Semana fechada."),
    ], [l("gatilho", "feitas"), l("feitas", "ok"), l("ok", "grava")])
    pedir("POST", f"/automacoes/{semana}/publicar", {})
    estoque, _ = criar("Conferir o estoque", {"tipo": "manual"}, [
        p("ler", "codigo", "Ler a planilha", 230, 0, linguagem="python", codigo="saida = [{'sku': 'CAM-01', 'saldo': 12}, {'sku': 'CAM-02', 'saldo': 0}]\n", tempo_limite_s=30),
        p("somar", "codigo", "Somar o saldo", 444, 0, linguagem="python", codigo="saida = sum(x['quantidade'] for x in entrada)\n", tempo_limite_s=30),
    ], [l("gatilho", "ler"), l("ler", "somar")])
    print("automações:", estoque, testar(estoque))
    criar("Triagem das capturas", {"tipo": "evento", "evento": "captura"}, [], [])
    quebrada, _ = criar("Backup do vault", {"tipo": "manual"}, [], [])
    (casa / ".harness/automacoes" / f"{quebrada}.yaml").write_text("nome: Backup do vault\npassos:\n  - {id: copiar, tipo: codgo\n", encoding="utf-8")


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


def git(projeto: str, modo: str) -> None:
    """Mudanças de verdade no repositório da bancada: marcadas, soltas e um arquivo novo; com `conflito`, um merge parado."""
    raiz = Path(projeto)

    def rodar(*args: str, ok: bool = True) -> None:
        subprocess.run(["git", "-C", projeto, "-c", "user.name=bancada", "-c", "user.email=bancada@exemplo", *args], check=ok, capture_output=True)

    fonte = """import Foundation

/// A barra de entrada do agente: o rascunho, os anexos e a fila.
struct Barra {
    var texto = ""
    var anexos: [String] = []

    var vazia: Bool { texto.isEmpty && anexos.isEmpty }

    mutating func enviar() -> String? {
        guard !vazia else { return nil }
        let mensagem = texto
        texto = ""
        return mensagem
    }

    /// Junta um texto no fim, com espaço.
    mutating func inserir(_ novo: String) {
        texto += texto.isEmpty ? novo : " " + novo
    }
}
"""
    limpa = '        texto = ""\n'
    barra, fila = raiz / "Sources/Barra.swift", raiz / "Sources/Fila.swift"
    barra.write_text(fonte)
    fila.write_text("struct Fila {\n    var itens: [String] = []\n}\n")
    (raiz / "README.md").write_text("# Loja\n\nO site próprio da Loja, com **checkout** e painel.\n\n## Como rodar\n\n```sh\nswift run loja --porta 8080\n```\n\n| Tela | Estado |\n|---|---|\n| Carrinho | pronta |\n| Checkout | em teste |\n")
    (raiz / "precos.csv").write_text('produto;preço;estoque\nCaneca;39,90;120\n"Camiseta; preta";79,90;34\nCaderno;24,50;0\n')
    rodar("add", ".")
    rodar("commit", "-qm", "barra de entrada com anexos")
    rodar("checkout", "-qb", "entrega-pelo-nucleo")
    if modo == "conflito":
        rodar("checkout", "-qb", "rascunho")
        barra.write_text(fonte.replace(limpa, limpa + "        anexos = []\n"))
        rodar("commit", "-qam", "limpa os anexos ao enviar")
        rodar("checkout", "-q", "entrega-pelo-nucleo")
        barra.write_text(fonte.replace(limpa, "        defer { fila.append(mensagem) }\n"))
        rodar("commit", "-qam", "a mensagem passa pela fila")
        rodar("merge", "rascunho", ok=False)
        return
    barra.write_text(fonte.replace("    var anexos: [String] = []\n", "    var anexos: [URL] = []\n    var fila: [String] = []\n").replace(limpa, limpa + "        anexos = []\n        fila.append(mensagem)\n"))
    fila.write_text("struct Fila {\n    var itens: [String] = []\n    var cheia: Bool { itens.count >= 20 }\n}\n")
    rodar("add", "Sources/Fila.swift")
    (raiz / "Sources/Entrega.swift").write_text("/// Quem entrega a mensagem ao terminal é o núcleo.\nstruct Entrega {\n    let sessao: String\n}\n")


def worktrees(projeto: str, preferencias: str) -> None:
    """Três worktrees da loja pela API: uma com mudança e dois terminais (a aberta), uma fixada com apelido e uma parada."""
    for nome in ("feature/nova-vitrine", "ajuste-do-frete"):
        subprocess.run(["git", "-C", projeto, "branch", nome], check=True, capture_output=True)
    loja = next(p for p in pedir("GET", "/projects") if p["name"] == "loja")
    pastas = {}
    for nome in ("login-com-google", "frete-gratis", "correcao-do-checkout"):
        pastas[nome] = pedir("POST", f"/projects/{loja['id']}/worktrees", {"name": nome, "copy_env": True, "modo": "nova"})["path"]
    aberta = pastas["login-com-google"]
    (Path(aberta) / "Sources" / "Login.swift").write_text("import Foundation\n\nstruct Login {}\n", encoding="utf-8")
    pedir("POST", "/sessions", {"kind": "claude", "cwd": aberta, "title": "Login com Google"})
    pedir("POST", "/sessions", {"kind": "shell", "cwd": aberta, "title": "Servidor"})
    for corpo in ({"fixar": {"caminho": pastas["frete-gratis"], "fixo": True}}, {"nome": {"caminho": pastas["frete-gratis"], "nome": "Frete grátis"}}, {"cor": {"projeto": loja["id"], "cor": "#ff79c6"}}):
        pedir("PATCH", "/barra", corpo)
    subprocess.run(["defaults", "write", preferencias, "terminais.lugar", aberta], check=True)


def conectores(casa: str, cofre: str) -> None:
    """Contas de mentira: uma que responde (o MCP daqui, por stdio) e outras só para a lista; e as últimas chamadas da central."""
    comando = f"python3 {AQUI / 'mcp.py'}"
    conta = lambda id, kind, name, meta, **k: {"id": id, "kind": kind, "name": name, "created": time.time(), "meta": meta, "approve_writes": True, "reminders": False, "tool_modes": {}, **k}
    contas = [
        conta("mcp-linear", "mcp", "Linear", {"transporte": "stdio", "comando": "npx -y @linear/mcp", "servidor": "linear", "ferramentas": 14}, tool_modes={"create_label": "desligada", "create_comment": "livre"}),
        conta("slack-loja", "slack", "Slack da Loja", {"team": "Loja", "user_name": "pedro", "dm": "D0"}, reminders=True),
        conta("github-1", "github", "GitHub", {"login": "loja-dev", "ferramentas": 41}),
        conta("notion-1", "notion", "Notion", {"ferramentas": 12}, approve_writes=False),
    ]
    Path(casa).mkdir(parents=True, exist_ok=True)
    (Path(casa) / "conectores.json").write_text(json.dumps(contas))
    servico = "dev.pedroaquino.metis"
    Path(cofre).write_text(json.dumps({f"{servico}|conector:mcp-linear": json.dumps({"comando": comando, "env": {}, "pasta": ""})}))
    agora = time.time()
    chamadas = [
        (3900, "Atena", "linear__list_issues", "mcp-linear", {"time": "Loja", "estado": "aberta"}, "ok", 320),
        (2400, "Atena", "linear__create_issue", "mcp-linear", {"titulo": "Medir a vitrine no celular"}, "recusado", 0),
        (1500, "Aurora", "slack_mensagem", "slack-loja", {"canal": "#loja", "texto": "O checkout novo está em teste."}, "ok", 210),
        (600, "Aurora", "brain_precedentes", "", {"assunto": "checkout"}, "ok", 90),
        (30, "Aurora", "linear__create_comment", "mcp-linear", {"tarefa": "LOJ-41", "texto": "Pronto para revisar."}, "aguardando você", 0),
    ]
    with sqlite3.connect(Path(casa) / "atividade.db") as con:
        con.execute("create table if not exists calls(id integer primary key, ts real, session text, who text, tool text, account text, args text, status text, detail text, ms integer)")
        con.executemany("insert into calls(ts, session, who, tool, account, args, status, detail, ms) values (?,?,?,?,?,?,?,?,?)", [(agora - s, "", q, t, c, json.dumps(a, ensure_ascii=False), e, "", ms) for s, q, t, c, a, e, ms in chamadas])


def ajustes(casa: Path, projeto: str) -> None:
    """O que os Ajustes mostram, nos arquivos de verdade do núcleo e nos registros das CLIs (lidos ao abrir a tela)."""
    dados = casa / ".harness"
    dados.mkdir(parents=True, exist_ok=True)
    escrever = lambda nome, valor: (dados / nome).write_text(json.dumps(valor, ensure_ascii=False), encoding="utf-8")
    segunda = casa / ".harness/contas/claude/trabalho"
    segunda.mkdir(parents=True, exist_ok=True)
    escrever("accounts.json", {"claude": {"active": "padrao", "accounts": [{"id": "padrao", "name": "padrão", "dir": None}, {"id": "trabalho", "name": "Trabalho", "dir": str(segunda)}]},
                               "codex": {"active": "padrao", "accounts": [{"id": "padrao", "name": "padrão", "dir": None}]}})
    agora = time.time()
    janela = lambda pct, horas: {"used_pct": pct, "resets_at": int(agora + horas * 3600)}
    escrever("uso-planos.json", {"claude": {"padrao": {"five_hour": janela(38, 2.4), "seven_day": janela(71, 60), "updated_at": agora - 240}, "trabalho": {"five_hour": janela(92, 0.8), "seven_day": janela(44, 100), "updated_at": agora - 5400}}})
    escrever("comandos.json", {"comandos": [
        {"id": "c1", "nome": "Rodar os testes", "texto": "swift test --parallel", "tipo": "comando", "projeto": None},
        {"id": "c2", "nome": "Pedir uma revisão", "texto": "Revise o que mudou nesta worktree. Aponte só o que quebra ou confunde, com o arquivo e a linha.", "tipo": "prompt", "projeto": None},
        {"id": "c3", "nome": "Subir a Loja", "texto": "swift run loja --porta 8080", "tipo": "comando", "projeto": projeto}]})
    escrever("atalhos.json", {"arquivo": "Meta+Shift+KeyO", "zoom.normal": "Meta+Alt+Digit0"})
    cores = {"bar": "#10151c", "side": "#151b24", "bg": "#1b2330", "elev": "#243042", "line": "#2c394d", "line2": "#3a4a62", "term": "#0e131a", "tx": "#f2ede1", "mut": "#b5b9c2", "fnt": "#969ca8",
             "acc": "#e0b457", "acct": "#efca7f", "onacc": "#17130a", "run": "#6fc3df", "wait": "#c9a6f0", "warn": "#f0a08a", "err": "#ff7b72", "sel": "#33425a", "ok": "#86d9a4"}
    (dados / "temas").mkdir(exist_ok=True)
    escrever("temas/noite-em-atenas.json", {"id": "noite-em-atenas", "nome": "Noite em Atenas", "base": "escuro", "cores": cores, "terminal": None, "origem": "prompt", "fonte": "noite em Atenas, mármore escuro com dourado", "criado": "2026-12-01T10:00:00-03:00", "ajustes": []})
    for raiz, nome, titulo, texto in [(casa / ".claude/skills", "revisar-texto", "revisar-texto", "Lê um texto em português e corrige o que atrapalha, sem trocar o jeito de quem escreveu."), (casa / ".claude/skills", "planilha", "planilha", "Monta e confere planilhas do Excel."),
                                      (casa / ".codex/skills", "publicar", "publicar", "Prepara a versão, roda os testes e publica."), (Path(projeto) / ".claude/skills", "loja-estoque", "loja-estoque", "Como o estoque da Loja reserva e devolve.")]:
        (raiz / nome).mkdir(parents=True, exist_ok=True)
        (raiz / nome / "SKILL.md").write_text(f"---\nname: {titulo}\ndescription: {texto}\n---\n# {titulo}\n", encoding="utf-8")
    # 30 dias de respostas do Claude (duas contas) e de sessões do Codex, no formato em que as CLIs gravam.
    sorte = random.Random(7)
    pastas = [projeto, str(Path(projeto).parent / "funis"), str(Path(projeto).parent / "portal")]
    modelos = [("claude-opus-5-5", 9), ("claude-sonnet-5-5", 6), ("claude-haiku-5-5", 4), ("claude-fable-5-1", 1)]
    linhas = {casa / ".claude": [], segunda: []}
    codex = casa / ".codex/sessions"
    for d in range(30):
        quando = datetime.now().astimezone() - timedelta(days=d)
        forca = 0.15 if quando.weekday() >= 5 else 1
        for i in range(max(1, int(sorte.randint(8, 26) * forca))):
            hora = (quando - timedelta(minutes=sorte.randint(1, 50) * (i % 9))).astimezone(timezone.utc).isoformat().replace("+00:00", "Z")
            m = sorte.choices([n for n, _ in modelos], [p for _, p in modelos])[0]
            uso = {"input_tokens": sorte.randint(200, 4000), "output_tokens": sorte.randint(2000, 22000), "cache_creation_input_tokens": (g := sorte.randint(20_000, 160_000)),
                   "cache_creation": {"ephemeral_5m_input_tokens": g, "ephemeral_1h_input_tokens": 0}, "cache_read_input_tokens": sorte.randint(400_000, 4_000_000)}
            linhas[segunda if sorte.random() < 0.25 else casa / ".claude"].append({"type": "assistant", "timestamp": hora, "cwd": sorte.choices(pastas, [6, 3, 1])[0], "sessionId": f"s{d}-{i % 4}", "requestId": f"r{d}-{i}", "message": {"id": f"m{d}-{i}", "model": m, "usage": uso}})
        if d % 3 != 1:
            total = sorte.randint(600_000, 5_000_000)
            onde = codex / quando.strftime("%Y/%m/%d")
            onde.mkdir(parents=True, exist_ok=True)
            hora = quando.astimezone(timezone.utc).isoformat().replace("+00:00", "Z")
            (onde / f"rollout-{d}.jsonl").write_text("\n".join(json.dumps(x) for x in ({"type": "session_meta", "timestamp": hora, "payload": {"id": f"cx{d}", "cwd": pastas[d % 2]}}, {"type": "turn_context", "payload": {"model": "gpt-5.5-codex"}},
                {"type": "event_msg", "timestamp": hora, "payload": {"type": "token_count", "info": {"total_token_usage": {"total_tokens": total}}}})), encoding="utf-8")
    for conta, lista in linhas.items():
        (conta / "projects/uso").mkdir(parents=True, exist_ok=True)
        (conta / "projects/uso/historico.jsonl").write_text("\n".join(json.dumps(x, ensure_ascii=False) for x in lista), encoding="utf-8")


if sys.argv[1] == "cofre":
    cofre(Path(sys.argv[2]))
elif sys.argv[1] == "artefatos":
    artefatos(Path(sys.argv[2]), sys.argv[3])
elif sys.argv[1] == "quadros":
    quadros(Path(sys.argv[2]))
elif sys.argv[1] == "automacoes":
    automacoes(Path(sys.argv[2]))
elif sys.argv[1] == "estudo":
    estudo(Path(sys.argv[2]), Path(sys.argv[3]))
elif sys.argv[1] == "ajustes":
    ajustes(Path(sys.argv[2]), sys.argv[3])
elif sys.argv[1] == "conectores":
    conectores(sys.argv[2], sys.argv[3])
elif sys.argv[1] == "worktrees":
    worktrees(sys.argv[2], sys.argv[3])
elif sys.argv[1] == "git":
    git(sys.argv[2], sys.argv[3])
elif sys.argv[1] == "eventos":
    eventos(Path(sys.argv[2]))
else:
    nucleo()
