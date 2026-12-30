"""Comando `metis` (antes `harness`, que segue como apelido): contas e troca de conta pelo terminal.

    metis contas                       lista as contas e qual está ativa
    metis switch <claude|codex> <conta> passa a usar outra conta nas sessões novas
    metis login <claude|codex> <nome>   cria a conta e abre o login oficial aqui
    metis web [endereço]               abre uma aba do navegador da MÊTIS (ex.: localhost:5173)
    metis brain buscar <termos>        busca no Brain (--tipo decisao, --projeto "Nome")
    metis brain ler "<título>"         mostra uma nota do Brain
    metis brain precedentes [termos]   registros de outros projetos parecidos com este
    metis brain conflitos "<decisão>"  antes de decidir: repetição, contradição e precedentes
    metis brain sugestoes              sugestões de precedente esperando o Pedro neste projeto
    metis brain mcp                    servidor MCP do Brain por stdio (para sessões fora da MÊTIS)
    metis brain contexto               hook SessionStart fora da MÊTIS (lê o JSON do Claude no stdin)
    metis tarefas                      as Próximas ações do projeto desta pasta, com o id
    metis tarefa nova "<texto>"        acrescenta uma tarefa (--descricao, --prioridade, --entrega,
                                       --inicio, --rotulo e --subtarefa, estes dois repetíveis)
    metis tarefa mover <id> <estado>   pendente, em-andamento, em-teste ou concluida
    metis lote ver [id]                o lote da coluna Auto e o estado de cada tarefa (sem id: os ativos)
    metis lote historico               os lotes que já terminaram e saíram da coluna Auto (os 10 últimos)
    metis lote marcar <id> <tarefa> integrada|conflito [--nota "…"]
                                       o orquestrador diz como ficou a integração de uma tarefa
    metis lote concluir <id>           o orquestrador fecha o lote: a MÊTIS leva o main adiante
    metis lembrete "<texto>" <quando>  o bot da MÊTIS avisa no Slack na hora (ex.: sexta 9h, em 20 min)
    metis desligar                     desliga a MÊTIS de vez (fecha os terminais dos agentes)
    metis sessoes                      os terminais abertos na MÊTIS, com o id
    metis sessao ler <id>              o fim do terminal (ou as últimas mensagens do agente)
    metis sessao escrever <id> "texto" manda o texto para o terminal (como a barra de baixo)
    --json                             nos comandos de listar: a saída em JSON, para agentes
    metis automacoes                   as automações, com estado e a última execução
    metis rodar <automação>            roda a versão publicada agora (id ou nome)
    metis worktree nova <projeto> <nome> [--base REF | --commit SHA] [--sem-env]
                                       worktree nova (projeto por id ou nome); imprime pasta e branch
    metis worktree nova <projeto> [nome] --branch B
                                       abre um branch que já existe (local ou origin/…) numa worktree
    metis projetos migrar [--aplicar]  traz para ~/metis os projetos e as worktrees da pasta antiga
                                       (sem --aplicar, só mostra o plano; aplicar pede a MÊTIS desligada)
    metis agente <claude|codex|agente> [--pasta P] [--modelo M] [--esforco E] [--titulo T] [pedido ...]
                                       abre um agente num terminal da MÊTIS (pasta padrão: a atual)
    metis versao                       a versão em uso e se há uma nova (na MÊTIS instalada)
    metis atualizar [versão]           instala a versão nova (ou a pedida) aqui, neste terminal
    metis preparar [versão] [--ver]    monta e testa a versão nova sem instalar (o núcleo já faz isso
                                       sozinho em segundo plano; aqui serve para tentar de novo a com erro)
    metis lancar [--versao vX.Y.Z]     lança a versão nova da MÊTIS: main verde e por fast-forward,
                                       versão pelos commits (feat/fix), CHANGELOG, tag e push
                                       (--simular só mostra; --sem-push deixa "Publicar vX" no sino;
                                       --publicar faz o push que ficou; --ver mostra o último)

O login acontece sempre no fluxo oficial da CLI, numa pasta só daquela conta.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

from .accounts import ENV_VAR, PROVIDERS, AccountStore, UnknownAccount
from .config import load_settings


def _notify_core(home) -> None:
    """Avisa o núcleo, se estiver rodando, para a janela atualizar as contas."""
    runtime = home / "runtime.json"
    try:
        info = json.loads(runtime.read_text(encoding="utf-8"))
        request = urllib.request.Request(
            f"{info['url']}/accounts/reload", method="POST", headers={"X-Harness-Token": info["token"]}
        )
        urllib.request.urlopen(request, timeout=2)
    except (OSError, ValueError, KeyError):
        pass


def _core_post(home, path: str, body: dict) -> None:
    """POST no núcleo em execução, achado pelo runtime.json."""
    info = json.loads((home / "runtime.json").read_text(encoding="utf-8"))
    request = urllib.request.Request(
        f"{info['url']}{path}",
        data=json.dumps(body).encode(),
        method="POST",
        headers={"X-Harness-Token": info["token"], "Content-Type": "application/json"},
    )
    urllib.request.urlopen(request, timeout=3)


def _core(home, method: str, path: str, body: dict | None = None):
    """Chamada ao núcleo em execução; devolve o JSON (ou o texto) da resposta."""
    info = json.loads((home / "runtime.json").read_text(encoding="utf-8"))
    headers = {"X-Harness-Token": info["token"], "Content-Type": "application/json"}
    if os.environ.get("HARNESS_SESSION_ID"):
        # v1.1: num terminal da MÊTIS, a atividade da tarefa diz qual agente mexeu nela.
        headers["X-Harness-Session"] = os.environ["HARNESS_SESSION_ID"]
    request = urllib.request.Request(
        f"{info['url']}{path}",
        data=json.dumps(body).encode() if body is not None else None,
        method=method,
        headers=headers,
    )
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            raw = response.read().decode("utf-8")
    except urllib.error.HTTPError as exc:
        try:
            detail = json.loads(exc.read().decode("utf-8")).get("detail")
        except ValueError:
            detail = None
        raise CoreRefused(str(detail or exc)) from exc
    try:
        return json.loads(raw)
    except ValueError:
        return raw


class CoreRefused(Exception):
    pass


STATE_ALIASES = {
    "pendente": "pendente",
    "andamento": "em-andamento",
    "em-andamento": "em-andamento",
    "fazendo": "em-andamento",
    "teste": "em-teste",
    "em-teste": "em-teste",
    "testando": "em-teste",
    "concluida": "concluida",
    "concluída": "concluida",
    "feita": "concluida",
    "feito": "concluida",
}
STATE_LABEL = {"pendente": "Pendente", "em-andamento": "Em andamento", "em-teste": "Em teste", "concluida": "Concluído"}
TYPE_ICON = {"decisao": "⚖️", "incidente": "🔥", "aprendizado": "💡", "entrega": "🛠️", "projeto": "🎯"}


def _q(params: dict) -> str:
    return urllib.parse.urlencode({k: v for k, v in params.items() if v})


def _clean_snippet(text: str | None) -> str:
    return (text or "").replace("\x02", "").replace("\x03", "").replace("\n", " ").strip()


def _here_project(home, explicit: str | None) -> str:
    if explicit:
        return explicit
    place = _core(home, "GET", f"/brain/place?{_q({'cwd': os.getcwd()})}")
    project = (place or {}).get("project")
    if not project:
        raise CoreRefused("esta pasta não é de nenhum projeto do Brain (diretorio: na nota do projeto); use --projeto \"Nome\"")
    return project["name"]


def _brain_command(home, args) -> int:
    if args.acao == "buscar":
        items = _core(home, "GET", f"/brain/search?{_q({'q': ' '.join(args.termos), 'tipo': args.tipo, 'projeto': args.projeto, 'limit': args.limite})}")
        if args.json:
            print(json.dumps([{**i, "snippet": _clean_snippet(i.get("snippet"))} for i in items], ensure_ascii=False))
            return 0
        if not items:
            print("nada encontrado.")
        for item in items:
            where = " · ".join(x for x in (item["tipo"], item["projeto"], item["status"], item["data"]) if x)
            print(f"{TYPE_ICON.get(item['tipo'], '·')} {item['title']}  ({where})")
            snippet = _clean_snippet(item.get("snippet") or item.get("resumo"))
            if snippet:
                print(f"   {snippet[:240]}")
        return 0
    if args.acao == "ler":
        target = " ".join(args.termos)
        key = "path" if target.endswith(".md") else "title"
        note = _core(home, "GET", f"/brain/note?{_q({key: target})}")
        print(f"# {note['title']}  ({note['path']})")
        print(note["body"].strip())
        if note["backlinks"]:
            print("\nCitada por: " + "; ".join(b["title"] for b in note["backlinks"][:20]))
        return 0
    if args.acao == "conflitos":
        project = args.projeto
        if not project:
            try:
                project = _here_project(home, None)
            except CoreRefused:
                project = ""
        found = _core(home, "GET", f"/brain/conflitos?{_q({'q': ' '.join(args.termos), 'project': project})}")
        print(f"busca por {found['via']}")
        if project:
            print(f"decisões parecidas em {project}:")
            for item in found["same"] or [{"title": "nenhuma", "status": "", "resumo": ""}]:
                print(f"  ⚖️ {item['title']}" + (f" ({item['status']})" if item.get("status") else ""))
        print("registros parecidos em outros projetos:")
        for item in found["other"] or [{"title": "nenhum", "projeto": "", "tipo": ""}]:
            print(f"  {TYPE_ICON.get(item.get('tipo', ''), '·')} {item['title']}" + (f" ({item['projeto']})" if item.get("projeto") else ""))
        return 0
    if args.acao == "sugestoes":
        project = _here_project(home, args.projeto)
        items = _core(home, "GET", f"/brain/sugestoes?{_q({'project': project})}")
        if not items:
            print(f"nenhuma sugestão pendente em {project}.")
        for item in items:
            print(f"💡 #{item['id']} {item['title']}\n   de {item['source_title']} ({item['source_project']}): {item['motivo']}")
        return 0
    # precedentes
    project = args.projeto
    if not project:
        try:
            project = _here_project(home, None)
        except CoreRefused:
            project = ""
    items = _core(home, "GET", f"/brain/precedents?{_q({'project': project, 'q': ' '.join(args.termos), 'limit': args.limite})}")
    if not items:
        print("nenhum registro de outro projeto bateu.")
    for item in items:
        print(f"{TYPE_ICON.get(item['tipo'], '·')} {item['title']}  ({item['projeto']}{' · ' + item['status'] if item['status'] else ''})")
        if item.get("resumo"):
            print(f"   {item['resumo'][:260]}")
    return 0


def _tasks_command(home, args) -> int:
    project = _here_project(home, args.projeto)
    if args.command == "tarefas":
        tasks = _core(home, "GET", f"/brain/projects/{urllib.parse.quote(project, safe='')}/tasks")
        if args.json:
            print(json.dumps({"projeto": project, "tarefas": tasks}, ensure_ascii=False))
            return 0
        print(f"Próximas ações de {project}:")
        for state in ("em-andamento", "em-teste", "pendente", "concluida"):
            group = [t for t in tasks if t["state"] == state]
            if state == "concluida" and not args.todas:
                if group:
                    print(f"\n{STATE_LABEL[state]}: {len(group)} (use --todas para ver)")
                continue
            if not group:
                continue
            print(f"\n{STATE_LABEL[state]}:")
            for task in group:
                sub = f" [{task['subtasks_done']}/{task['subtasks_total']}]" if task["subtasks_total"] else ""
                print(f"  {task['id']}  {task['text'][:200]}{sub}")
        return 0
    base = f"/brain/projects/{urllib.parse.quote(project, safe='')}/tasks"
    if args.acao == "nova":
        state = STATE_ALIASES.get(args.estado, args.estado)
        payload = {"text": " ".join(args.resto), "state": state, "rotulos": args.rotulo, "subtarefas": args.subtarefa}
        for key in ("descricao", "prioridade", "inicio", "entrega"):
            if getattr(args, key):
                payload[key] = getattr(args, key)
        task = _core(home, "POST", base, payload)
        print(f"tarefa {task['id']} criada em {project} ({STATE_LABEL[task['state']]})")
        return 0
    if len(args.resto) != 2:
        raise CoreRefused("uso: metis tarefa mover <id> <estado>")
    task_id, state = args.resto
    state = STATE_ALIASES.get(state.lower(), state.lower())
    task = _core(home, "PUT", f"{base}/{urllib.parse.quote(task_id, safe='')}", {"state": state})
    print(f"{task['id']} → {STATE_LABEL[task['state']]}: {task['text'][:120]}")
    return 0


LOTE_STATUS = {"rodando": "rodando", "verificando": "verificando", "esperando": "esperando você", "concluido": "concluído", "encerrado": "encerrado"}


def _print_lote(lote: dict) -> None:
    print(f"lote {lote['id']} · {lote['projeto']} · {LOTE_STATUS.get(lote['status'], lote['status'])} · {lote['estrategia']} · branch {lote['branch']} sobre {lote['base']}")
    if lote.get("aviso"):
        print(f"  aviso: {lote['aviso']}")
    for t in lote["tarefas"]:
        extra = f" · {t['branch']}" if t.get("branch") else ""
        print(f"  {t['tarefa']}  {t['estado']:<11} {t['texto'][:90]}{extra}")
        if t.get("nota"):
            print(f"      {t['nota'][:200]}")


def _lote_ativo(lote: dict) -> bool:
    """Ainda na coluna Auto (o núcleo diz em `ativo`; o de antes da v1.14.0, pelo status)."""
    if "ativo" in lote:
        return bool(lote["ativo"])
    return lote["status"] in ("rodando", "verificando", "esperando") and bool(lote.get("tarefas"))


def _lote_command(home, args) -> int:
    """v1.9.0: metis lote ver|historico|marcar|concluir (o orquestrador do lote acompanha e responde por aqui)."""
    resto = list(args.resto)
    if args.acao in ("ver", "historico"):
        if resto and args.acao == "ver":
            lotes = [_core(home, "GET", f"/kanban/lotes/{urllib.parse.quote(resto[0], safe='')}")]
        else:
            todos = _core(home, "GET", "/kanban/lotes")["lotes"]
            if args.acao == "ver":
                lotes = [lote for lote in todos if _lote_ativo(lote)]
            else:
                # O histórico: os que saíram da coluna, do mais recente ao mais antigo.
                lotes = sorted((lote for lote in todos if not _lote_ativo(lote)), key=lambda lote: lote.get("fim") or lote["criado"], reverse=True)
        if args.json:
            print(json.dumps(lotes, ensure_ascii=False))
            return 0
        if not lotes:
            print("nenhum lote em andamento." if args.acao == "ver" else "nenhum lote terminado no histórico.")
        for lote in lotes:
            _print_lote(lote)
        return 0
    if args.acao == "marcar":
        if len(resto) != 3 or resto[2] not in ("integrada", "conflito"):
            raise CoreRefused('uso: metis lote marcar <lote> <tarefa> integrada|conflito [--nota "…"]')
        lote_id, tarefa, estado = resto
        path = f"/kanban/lotes/{urllib.parse.quote(lote_id, safe='')}/tarefas/{urllib.parse.quote(tarefa, safe='')}"
        lote = _core(home, "POST", path, {"estado": estado, "nota": args.nota})
        print(f"{tarefa} → {estado} no lote {lote_id}.")
        return 0
    if len(resto) != 1:
        raise CoreRefused("uso: metis lote concluir <lote>")
    lote = _core(home, "POST", f"/kanban/lotes/{urllib.parse.quote(resto[0], safe='')}/concluir")
    done = sum(t["estado"] == "integrada" for t in lote["tarefas"])
    print(f"lote {lote['id']} concluído: o {lote['base']} avançou até {lote['branch']} com {done} tarefa(s) (sem push).")
    return 0


def web_url(target: str) -> str:
    """localhost:5173 → http://localhost:5173; exemplo.com → https://exemplo.com."""
    target = target.strip()
    if not target or "://" in target or target == "about:blank":
        return target
    host = target.split("/", 1)[0].split(":", 1)[0]
    local = host in ("localhost", "127.0.0.1", "0.0.0.0", "[::1]") or host.endswith(".localhost") or host.endswith(".test")
    if target.isdigit():
        return f"http://localhost:{target}"
    return f"{'http' if local else 'https'}://{target}"


