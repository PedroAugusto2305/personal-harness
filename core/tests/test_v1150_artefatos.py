"""v1.15.0: o visualizador de artefatos mostra a cópia local do que os agentes publicaram.

A cópia sai dos transcripts do Claude Code: publish_version (o HTML no pedido), publish_files
(os arquivos do disco), edit_version (as trocas sobre a cópia) e read_artifact lido inteiro. Só
conta chamada com resultado sem erro. Os arquivos saem pela chave do artefato, sem o token, com
CSP sandbox, e nada fora da pasta do artefato sai.
"""

import json
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from harness_core.app import create_app
from harness_core.artefatos import ArtifactStore

from .conftest import TOKEN

AUTH = {"X-Harness-Token": TOKEN}


def use(ident: str, tool: str, entrada: dict, cwd: str = "/projeto") -> dict:
    return {"cwd": cwd, "timestamp": "2026-12-09T10:00:00Z", "message": {"content": [{"type": "tool_use", "id": ident, "name": f"mcp__claude-artifacts__{tool}", "input": entrada}]}}


def result(ident: str, content, error: bool = False) -> dict:
    block = {"type": "tool_result", "tool_use_id": ident, "content": content}
    if error:
        block["is_error"] = True
    return {"message": {"content": [block]}}


def summary(slug: str, link: str, version: str = "v1", **extra) -> str:
    return json.dumps({"slug": slug, "url": f"https://claude.ai/artifact/{link}", "version": version, "updated_at": "2026-12-09T10:00:00Z", **extra}) + " texto depois"


def write(path: Path, rows: list[dict], append: bool = False) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a" if append else "w", encoding="utf-8") as handle:
        for row in rows:
            handle.write(json.dumps(row) + "\n")


@pytest.fixture
def bed(tmp_path):
    claude = tmp_path / "claude"
    transcript = claude / "projects" / "-projeto" / "sessao.jsonl"
    store = ArtifactStore(tmp_path / "home", lambda: [claude])
    return store, transcript, tmp_path


def test_publicar_editar_e_ler_viram_copia_local(bed):
    store, transcript, tmp = bed
    page = tmp / "pagina.html"
    page.write_text("<html><head><title>Do disco</title></head><body>oi</body></html>", encoding="utf-8")
    write(
        transcript,
        [
            use("a", "publish_version", {"title": "Relatório", "content": "<html><title>Relatório</title><p>um</p></html>"}),
            result("a", [{"type": "text", "text": summary("uuid-1", "AbcDef123456")}]),
            use("b", "edit_version", {"slug": "uuid-1", "base_version": "v1", "edits": [{"old_text": "<p>um</p>", "new_text": "<p>dois</p>"}]}),
            result("b", summary("uuid-1", "AbcDef123456", "v2")),
            use("c", "publish_files", {"title": "Painel", "files": [{"as": "index.html", "path": str(page)}, {"as": "css/a.css", "path": "/nao/existe.css"}, {"as": "../fora.html", "path": str(page)}]}),
        ],
    )
    assert store.scan() == 2
    # O resultado do publish_files chega depois, noutra leitura: o pedido esperou por ele.
    write(transcript, [result("c", summary("uuid-2", "Zzz999888777"))], append=True)
    assert store.scan() == 1

    items = {item["id"]: item for item in store.list()}
    um = items["AbcDef123456"]
    assert um["titulo"] == "Relatório" and um["versao"] == "v2" and um["slug"] == "uuid-1" and um["pronto"]
    assert store.file(um["chave"], "index.html").read_text(encoding="utf-8") == "<html><title>Relatório</title><p>dois</p></html>"
    dois = items["Zzz999888777"]
    assert dois["arquivos"] == ["index.html"] and dois["faltando"] == ["css/a.css"] and dois["titulo"] == "Painel"
    assert dois["cwd"] == "/projeto" and dois["url"] == "https://claude.ai/artifact/Zzz999888777"
    # A conversa que publicou: é ao lado do terminal dela que a MÊTIS abre o artefato.
    assert um["transcript"] == str(transcript) and dois["transcript"] == str(transcript)


