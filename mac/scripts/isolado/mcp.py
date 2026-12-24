"""Um servidor MCP de mentira por stdio, para a tela de Conectores: responde às ferramentas de um rastreador de tarefas."""

import json
import sys

LER, ESCREVER = {"readOnlyHint": True}, {"readOnlyHint": False}
FERRAMENTAS = [
    ("list_issues", "Lista as tarefas, com filtro por time, estado e responsável.", LER),
    ("get_issue", "Abre uma tarefa com a descrição, os comentários e os anexos.", LER),
    ("create_issue", "Cria uma tarefa num time.", ESCREVER),
    ("update_issue", "Muda o estado, o responsável ou o prazo de uma tarefa.", ESCREVER),
    ("list_comments", "Lê os comentários de uma tarefa.", LER),
    ("create_comment", "Comenta numa tarefa.", ESCREVER),
    ("list_projects", "Lista os projetos do workspace.", LER),
    ("save_project", "Cria ou muda um projeto.", ESCREVER),
    ("list_cycles", "Lista os ciclos de um time.", LER),
    ("list_teams", "Lista os times.", LER),
    ("list_users", "Lista as pessoas do workspace.", LER),
    ("search_documentation", "Busca na documentação.", LER),
    ("list_labels", "Lista os rótulos.", LER),
    ("create_label", "Cria um rótulo.", ESCREVER),
]

for linha in sys.stdin:
    try:
        pedido = json.loads(linha)
    except ValueError:
        continue
    if "id" not in pedido:
        continue
    metodo, p = pedido.get("method"), pedido.get("params") or {}
    if metodo == "initialize":
        r = {"protocolVersion": p.get("protocolVersion"), "capabilities": {"tools": {}}, "serverInfo": {"name": "linear", "version": "1"}}
    elif metodo == "tools/list":
        r = {"tools": [{"name": n, "description": d, "inputSchema": {"type": "object"}, "annotations": a} for n, d, a in FERRAMENTAS]}
    else:
        r = {"content": [{"type": "text", "text": "feito"}]}
    print(json.dumps({"jsonrpc": "2.0", "id": pedido["id"], "result": r}), flush=True)