def _worktree_command(home, args) -> int:
    """metis worktree nova <projeto> <nome>: o projeto vale por id ou por nome (sem caixa)."""
    wanted = args.projeto.strip().casefold()
    project = next((p for p in _core(home, "GET", "/projects") if p["id"] == args.projeto or p["name"].casefold() == wanted), None)
    if project is None:
        raise CoreRefused(f"projeto não encontrado: {args.projeto}. Os projetos são os da barra lateral da MÊTIS.")
    if args.branch:
        body = {"name": args.nome, "base": args.branch, "copy_env": not args.sem_env, "modo": "branch"}
    elif not args.nome:
        raise CoreRefused("diga o nome da worktree (ou --branch para abrir um branch que já existe)")
    elif args.commit:
        body = {"name": args.nome, "base": args.commit, "copy_env": not args.sem_env, "modo": "commit"}
    else:
        body = {"name": args.nome, "base": args.base or None, "copy_env": not args.sem_env}
    created = _core(home, "POST", f"/projects/{urllib.parse.quote(project['id'], safe='')}/worktrees", body)
    if args.json:
        print(json.dumps(created, ensure_ascii=False))
        return 0
    print(f"worktree nova: {created['path']}")
    print(f"branch: {created.get('branch') or '(sem branch)'}")
    if created.get("setup"):
        print(f"o setup do projeto roda no terminal {created['setup']}.")
    return 0