def test_artefato_de_subagente_conta_como_da_sessao_principal(bed):
    store, transcript, _tmp = bed
    sub = transcript.parent / "sessao" / "subagents" / "agent-1.jsonl"
    write(sub, [use("a", "publish_version", {"content": "<title>Sub</title>"}), result("a", summary("uuid-5", "Sub123456789"))])
    store.scan()
    (item,) = store.list()
    assert item["transcript"] == str(transcript)


def test_erro_edicao_que_nao_casa_e_leitura_parcial(bed):
    store, transcript, _tmp = bed
    write(
        transcript,
        [
            use("a", "publish_version", {"content": "<html><title>Base</title>x</html>"}),
            result("a", "deu erro", error=True),
            use("b", "publish_version", {"content": "<html><title>Base</title>x</html>"}),
            result("b", summary("uuid-1", "AbcDef123456")),
            use("c", "edit_version", {"slug": "uuid-1", "edits": [{"old_text": "nao existe", "new_text": "y"}]}),
            result("c", summary("uuid-1", "AbcDef123456", "v2")),
            use("d", "read_artifact", {"slug": "AbcDef123456", "limit": 50}),
            result("d", json.dumps({"slug": "uuid-1", "next_offset": 51}) + "\n<untrusted-document-ab12>parte</untrusted-document-ab12>"),
        ],
    )
    store.scan()
    (item,) = store.list()
    assert item["titulo"] == "Base" and item["desatualizado"] is True
    assert "parte" not in store.file(item["chave"], "").read_text(encoding="utf-8")


def test_read_artifact_inteiro_traz_o_documento(bed):
    store, transcript, _tmp = bed
    tag = "untrusted-document-9f9f"
    text = json.dumps({"slug": "uuid-9", "url": "https://claude.ai/artifact/Lido1234567", "title": f"<{tag}>Checklist</{tag}>", "version": "v7"})
    text += f"\n<{tag}>\n<!DOCTYPE html><title>Checklist</title><p>ok</p></{tag}>\nIMPORTANT: fim"
    write(transcript, [use("a", "read_artifact", {"slug": "Lido1234567"}), result("a", [{"type": "text", "text": text}])])
    store.scan()
    (item,) = store.list()
    assert item["id"] == "Lido1234567" and item["titulo"] == "Checklist" and item["origem"] == "lido"
    assert store.file(item["chave"], "index.html").read_text(encoding="utf-8") == "<!DOCTYPE html><title>Checklist</title><p>ok</p>"


def test_rotas_listam_e_servem_isolado_sem_token(settings, accounts, tmp_path):
    claude = tmp_path / "homes" / "claude"
    transcript = claude / "projects" / "-p" / "s.jsonl"
    write(transcript, [use("a", "publish_version", {"content": "<html><title>T</title>oi</html>"}), result("a", summary("uuid-1", "AbcDef123456"))])
    app = create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False, run_scheduler=False)
    app.state.cli_homes = {"claude": claude, "codex": tmp_path / "homes" / "codex"}
    with TestClient(app) as client:
        assert client.get("/artefatos").status_code == 401
        body = client.get("/artefatos?atualizar=true", headers=AUTH).json()
        (item,) = body["itens"]
        page = client.get(f"/artefatos/ver/{item['chave']}/index.html")
        assert page.status_code == 200 and "oi" in page.text
        assert page.headers["content-security-policy"].startswith("sandbox allow-scripts")
        assert "allow-same-origin" not in page.headers["content-security-policy"]
        assert client.get(f"/artefatos/ver/{item['chave']}/").status_code == 200
        assert client.get("/artefatos/ver/chave-errada/index.html").status_code == 404
        assert client.get(f"/artefatos/ver/{item['chave']}/..%2Findice.json").status_code == 404
        assert client.delete(f"/artefatos/{item['id']}", headers=AUTH).json() == {"ok": True}
        assert client.get("/artefatos", headers=AUTH).json()["itens"] == []