def _core_running(home) -> bool:
    """O núcleo deste perfil está de pé (o pid do runtime.json ainda existe)."""
    try:
        pid = int(json.loads((home / "runtime.json").read_text(encoding="utf-8"))["pid"])
        os.kill(pid, 0)
    except (OSError, ValueError, KeyError, TypeError):
        return False
    return True


def _notion_command(home, args) -> int:
    """metis notion ver | ligar <projeto> --pagina … --banco … --visao … --contexto … | desligar <projeto>."""
    if args.acao == "ver":
        items = _core(home, "GET", "/kanban/notion")
        if args.json:
            print(json.dumps(items, ensure_ascii=False))
        elif not items:
            print("nenhum projeto ligado ao Notion")
        else:
            for item in items:
                when = time.strftime("%d/%m %H:%M", time.localtime(item["ultima"])) if item["ultima"] else "ainda não"
                print(f"{item['projeto']}: {item['tarefas']} tarefa(s), última volta: {when}" + (f"\n  erro: {item['erro']}" if item["erro"] else ""))
        return 0
    if not args.projeto:
        print("diga o projeto", file=sys.stderr)
        return 1
    path = f"/kanban/{urllib.parse.quote(args.projeto, safe='')}/notion"
    if args.acao == "desligar":
        _core(home, "DELETE", path)
        print(f"{args.projeto} desligado do Notion; as tarefas ficam nos dois lados")
        return 0
    if not (args.pagina and args.banco and args.visao and args.contexto):
        print("faltou --pagina, --banco, --visao ou --contexto", file=sys.stderr)
        return 1
    _core(home, "PUT", path, {"conta": args.conta, "pagina": args.pagina, "banco": args.banco, "contexto": args.contexto, "visao": args.visao})
    print(f"{args.projeto} ligado ao Notion; a primeira volta sai em segundos")
    return 0


def _projects_command(home, args) -> int:
    """metis projetos migrar: sem --aplicar mostra o plano; com ele, move e troca os caminhos."""
    from . import pastas
    from .history import sources

    settings = load_settings()
    try:
        items = json.loads((home / "projects.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        items = []
    plan = pastas.build_plan(items if isinstance(items, list) else [], settings.projects, settings.worktrees)
    report: dict = {"projetos": settings.projects.as_posix(), "worktrees": settings.worktrees.as_posix(), "plano": [], "problemas": plan.problems}
    for project in plan.projects:
        report["plano"].append({"projeto": project.name, "mover": [{"de": str(m.source), "para": str(m.target)} for m in project.moves]})
    if not args.aplicar:
        if args.json:
            print(json.dumps(report, ensure_ascii=False))
            return 0
        if plan.empty:
            print("nada a migrar: nenhum projeto ou worktree da MÊTIS mora na pasta antiga.")
        else:
            print(f"projetos vão para {settings.projects} e worktrees para {settings.worktrees}:")
            for item in report["plano"]:
                print(f"\n{item['projeto']}")
                for move in item["mover"]:
                    print(f"  {move['de']}\n    → {move['para']}")
            print("\npara aplicar: metis desligar e, num Terminal fora da MÊTIS, metis projetos migrar --aplicar")
        for problem in plan.problems:
            print(f"fica de fora: {problem}")
        return 0
    if _core_running(home):
        print("a MÊTIS está ligada e os terminais dela têm as pastas abertas. Rode `metis desligar` e depois,", file=sys.stderr)
        print("num Terminal fora da MÊTIS, `metis projetos migrar --aplicar`.", file=sys.stderr)
        return 1
    if plan.empty:
        print("nada a migrar.")
        return 0
    claude_homes = [folder for cli, _account, folder in sources(AccountStore(home).list()) if cli == "claude"]
    try:
        done = pastas.apply(plan, home, settings.brain, claude_homes)
    except pastas.MigrationError as exc:
        print(f"nada foi movido: {exc}", file=sys.stderr)
        return 1
    if args.json:
        print(json.dumps({**done, "problemas": plan.problems}, ensure_ascii=False))
        return 1 if done["falhas"] else 0
    for name in done["movidos"]:
        print(f"movido: {name}")
    for failure in done["falhas"]:
        print(f"não movido: {failure}", file=sys.stderr)
    for what, where in done["atualizados"].items():
        print(f"caminhos trocados em {what}: {len(where)}")
    for problem in plan.problems:
        print(f"ficou de fora: {problem}")
    for folder in done["recriar"]:
        print(f"ambiente Python com o caminho antigo: rode `uv sync --reinstall` em {folder}")
    if done["movidos"]:
        print("pronto. Abra a MÊTIS: os projetos, as worktrees, as tarefas e o Brain já apontam para as pastas novas.")
    return 1 if done["falhas"] else 0


def _agent_command(home, args) -> int:
    """metis agente <claude|codex|nome-ou-id>: sessão nova na MÊTIS, com o pedido já entrando."""
    body: dict = {"cwd": os.path.abspath(os.path.expanduser(args.pasta or os.getcwd()))}
    if args.alvo in PROVIDERS:
        body["kind"] = args.alvo
    else:
        wanted = args.alvo.strip().casefold()
        agent = next((a for a in _core(home, "GET", "/agents") if a["id"] == args.alvo or a["name"].casefold() == wanted), None)
        if agent is None:
            raise CoreRefused(f"agente não encontrado: {args.alvo}. Use claude, codex ou o nome de um agente da MÊTIS.")
        body["kind"] = agent["cli"] if agent["cli"] in PROVIDERS else "shell"
        body["agent"] = agent["id"]
    if args.modelo:
        body["model"] = args.modelo
    if args.esforco:
        body["effort"] = args.esforco
    if args.titulo:
        body["title"] = args.titulo
    prompt = " ".join(args.pedido).strip()
    if prompt:
        body["prompt"] = prompt
    session = _core(home, "POST", "/sessions", body)
    if args.json:
        print(json.dumps({k: session.get(k) for k in ("id", "title", "kind", "status", "cwd", "agent")}, ensure_ascii=False))
        return 0
    print(f"{session['id']}  {session['title']}")
    return 0


def _print_accounts(store: AccountStore) -> None:
    for provider, entry in store.list().items():
        print(provider)
        for account in entry["accounts"]:
            mark = "●" if account["active"] else " "
            where = account["dir"] or "pasta padrão da CLI"
            print(f"  {mark} {account['name']:<16} {account['id']:<16} {where}")


def _announce_sprites(home, agent_ids: list[str]) -> None:
    """A repintura grava direto no disco; a janela aberta só sabe pelo aviso do núcleo. Reenviar a
    mesma sprite pela rota do núcleo (qualquer versão) não muda o arquivo e avisa a janela, que
    senão segue pedindo a tira de quadros que saiu e mostra o agente em branco."""
    try:
        info = json.loads((home / "runtime.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return
    for agent_id in agent_ids:
        try:
            png = (home / "agentes" / "sprites" / f"{agent_id}.png").read_bytes()
            request = urllib.request.Request(
                f"{info['url']}/agents/{urllib.parse.quote(agent_id)}/sprite",
                data=png,
                method="POST",
                headers={"X-Harness-Token": info["token"], "Content-Type": "image/png"},
            )
            urllib.request.urlopen(request, timeout=5)
        except (OSError, ValueError, KeyError):
            return


def _sprites_command(home, args) -> int:
    """`metis sprites repintar`: o GPT repinta, pelo Codex da conta ativa, a sprite de cada agente
    no estilo atual (o mesmo personagem, a partir da sprite antiga) e ela já vira a do agente. A
    antiga fica guardada em agentes/sprites/pixel-art/. Um agente por vez (até 6 min cada).
    `metis sprites poses` (v1.12.0): o GPT pinta as poses dos estados de cada agente a partir da
    sprite atual dele, e elas já viram as do agente (um desenho por agente)."""
    import asyncio
    import shutil

    from .sessions import clean_env
    from .sprites import paint_poses, repaint

    def codex_env() -> tuple[str | None, dict[str, str]]:
        store = AccountStore(home)
        return shutil.which("codex"), {**clean_env(), **store.env("codex", store.active("codex"))}

    if args.acao == "poses":
        results = asyncio.run(paint_poses(home, codex_env, args.agentes or None, args.pedido))
        done, empty = "com poses novas", "nenhum agente com sprite para pintar as poses."
    else:
        results = asyncio.run(repaint(home, codex_env, args.agentes or None))
        done, empty = "repintada(s)", "nenhum agente com sprite para repintar."
    if not results:
        print(empty)
        return 0
    failed = [agent for agent, status in results.items() if status != "ok"]
    _announce_sprites(home, [agent for agent, status in results.items() if status == "ok"])
    print(f"{len(results) - len(failed)} de {len(results)} {done}." + (f" Sem sucesso: {', '.join(failed)}." if failed else ""))
    return 1 if failed else 0


LAUNCH_STATES = {
    "lancando": "lançando",
    "publicar": "pronta, falta publicar",
    "publicada": "publicada",
    "erro": "parou",
    "nada": "nada a lançar",
}


def _launch_command(home, args) -> int:
    """v1.17.0: `metis lancar` (lancar.py). Roda aqui mesmo, sem depender do núcleo; no fim avisa
    o núcleo, se estiver de pé, para a janela e o sino ficarem sabendo."""
    from . import lancar, updates

    def show(state: dict) -> None:
        if args.json:
            print(json.dumps(state, ensure_ascii=False))
            return
        versao = state.get("versao") or "—"
        print(f"{versao} · {LAUNCH_STATES.get(state.get('estado', ''), state.get('estado') or 'nenhum lançamento ainda')}")
        for key, label in (("erro", "motivo"), ("push_erro", "push"), ("log", "registro")):
            if state.get(key):
                print(f"  {label}: {state[key]}")

    if args.ver:
        state = lancar.read_state(home)
        show(state or {"estado": ""})
        return 0
    try:
        if args.publicar:
            state = lancar.publish(home)
            _launch_tell_core(home)
            show(state)
            return 0 if state.get("estado") == "publicada" else 1
        repo = args.repo or updates.install_info(home)["repositorio"] or os.getcwd()
        if args.simular:
            found = lancar.plan(repo, versao=args.versao)
            if found is None:
                print("nada a lançar: nenhum commit novo que peça versão (feat, fix…) desde a última tag.")
                return 0
            if args.json:
                print(json.dumps(found.to_dict(), ensure_ascii=False))
                return 0
            print(f"{found.anterior or 'nenhuma'} → {found.versao} ({found.nivel}) · {found.repo}")
            print(f"{len(found.commits)} commit(s). Entrada do CHANGELOG (se ainda não houver uma para a {found.versao}):\n")
            print(found.entrada)
            return 0
        # Num terminal de agente o push fica para o Pedro, que aprova pelo botão do sino.
        do_push = args.push if args.push is not None else not os.environ.get("HARNESS_SESSION_ID")
        if not args.json:
            print(f"lançando a MÊTIS a partir de {updates.main_repo(repo) or repo}" + ("" if do_push else " (sem push: fica Publicar no sino)"), flush=True)
        state = lancar.launch(
            repo,
            home,
            versao=args.versao,
            origem="mao",
            do_push=do_push,
            checks=[] if args.sem_testes else None,
            on_step=None if args.json else (lambda st: print(f"· {st.get('passo')}", flush=True)),
        )
    except lancar.LaunchError as exc:
        print(str(exc), file=sys.stderr)
        return 1
    _launch_tell_core(home)
    show(state)
    return 0 if state.get("estado") in ("publicar", "publicada", "nada") else 1


PREP_STATES = {"preparando": "preparando em segundo plano", "pronta": "pronta", "erro": "com erro"}


def _prepare_command(home, args) -> int:
    """v1.18.0 (A3): `metis preparar` (preparar.py), aqui mesmo e à vista; no fim avisa o núcleo."""
    from . import preparar, updates

    def show(state: dict) -> None:
        if args.json:
            print(json.dumps(state, ensure_ascii=False))
            return
        print(f"{state.get('versao') or '—'} · {PREP_STATES.get(state.get('estado', ''), state.get('estado') or 'nenhuma preparação ainda')}")
        for key, label in (("erro", "motivo"), ("app", "app"), ("log", "registro")):
            if state.get(key):
                print(f"  {label}: {state[key]}")

    if args.ver:
        show(preparar.read_state(home) or {"estado": ""})
        return 0
    info = updates.check(home, fetch=not args.versao)
    repo = args.repo or info["repositorio"]
    tag = args.versao or info["nova"] or ""
    if not repo:
        print("não achei o repositório da MÊTIS.", file=sys.stderr)
        return 1
    if not tag:
        print("não há versão nova para preparar." if info["instalada"] else "a MÊTIS de desenvolvimento não prepara versão: diga qual (metis preparar vX.Y.Z).",
              file=sys.stderr)  # fmt: skip
        return 1
    if not updates.version_key(tag) or tag not in updates.tags(repo):
        print(f"versão não encontrada no repositório: {tag}", file=sys.stderr)
        return 1
    try:
        state = preparar.prepare(home, repo, tag, on_step=None if args.json else (lambda st: print(f"· {st.get('passo')}", flush=True)))
    except preparar.PrepError as exc:
        print(str(exc), file=sys.stderr)
        return 1
    if state is None:
        print("outra montagem da MÊTIS está rodando: tente de novo quando ela terminar.", file=sys.stderr)
        return 1
    try:
        _core(home, "POST", "/sistema/preparo/avisar", {})
    except (CoreRefused, OSError, ValueError, KeyError):
        pass  # sem núcleo de pé: a janela lê o estado quando abrir
    show(state)
    return 0 if state.get("estado") == "pronta" else 1


def _launch_tell_core(home) -> None:
    try:
        _core(home, "POST", "/sistema/lancamento/avisar", {})
    except (CoreRefused, OSError, ValueError, KeyError):
        pass  # sem núcleo de pé: a janela lê o estado quando abrir


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="metis", description="Contas, navegador, Brain, tarefas e lembretes da MÊTIS.")
    parser.add_argument("--json", action="store_true", help="saída em JSON (contas, brain buscar, tarefas, sessões, automações, worktree, agente)")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("contas", help="lista as contas e qual está ativa")
    switch = sub.add_parser("switch", help="troca a conta ativa de uma CLI")
    switch.add_argument("provider", choices=PROVIDERS)
    switch.add_argument("conta")
    login = sub.add_parser("login", help="cria uma conta e abre o login oficial neste terminal")
    login.add_argument("provider", choices=PROVIDERS)
    login.add_argument("nome")
    web = sub.add_parser("web", help="abre uma aba do navegador da MÊTIS")
    web.add_argument("endereco", nargs="?", default="", help="endereço ou porta (ex.: 5173, localhost:3000, exemplo.com)")
    brain = sub.add_parser("brain", help="busca, leitura e precedentes do Brain")
    brain.add_argument("acao", choices=("buscar", "ler", "precedentes", "conflitos", "sugestoes", "mcp", "contexto"))
    brain.add_argument("termos", nargs="*")
    brain.add_argument("--tipo", default="", help="decisao, incidente, aprendizado, entrega, projeto (vírgula para vários)")
    brain.add_argument("--projeto", default="")
    brain.add_argument("--limite", type=int, default=12)
    tasks = sub.add_parser("tarefas", help="as Próximas ações do projeto desta pasta")
    tasks.add_argument("--projeto", default="")
    tasks.add_argument("--todas", action="store_true", help="mostra também as concluídas")
    task = sub.add_parser("tarefa", help="cria ou move uma tarefa do kanban")
    task.add_argument("acao", choices=("nova", "mover"))
    task.add_argument("resto", nargs="+", help='nova: "texto"; mover: <id> <estado>')
    task.add_argument("--projeto", default="")
    task.add_argument("--estado", default="pendente", help="estado inicial de uma tarefa nova")
    task.add_argument("--descricao", default="", help="nova: Markdown do corpo do cartão")
    task.add_argument("--prioridade", default="", help="nova: urgente, alta, media, normal, baixa ou minima")
    task.add_argument("--inicio", default="", help="nova: data de início, AAAA-MM-DD")
    task.add_argument("--entrega", default="", help="nova: prazo, AAAA-MM-DD")
    task.add_argument("--rotulo", action="append", default=[], help="nova: rótulo sem o # (repetível)")
    task.add_argument("--subtarefa", action="append", default=[], help="nova: etapa, na ordem (repetível)")
    lote = sub.add_parser("lote", help="o lote da coluna Auto: ver, histórico, marcar uma integração, concluir")
    lote.add_argument("acao", choices=("ver", "historico", "marcar", "concluir"))
    lote.add_argument("resto", nargs="*", help="ver: [lote]; historico: nada; marcar: <lote> <tarefa> integrada|conflito; concluir: <lote>")
    lote.add_argument("--nota", default="", help="marcar: o porquê (obrigatório no conflito)")
    notion = sub.add_parser("notion", help="o kanban ligado ao Notion: ver, ligar e desligar um projeto")
    notion.add_argument("acao", choices=("ver", "ligar", "desligar"))
    notion.add_argument("projeto", nargs="?", default="")
    notion.add_argument("--conta", default="notion-pessoal", help="ligar: id da conta em Conectores")
    notion.add_argument("--pagina", default="", help="ligar: endereço da página do projeto no Notion")
    notion.add_argument("--banco", default="", help="ligar: id da fonte de dados das tarefas (collection://…)")
    notion.add_argument("--visao", default="", help="ligar: a visão sem filtro do banco, que a MÊTIS lê (view://…)")
    notion.add_argument("--contexto", default="", help="ligar: o Contexto das tarefas novas (ex.: Seller Pro)")
    reminder = sub.add_parser("lembrete", help="agenda um lembrete no Slack (toca no iPhone)")
    reminder.add_argument("texto")
    reminder.add_argument("quando", nargs="+", help="ex.: sexta 9h, amanhã 14:30, em 20 min, 13/11 9h")
    reminder.add_argument("--conta", default="", help="id da conta do Slack (padrão: a de lembretes)")
    sub.add_parser("desligar", help="desliga o núcleo da MÊTIS (fecha os terminais dos agentes)")
    sub.add_parser("sessoes", help="os terminais abertos na MÊTIS")
    one = sub.add_parser("sessao", help="lê ou escreve num terminal da MÊTIS")
    one.add_argument("acao", choices=("ler", "escrever"))
    one.add_argument("id")
    one.add_argument("texto", nargs="*")
    sub.add_parser("automacoes", help="as automações, com estado e a última execução")
    run = sub.add_parser("rodar", help="roda a versão publicada de uma automação agora")
    run.add_argument("automacao", nargs="+", help="id ou nome da automação")
    worktree = sub.add_parser("worktree", help="cria uma worktree num projeto da MÊTIS")
    worktree.add_argument("acao", choices=("nova",))
    worktree.add_argument("projeto", help="id ou nome do projeto")
    worktree.add_argument("nome", nargs="?", default="", help="nome da worktree (vira a branch; com --branch é opcional)")
    start = worktree.add_mutually_exclusive_group()
    start.add_argument("--base", default="", help="branch, tag ou commit de partida (padrão: o atual)")
    start.add_argument("--branch", default="", help="abre um branch que já existe (local ou origin/…) em vez de criar um")
    start.add_argument("--commit", default="", help="branch novo com o nome, a partir deste commit")
    worktree.add_argument("--sem-env", action="store_true", help="não copia os .env do projeto")
    folders = sub.add_parser("projetos", help="pastas dos projetos da MÊTIS")
    folders.add_argument("acao", choices=("migrar",))
    folders.add_argument("--aplicar", action="store_true", help="move de verdade (com a MÊTIS desligada)")
    agent = sub.add_parser("agente", help="abre o Claude, o Codex ou um agente da MÊTIS num terminal")
    agent.add_argument("alvo", help="claude, codex ou o nome (ou id) de um agente")
    agent.add_argument("pedido", nargs="*", help="o que pedir ao agente (opcional)")
    agent.add_argument("--pasta", default="", help="pasta da sessão (padrão: a atual)")
    agent.add_argument("--modelo", default="", help="modelo só desta sessão")
    agent.add_argument("--esforco", default="", choices=("", "low", "medium", "high", "xhigh", "max", "ultra"), help="força do raciocínio (ultra: só no Codex)")
    agent.add_argument("--titulo", default="", help="título da aba")
    sprites = sub.add_parser("sprites", help="repinta as sprites dos agentes no estilo atual ou pinta as poses dos estados")
    sprites.add_argument("acao", choices=("repintar", "poses"))
    sprites.add_argument("agentes", nargs="*", help="ids dos agentes (padrão: todos que têm sprite)")
    sprites.add_argument("--pedido", default="", help="poses: o que pedir a mais ao GPT nas poses")
    sub.add_parser("versao", help="a versão em uso e se há uma nova")
    upgrade = sub.add_parser("atualizar", help="instala a versão nova da MÊTIS neste terminal")
    upgrade.add_argument("versao", nargs="?", default="", help="ex.: v0.9.5 (padrão: a mais nova)")
    prep = sub.add_parser("preparar", help="monta e testa a versão nova sem instalar (tenta de novo a que ficou com erro)")
    prep.add_argument("versao", nargs="?", default="", help="ex.: v1.18.0 (padrão: a nova)")
    prep.add_argument("--repo", default="", help="o repositório da MÊTIS (padrão: o que a MÊTIS guarda)")
    prep.add_argument("--ver", action="store_true", help="só mostra a última preparação")
    launch = sub.add_parser("lancar", help="lança a versão nova da MÊTIS (versão, CHANGELOG, tag e push)")
    launch.add_argument("--versao", default="", help="a versão, ex.: v1.18.0 (padrão: pelos commits desde a última tag)")
    launch.add_argument("--repo", default="", help="o repositório da MÊTIS (padrão: o que a MÊTIS guarda)")
    push_choice = launch.add_mutually_exclusive_group()
    push_choice.add_argument("--push", dest="push", action="store_true", default=None, help="faz o push mesmo num terminal de agente")
    push_choice.add_argument("--sem-push", dest="push", action="store_false", help="deixa pronta e o sino mostra Publicar vX")
    launch.add_argument("--sem-testes", action="store_true", help="não roda a suíte do núcleo (o main fica sem conferir)")
    what = launch.add_mutually_exclusive_group()
    what.add_argument("--simular", action="store_true", help="só mostra a versão e a entrada do CHANGELOG, sem mexer em nada")
    what.add_argument("--publicar", action="store_true", help="faz o push da versão que ficou pronta")
    what.add_argument("--ver", action="store_true", help="o último lançamento")
    args = parser.parse_args(argv)

    home = load_settings().home

    if args.command == "lancar":
        return _launch_command(home, args)

    if args.command == "preparar":
        return _prepare_command(home, args)

    if args.command in ("versao", "atualizar"):
        from . import preparar, updates

        info = updates.check(home, fetch=True)
        if args.command == "versao":
            if args.json:
                print(json.dumps(info, ensure_ascii=False))
                return 0
            where = f"instalada ({info['tag']})" if info["instalada"] else f"de desenvolvimento, em {info['pasta']}"
            print(f"MÊTIS v{info['versao']} · {where}")
            if info["nova"]:
                prep = preparar.for_tag(home, info["nova"])
                estado = PREP_STATES.get((prep or {}).get("estado", ""), "ainda não preparada")
                print(f"versão nova: {info['nova']} · {estado} (metis atualizar)")
                if prep and prep.get("estado") == "erro":
                    print(f"  motivo: {prep.get('erro')}\n  registro: {prep.get('log')}")
            elif info["instalada"]:
                print("é a mais nova.")
            return 0
        if not info["repositorio"]:
            print("não achei o repositório da MÊTIS para buscar a versão nova.", file=sys.stderr)
            return 1
        prep = preparar.for_tag(home, info["ultima"])
        if not args.versao and prep and prep.get("estado") == "erro":
            # A3: a versão que ficou com erro na preparação não é oferecida.
            print(f"a {info['ultima']} ficou com erro na preparação: {prep.get('erro')}\n"
                  f"registro: {prep.get('log')}\n"
                  f"para tentar de novo: metis preparar · para instalar assim mesmo: metis atualizar {info['ultima']}", file=sys.stderr)  # fmt: skip
            return 1
        tag = args.versao or info["ultima"] or ""
        if not updates.version_key(tag) or tag not in updates.tags(info["repositorio"]):
            print(f"versão não encontrada no repositório: {tag or '(nenhuma tag v*)'}", file=sys.stderr)
            return 1
        command = updates.update_command(info["repositorio"], tag)
        os.execvp("sh", ["sh", "-c", command])

    if args.command in ("sessoes", "sessao"):
        try:
            if args.command == "sessoes":
                items = _core(home, "GET", "/sessions")
                if args.json:
                    print(json.dumps([{k: s.get(k) for k in ("id", "title", "kind", "status", "cwd", "agent", "tag")} for s in items], ensure_ascii=False))
                for s in [] if args.json else items:
                    print(f"{s['id']}  {s['kind']:6s} {s['status']:8s} {s['title']}  ({s['cwd']})")
                return 0
            if args.acao == "ler":
                glance = _core(home, "GET", f"/sessions/{args.id}/resumo")
                if args.json:
                    print(json.dumps(glance, ensure_ascii=False))
                    return 0
                for m in glance["ultimas"]:
                    print(f"{'você' if m['role'] == 'voce' else 'agente'}: {m['text']}")
                print("\n".join(glance["linhas"]))
                return 0
            text = " ".join(args.texto).strip()
            if not text:
                print("diga o texto: metis sessao escrever <id> \"texto\"", file=sys.stderr)
                return 1
            _core(home, "POST", f"/sessions/{args.id}/mensagem", {"texto": text})
            print("enviado.")
            return 0
        except CoreRefused as exc:
            print(str(exc), file=sys.stderr)
            return 1
        except (OSError, ValueError, KeyError) as exc:
            print(f"a MÊTIS não respondeu ({exc}). O app está aberto?", file=sys.stderr)
            return 1

    if args.command == "projetos":
        return _projects_command(home, args)

    if args.command == "sprites":
        return _sprites_command(home, args)

    if args.command == "desligar":
        try:
            done = _core(home, "POST", "/desligar", {})
        except (CoreRefused, OSError, ValueError, KeyError) as exc:
            print(f"a MÊTIS não respondeu ({exc}): já está desligada?", file=sys.stderr)
            return 1
        print(f"desligando a MÊTIS ({done['fechando']} terminal(is) fechando).")
        return 0

    if args.command in ("automacoes", "rodar"):
        try:
            items = _core(home, "GET", "/automacoes")
            if args.command == "automacoes":
                if args.json:
                    print(json.dumps(items, ensure_ascii=False))
                    return 0
                for item in items:
                    last = item.get("ultima") or {}
                    state = "ativa" if item.get("ativa") else ("publicada" if item.get("publicada") else "rascunho")
                    print(f"⚙️ {item['nome']}  ({item['id']} · {state}{' · v' + str(item['publicada']) if item.get('publicada') else ''})"
                          + (f"  última: {last.get('status')}" if last else ""))
                if not items:
                    print("nenhuma automação ainda: crie na tela de Automações.")
                return 0
            wanted = " ".join(args.automacao).strip().lower()
            match = next((i for i in items if i["id"] == wanted or i["nome"].lower() == wanted), None)
            if match is None:
                print(f"automação não encontrada: {wanted}. Veja `metis automacoes`.", file=sys.stderr)
                return 1
            done = _core(home, "POST", f"/automacoes/{match['id']}/rodar", {})
            print(f"rodando {match['nome']} (execução #{done['execucao']}); acompanhe em Automações → Execuções.")
            return 0
        except CoreRefused as exc:
            print(str(exc), file=sys.stderr)
            return 1
        except (OSError, ValueError, KeyError) as exc:
            print(f"a MÊTIS não respondeu ({exc}). O app está aberto?", file=sys.stderr)
            return 1

    if args.command in ("worktree", "agente"):
        try:
            return _worktree_command(home, args) if args.command == "worktree" else _agent_command(home, args)
        except CoreRefused as exc:
            print(str(exc), file=sys.stderr)
            return 1
        except (OSError, ValueError, KeyError) as exc:
            print(f"a MÊTIS não respondeu ({exc}). O app está aberto?", file=sys.stderr)
            return 1

    if args.command == "lembrete":
        try:
            done = _core(home, "POST", "/lembretes", {"texto": args.texto, "quando": " ".join(args.quando), "conta": args.conta})
        except CoreRefused as exc:
            print(str(exc), file=sys.stderr)
            return 1
        except (OSError, ValueError, KeyError) as exc:
            print(f"a MÊTIS não respondeu ({exc}). O app está aberto?", file=sys.stderr)
            return 1
        print(done["message"])
        return 0

    if args.command == "brain" and args.acao in ("mcp", "contexto"):
        # Sem o núcleo: funcionam com a MÊTIS fechada (brain_mcp.py).
        from .brain_mcp import StdioServer, session_hook

        settings = load_settings()
        if args.acao == "mcp":
            StdioServer(settings).serve()
            return 0
        try:
            payload = json.loads(sys.stdin.read() or "{}") if not sys.stdin.isatty() else {}
        except ValueError:
            payload = {}
        try:
            text = session_hook(settings, payload if isinstance(payload, dict) else {})
        except Exception:  # hook nunca trava o início da sessão
            text = ""
        if text:
            print(text)
        return 0

    if args.command in ("brain", "tarefas", "tarefa", "lote", "notion"):
        try:
            if args.command == "lote":
                return _lote_command(home, args)
            if args.command == "notion":
                return _notion_command(home, args)
            return _brain_command(home, args) if args.command == "brain" else _tasks_command(home, args)
        except CoreRefused as exc:
            print(str(exc), file=sys.stderr)
            return 1
        except (OSError, ValueError, KeyError) as exc:
            print(f"a MÊTIS não respondeu ({exc}). O app está aberto?", file=sys.stderr)
            return 1

    if args.command == "web":
        url = web_url(args.endereco)
        try:
            _core_post(home, "/ui/web", {"url": url, "cwd": os.getcwd()})
        except (OSError, ValueError, KeyError) as exc:
            print(f"a MÊTIS não respondeu ({exc}). O app está aberto?", file=sys.stderr)
            return 1
        print(f"aberto na MÊTIS: {url or 'aba em branco'}")
        return 0

    store = AccountStore(home)

    if args.command == "contas":
        if args.json:
            print(json.dumps(store.list(), ensure_ascii=False))
            return 0
        _print_accounts(store)
        return 0

    if args.command == "switch":
        try:
            account = store.find(args.provider, args.conta)
        except UnknownAccount:
            print(f"conta não encontrada: {args.conta}. Veja `metis contas`.", file=sys.stderr)
            return 1
        store.activate(args.provider, account.id)
        _notify_core(home)
        print(f"{args.provider}: agora usando a conta {account.name}")
        return 0

    try:
        account = store.find(args.provider, args.nome)
    except UnknownAccount:
        account = store.add(args.provider, args.nome)
        _notify_core(home)
    executable = shutil.which(args.provider)
    if not executable:
        print(f"{args.provider} não encontrado no PATH", file=sys.stderr)
        return 1
    if not account.dir:
        print("a conta padrão usa o login de sempre da CLI; nada a fazer.")
        return 0
    env = {**os.environ, ENV_VAR[args.provider]: account.dir}
    argv_login = [executable] if args.provider == "claude" else [executable, "login"]
    print(f"Abrindo o login oficial do {args.provider} para a conta {account.name} ({account.dir})…", flush=True)
    os.execvpe(executable, argv_login, env)
    return 0  # não chega aqui


if __name__ == "__main__":
    raise SystemExit(main())
