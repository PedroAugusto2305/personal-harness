"""Sprites por prompt: o GPT pinta pelo Codex, sempre no modelo do Pedro (arte pintada no estilo
de League of Legends desde a v1.11.0), e a MÊTIS tira o fundo e enquadra, sem pixelizar."""

import asyncio
import io
import os
import time
from pathlib import Path

import numpy as np
import pytest
from fastapi.testclient import TestClient
from PIL import Image, ImageDraw, ImageFilter

from harness_core.app import create_app
from harness_core.agents import POSES
from harness_core.sprites import (
    MODEL,
    SIZE,
    build_pose_prompt,
    build_prompt,
    codex_error,
    cutout,
    model_image,
    old_sprite_reference,
    paint_poses,
    pick_generated,
    pose_cells,
    repaint,
)

from .conftest import TOKEN

AUTH = {"X-Harness-Token": TOKEN}
MAGENTA = (255, 0, 255)


def fake_painting(background=MAGENTA + (255,), size=(1024, 1536)) -> bytes:
    """Imitação do que o gerador devolve no estilo pintado: um personagem com degradês e borda
    suave (sem grade de pixels), em pé no meio de um fundo liso ou transparente, retrato 2:3."""
    w, h = size
    img = Image.new("RGBA", size, background)
    draw = ImageDraw.Draw(img)
    # Corpo (toga) com degradê, cabeça grande, pernas e um pergaminho.
    for i in range(360):
        shade = 120 + i // 4
        draw.line([(w // 2 - 140 + i // 6, 620 + i), (w // 2 + 140 - i // 6, 620 + i)], fill=(40, shade, 60, 255))
    draw.ellipse([w // 2 - 170, 260, w // 2 + 170, 620], fill=(232, 190, 150, 255))
    draw.rectangle([w // 2 - 70, 980, w // 2 - 20, 1380], fill=(200, 160, 120, 255))
    draw.rectangle([w // 2 + 20, 980, w // 2 + 70, 1380], fill=(200, 160, 120, 255))
    draw.rectangle([w // 2 + 120, 700, w // 2 + 200, 860], fill=(236, 222, 190, 255))
    img = img.filter(ImageFilter.GaussianBlur(2.5))
    if background[3] == 0:  # o desfoque não pode pintar o fundo transparente de outra cor
        arr = np.asarray(img).copy()
        arr[arr[..., 3] == 0] = 0
        img = Image.fromarray(arr, "RGBA")
    out = io.BytesIO()
    img.save(out, format="PNG")
    return out.getvalue()


def test_prompt_follows_the_painted_model_uses_gpt_and_keeps_the_request():
    prompt = build_prompt("cabelo ruivo, segura uma lira dourada", "Aurora", "Coach de Estudo", "#AF52DE", editing=False)
    assert "STYLE REFERENCE" in prompt and "League of Legends" in prompt and "painterly" in prompt
    assert "no pixel art" in prompt and "no visible pixel grid" in prompt
    assert "fully transparent" in prompt and "#FF00FF" in prompt
    assert "$imagegen" in prompt and "Never draw the image with code" in prompt
    assert "Do NOT copy the reference character" in prompt and "dark painted background" in prompt
    assert "stand at its station in the Temple of Metis" in prompt and "both feet visible" in prompt
    assert "office" not in prompt
    # Um quadro só: a folha 2 × 2 do estilo antigo saiu.
    assert "One single character only" in prompt and "sprite sheet, no extra poses" in prompt
    assert "2x2" not in prompt and "pixelization" not in prompt
    assert "Greek or Roman" in prompt and "symbolizes the character's role" in prompt
    assert "do not resize" in prompt
    assert "#AF52DE" in prompt and "Aurora" in prompt and "Coach de Estudo" in prompt
    assert "cabelo ruivo, segura uma lira dourada" in prompt
    assert prompt.rstrip().endswith("describing the sprite.")
    edit = build_prompt("elmo mais dourado", "Aurora", "", "#AF52DE", editing=True)
    assert "second attached image" in edit and "painted style" in edit and "STYLE REFERENCE" in edit
    again = build_prompt("x", "Aurora", "", "#AF52DE", editing=False, restyle=True)
    assert "OLD sprite" in again and "Repaint the SAME character" in again and "keep its identity" in again


def test_model_is_the_painted_reference_and_can_be_replaced(tmp_path):
    model = Image.open(MODEL)
    assert MODEL.is_file() and model.size == (1024, 1024)
    assert model_image(tmp_path) == MODEL
    custom = tmp_path / "agentes" / "sprites" / "modelo.png"
    custom.parent.mkdir(parents=True)
    custom.write_bytes(MODEL.read_bytes())
    assert model_image(tmp_path) == custom


def test_cutout_removes_the_flat_background_with_soft_edges_and_no_halo():
    out = Image.open(io.BytesIO(cutout(fake_painting())))
    assert out.size == (SIZE, SIZE) and out.mode == "RGBA"
    a = np.asarray(out)
    alpha = a[..., 3]
    assert alpha[0, 0] == 0 and alpha[0, -1] == 0  # o fundo virou transparente
    # Borda suave (meio transparente), não serrilhada como a pixel art.
    assert ((alpha > 0) & (alpha < 255)).sum() > 500
    # Sem halo do fundo: o contorno não puxa para o magenta.
    edge = a[(alpha > 40) & (alpha < 255)][:, :3].astype(int)
    magenta = (edge[:, 0] > 200) & (edge[:, 2] > 200) & (edge[:, 1] < 90)
    assert magenta.mean() < 0.02
    # Muitas cores (pintura), não uma paleta curta.
    assert len({tuple(p) for p in a[alpha == 255][:, :3]}) > 200
    # Apoiado no chão, centrado, com uma folga no alto para a respiração.
    ys, xs = np.nonzero(alpha > 24)
    assert ys.max() == SIZE - 1 and ys.min() >= int(SIZE * 0.02)
    assert abs((xs.min() + xs.max()) / 2 - SIZE / 2) < SIZE * 0.08


def test_cutout_keeps_the_generator_transparency():
    out = Image.open(io.BytesIO(cutout(fake_painting(background=(0, 0, 0, 0)))))
    alpha = np.asarray(out)[..., 3]
    assert out.size == (SIZE, SIZE) and alpha[0, 0] == 0 and alpha[SIZE - 1, SIZE // 2 - 40] > 0


def test_cutout_refuses_a_painted_scenery_instead_of_ruining_the_character():
    rng = np.random.default_rng(1)
    noisy = rng.integers(0, 255, size=(600, 400, 3), dtype=np.uint8)
    png = io.BytesIO()
    Image.fromarray(noisy, "RGB").save(png, format="PNG")
    with pytest.raises(ValueError, match="cenário"):
        cutout(png.getvalue())


def test_old_sprite_reference_scales_the_pixel_art_without_blur():
    small = Image.new("RGBA", (40, 40), (0, 0, 0, 0))
    ImageDraw.Draw(small).rectangle([10, 5, 29, 39], fill=(200, 30, 30, 255))
    png = io.BytesIO()
    small.save(png, format="PNG")
    big = Image.open(io.BytesIO(old_sprite_reference(png.getvalue())))
    assert big.size == (768, 768) and big.mode == "RGB"
    colors = {big.getpixel((x, 400)) for x in range(768)}
    assert colors <= {(200, 30, 30), (236, 232, 224)}  # vizinho mais próximo: sem cor borrada


def wait_job(client, job_id: str, timeout: float = 20) -> dict:
    deadline = time.time() + timeout
    while time.time() < deadline:
        job = client.get(f"/sprites/jobs/{job_id}", headers=AUTH).json()
        if job["status"] != "running":
            return job
        time.sleep(0.1)
    raise AssertionError("o trabalho não terminou")


def fake_codex(bin_dir: Path, record: Path, fixture: Path, codex_home: Path, generate: bool = True) -> None:
    """Codex de mentira: grava os argumentos, põe a "imagem do GPT" onde o Codex guarda e responde."""
    bin_dir.mkdir(exist_ok=True)
    fake = bin_dir / "codex"
    lines = [
        "#!/bin/sh",
        f'printf "%s\\n" "$@" > "{record}"',
        'out=""; dir=""',
        'while [ $# -gt 0 ]; do case "$1" in -C) dir="$2"; shift;; -o) out="$2"; shift;; esac; shift; done',
        f'cp "{fixture}" "$dir/sprite.png"',
        'printf "Guerreira com elmo coríntio." > "$out"',
    ]
    if generate:
        lines.insert(-2, f'mkdir -p "{codex_home}/generated_images/t1" && cp "{fixture}" "{codex_home}/generated_images/t1/ig_$$.png"')
    fake.write_text("\n".join(lines) + "\n", encoding="utf-8")
    fake.chmod(0o755)


def test_sprite_job_sends_the_model_to_gpt_cuts_out_and_becomes_the_agent_sprite(settings, accounts, tmp_path, monkeypatch):
    fixture = tmp_path / "gerada.png"
    fixture.write_bytes(fake_painting())
    record = tmp_path / "codex-args.txt"
    codex_home = tmp_path / "codex-home"
    fake_codex(tmp_path / "bin", record, fixture, codex_home)
    monkeypatch.setenv("PATH", f"{tmp_path / 'bin'}:{os.environ['PATH']}")
    monkeypatch.setenv("CODEX_HOME", str(codex_home))

    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        agent = client.post("/agents", json={"name": "Aurora", "color": "#AF52DE"}, headers=AUTH).json()
        started = client.post("/sprites/jobs", json={"prompt": "guerreira espartana", "name": "Aurora", "color": "#AF52DE"}, headers=AUTH)
        assert started.status_code == 202
        job = wait_job(client, started.json()["id"])
        assert job["status"] == "done", job
        assert job["note"] == "Guerreira com elmo coríntio."
        args = record.read_text(encoding="utf-8").splitlines()
        assert args[0] == "exec" and "--ephemeral" in args and "workspace-write" in args
        # O modelo vai sempre como imagem, e o pedido vem depois do "--".
        assert args[args.index("-i") + 1] == str(MODEL)
        assert args[args.index("--") + 1].startswith("Use the built-in image generation tool")

        image = client.get(f"/sprites/jobs/{job['id']}/image", params={"token": TOKEN})
        assert image.status_code == 200 and Image.open(io.BytesIO(image.content)).size == (SIZE, SIZE)
        assert client.get(f"/sprites/jobs/{job['id']}/image").status_code == 401

        # Ajuste: o modelo e a imagem anterior vão juntos.
        edit = wait_job(client, client.post("/sprites/jobs", json={"prompt": "elmo dourado", "base": job["id"]}, headers=AUTH).json()["id"])
        assert edit["status"] == "done"
        args = record.read_text(encoding="utf-8").splitlines()
        images = [args[i + 1] for i, a in enumerate(args) if a == "-i"]
        assert images[0] == str(MODEL) and images[1].endswith(f"{job['id']}/original.png")
        assert client.post("/sprites/jobs", json={"prompt": "x", "base": "naoexiste"}, headers=AUTH).status_code == 404

        assert client.post(f"/agents/{agent['id']}/sprite/from-job", json={"job": edit["id"]}, headers=AUTH).status_code == 204
        assert client.get("/agents", headers=AUTH).json()[0]["sprite"] is True
        saved = Path(settings.home / "agentes" / "sprites" / f"{agent['id']}.png").read_bytes()
        assert Image.open(io.BytesIO(saved)).size == (SIZE, SIZE)
        # Um quadro só: sem tira do movimento parado (a respiração é da tela).
        assert job["frames"] == 0 and client.get("/agents", headers=AUTH).json()[0]["sprite_frames"] == 0
        assert client.get(f"/sprites/jobs/{job['id']}/image", params={"token": TOKEN, "anim": 1}).status_code == 404
        assert client.get(f"/agents/{agent['id']}/sprite", params={"token": TOKEN, "anim": 1}).status_code == 404


def test_image_not_from_the_gpt_generator_is_refused(settings, accounts, tmp_path, monkeypatch):
    """Sprite.png sem imagem do gerador = desenhada por código: não segue o modelo."""
    fixture = tmp_path / "gerada.png"
    fixture.write_bytes(fake_painting())
    fake_codex(tmp_path / "bin", tmp_path / "args.txt", fixture, tmp_path / "codex-home", generate=False)
    monkeypatch.setenv("PATH", f"{tmp_path / 'bin'}:{os.environ['PATH']}")
    monkeypatch.setenv("CODEX_HOME", str(tmp_path / "codex-home"))
    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        job = wait_job(client, client.post("/sprites/jobs", json={"prompt": "filósofo"}, headers=AUTH).json()["id"])
        assert job["status"] == "error" and "gerador de imagens do GPT" in job["error"]


def test_sprite_job_reports_when_codex_delivers_nothing(settings, accounts, tmp_path, monkeypatch):
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    fake = bin_dir / "codex"
    fake.write_text('#!/bin/sh\necho "limite de imagens atingido" >&2\nexit 1\n', encoding="utf-8")
    fake.chmod(0o755)
    monkeypatch.setenv("PATH", f"{bin_dir}:{os.environ['PATH']}")
    monkeypatch.setenv("CODEX_HOME", str(tmp_path / "codex-home"))
    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        job = wait_job(client, client.post("/sprites/jobs", json={"prompt": "filósofo"}, headers=AUTH).json()["id"])
        assert job["status"] == "error" and "limite de imagens atingido" in job["error"]


def test_job_keeps_the_full_size_original_from_the_generator(settings, accounts, tmp_path, monkeypatch):
    """O Codex às vezes reduz a imagem antes de salvar; a MÊTIS pega a original em $CODEX_HOME."""
    codex_home = tmp_path / "codex-home"
    big = fake_painting()
    small = io.BytesIO()
    Image.open(io.BytesIO(big)).resize((32, 48)).save(small, format="PNG")
    (tmp_path / "pequena.png").write_bytes(small.getvalue())
    (tmp_path / "grande.png").write_bytes(big)
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    fake = bin_dir / "codex"
    fake.write_text(
        "#!/bin/sh\n"
        'dir=""; while [ $# -gt 0 ]; do case "$1" in -C) dir="$2"; shift;; esac; shift; done\n'
        f'mkdir -p "{codex_home}/generated_images/s1"\n'
        f'cp "{tmp_path / "grande.png"}" "{codex_home}/generated_images/s1/exec-1.png"\n'
        f'cp "{tmp_path / "pequena.png"}" "$dir/sprite.png"\n',
        encoding="utf-8",
    )
    fake.chmod(0o755)
    monkeypatch.setenv("PATH", f"{bin_dir}:{os.environ['PATH']}")
    monkeypatch.setenv("CODEX_HOME", str(codex_home))
    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        job = wait_job(client, client.post("/sprites/jobs", json={"prompt": "hoplita"}, headers=AUTH).json()["id"])
        assert job["status"] == "done"
        kept = settings.home / "agentes" / "sprites" / "rascunhos" / job["id"] / "original.png"
        assert Image.open(kept).size == (1024, 1536)  # guardou a original, não a miniatura


def test_pick_generated_takes_the_jobs_own_image(tmp_path):
    """A pasta do Codex é dividida: vale a imagem idêntica à cópia do pedido, nunca a de outro pedido."""
    a, b = tmp_path / "a.png", tmp_path / "b.png"
    a.write_bytes(b"imagem-a")
    b.write_bytes(b"imagem-b")
    copy = tmp_path / "sprite.png"
    copy.write_bytes(b"imagem-a")
    assert pick_generated([a, b], copy, set()) == a  # b é mais nova, mas a cópia do pedido é a
    copy.unlink()
    assert pick_generated([a, b], copy, set()) == b  # sem cópia: a mais nova
    assert pick_generated([a, b], copy, {str(b)}) == a  # a mais nova já foi de outro pedido
    assert pick_generated([a], copy, {str(a)}) is None


def test_new_sprite_replaces_the_old_pixel_strip(settings, accounts, tmp_path, monkeypatch):
    """Agente com a sprite antiga (parada + tira em pixel art) que ganha uma pintada: a tira sai."""
    fixture = tmp_path / "gerada.png"
    fixture.write_bytes(fake_painting())
    fake_codex(tmp_path / "bin", tmp_path / "args.txt", fixture, tmp_path / "codex-home")
    monkeypatch.setenv("PATH", f"{tmp_path / 'bin'}:{os.environ['PATH']}")
    monkeypatch.setenv("CODEX_HOME", str(tmp_path / "codex-home"))
    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        agent = client.post("/agents", json={"name": "Aurora"}, headers=AUTH).json()
        still, strip = io.BytesIO(), io.BytesIO()
        Image.new("RGBA", (80, 80), (200, 0, 0, 255)).save(still, format="PNG")
        Image.new("RGBA", (320, 80), (200, 0, 0, 255)).save(strip, format="PNG")
        sprites = settings.home / "agentes" / "sprites"
        sprites.mkdir(parents=True, exist_ok=True)
        (sprites / f"{agent['id']}.png").write_bytes(still.getvalue())
        (sprites / f"{agent['id']}-parado.png").write_bytes(strip.getvalue())
        assert client.get("/agents", headers=AUTH).json()[0]["sprite_frames"] == 4
        job = wait_job(client, client.post("/sprites/jobs", json={"prompt": "coach"}, headers=AUTH).json()["id"])
        assert client.post(f"/agents/{agent['id']}/sprite/from-job", json={"job": job["id"]}, headers=AUTH).status_code == 204
        assert client.get("/agents", headers=AUTH).json()[0]["sprite_frames"] == 0
        assert not (sprites / f"{agent['id']}-parado.png").exists()


def test_repaint_redraws_each_agent_from_its_old_sprite_and_keeps_a_backup(settings, accounts, tmp_path, monkeypatch):
    from harness_core.agents import AgentStore

    fixture = tmp_path / "gerada.png"
    fixture.write_bytes(fake_painting())
    record = tmp_path / "args.txt"
    codex_home = tmp_path / "codex-home"
    fake_codex(tmp_path / "bin", record, fixture, codex_home)
    store = AgentStore(settings.home)
    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        hermes = client.post("/agents", json={"name": "Hermes"}, headers=AUTH).json()
        client.post("/agents", json={"name": "Sem Sprite"}, headers=AUTH)
    old = io.BytesIO()
    Image.new("RGBA", (73, 73), (10, 120, 200, 255)).save(old, format="PNG")
    store.set_sprite(hermes["id"], old.getvalue(), old.getvalue())

    def codex_env():
        return str(tmp_path / "bin" / "codex"), {**os.environ, "CODEX_HOME": str(codex_home)}

    results = asyncio.run(repaint(settings.home, codex_env, log=lambda _line: None))
    assert results == {hermes["id"]: "ok"}  # quem não tem sprite fica com o busto
    args = record.read_text(encoding="utf-8").splitlines()
    images = [args[i + 1] for i, a in enumerate(args) if a == "-i"]
    assert images[0] == str(MODEL) and images[1].endswith("/antiga.png")
    assert "Repaint the SAME character" in record.read_text(encoding="utf-8")
    saved = Image.open(store.sprite_path(hermes["id"]))
    assert saved.size == (SIZE, SIZE) and store.sprite_path(hermes["id"], anim=True) is None
    backup = settings.home / "agentes" / "sprites" / "pixel-art"
    assert (backup / f"{hermes['id']}.png").read_bytes() == old.getvalue()
    assert (backup / f"{hermes['id']}-parado.png").is_file()


def test_codex_error_shows_the_real_reason():
    stderr = (
        "warning: clamping SessionEnd hook timeout to 3s\n"
        "2026-12-03T14:36:55Z ERROR rmcp::transport::worker: worker quit with fatal: Transport channel closed\n"
        "ERROR: You've hit your usage limit. Try again at 1:57 PM.\n"
        "hook: SessionEnd\n"
        "23.923\n"
    )
    assert codex_error(stderr) == "You've hit your usage limit. Try again at 1:57 PM."
    assert codex_error("só uma linha\n") == "só uma linha"
    assert codex_error("") == ""


def test_repaint_announces_the_new_sprites_to_the_running_core(tmp_path):
    """A janela aberta só sabe da sprite nova pelo aviso do núcleo: o comando reenvia cada uma."""
    import http.server
    import json
    import threading

    from harness_core.cli import _announce_sprites

    got: list[tuple[str, bytes, str]] = []

    class Core(http.server.BaseHTTPRequestHandler):
        def do_POST(self):
            body = self.rfile.read(int(self.headers["Content-Length"]))
            got.append((self.path, body, self.headers["X-Harness-Token"]))
            self.send_response(204)
            self.end_headers()

        def log_message(self, *args):
            pass

    server = http.server.HTTPServer(("127.0.0.1", 0), Core)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        sprites = tmp_path / "agentes" / "sprites"
        sprites.mkdir(parents=True)
        (sprites / "aurora.png").write_bytes(b"\x89PNG aurora")
        (tmp_path / "runtime.json").write_text(json.dumps({"url": f"http://127.0.0.1:{server.server_port}", "token": "t"}))
        _announce_sprites(tmp_path, ["aurora"])
    finally:
        server.shutdown()
    assert got == [("/agents/aurora/sprite", b"\x89PNG aurora", "t")]
    # Sem núcleo rodando, o comando segue sem erro.
    (tmp_path / "runtime.json").unlink()
    _announce_sprites(tmp_path, ["aurora"])


def _png(color=(200, 40, 40), size=(64, 64), fmt="PNG") -> bytes:
    out = io.BytesIO()
    Image.new("RGB", size, color).save(out, format=fmt)
    return out.getvalue()


def _with_fake_codex(tmp_path, monkeypatch):
    fixture = tmp_path / "gerada.png"
    fixture.write_bytes(fake_painting())
    record = tmp_path / "codex-args.txt"
    fake_codex(tmp_path / "bin", record, fixture, tmp_path / "codex-home")
    monkeypatch.setenv("PATH", f"{tmp_path / 'bin'}:{os.environ['PATH']}")
    monkeypatch.setenv("CODEX_HOME", str(tmp_path / "codex-home"))
    return record


def test_studio_adjusts_the_agents_current_sprite_with_the_users_references(settings, accounts, tmp_path, monkeypatch):
    """v1.12.0: no editor de um agente com sprite, o pedido parte da sprite atual dele, e as
    imagens que o Pedro anexou vão junto como referência, depois do modelo e da atual."""
    import base64

    record = _with_fake_codex(tmp_path, monkeypatch)
    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        agent = client.post("/agents", json={"name": "Hermes", "color": "#5AC8FA"}, headers=AUTH).json()
        # Sem sprite ainda: não há o que ajustar.
        assert client.post("/sprites/jobs", json={"prompt": "x", "agent": agent["id"], "from_agent": True}, headers=AUTH).status_code == 400
        first = wait_job(client, client.post("/sprites/jobs", json={"prompt": "mensageiro", "agent": agent["id"]}, headers=AUTH).json()["id"])
        client.post(f"/agents/{agent['id']}/sprite/from-job", json={"job": first["id"]}, headers=AUTH)

        refs = [base64.b64encode(_png()).decode(), "data:image/jpeg;base64," + base64.b64encode(_png(fmt="JPEG")).decode()]
        body = {"prompt": "asas de dragão", "name": "Hermes", "agent": agent["id"], "from_agent": True, "references": refs}
        job = wait_job(client, client.post("/sprites/jobs", json=body, headers=AUTH).json()["id"])
        assert job["status"] == "done" and job["from_agent"] and job["refs"] == 2 and job["agent"] == agent["id"]
        args = record.read_text(encoding="utf-8").splitlines()
        images = [args[i + 1] for i, a in enumerate(args) if a == "-i"]
        folder = settings.home / "agentes" / "sprites" / "rascunhos" / job["id"]
        assert images == [str(MODEL), str(folder / "atual.png"), str(folder / "referencia-1.png"), str(folder / "referencia-2.png")]
        # A atual vai suave num fundo neutro; as referências viram PNG.
        assert Image.open(folder / "atual.png").size == (1024, 1024)
        assert Image.open(folder / "referencia-2.png").format == "PNG"
        prompt = record.read_text(encoding="utf-8")
        assert "current sprite" in prompt and "images 3 to 4 are references sent by the user" in prompt

        assert client.post("/sprites/jobs", json={**body, "references": ["bm9wZQ=="]}, headers=AUTH).status_code == 400
        assert client.post("/sprites/jobs", json={**body, "references": refs * 2}, headers=AUTH).status_code == 422


def test_studio_drafts_survive_a_restart_in_the_agents_gallery(settings, accounts, tmp_path, monkeypatch):
    _with_fake_codex(tmp_path, monkeypatch)
    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        agent = client.post("/agents", json={"name": "Aurora"}, headers=AUTH).json()
        mine = wait_job(client, client.post("/sprites/jobs", json={"prompt": "coach", "name": "Aurora", "agent": agent["id"]}, headers=AUTH).json()["id"])
        other = wait_job(client, client.post("/sprites/jobs", json={"prompt": "outro", "name": "Platão"}, headers=AUTH).json()["id"])
    # Um rascunho de antes da v1.12.0: sem o id do agente, só o nome.
    legacy = settings.home / "agentes" / "sprites" / "rascunhos" / other["id"]
    (legacy / "pedido.json").write_text('{"prompt": "antigo", "name": "Aurora"}', encoding="utf-8")

    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        listed = client.get("/sprites/jobs", params={"agent": agent["id"], "name": "Aurora"}, headers=AUTH).json()
        assert [job["id"] for job in listed] == [other["id"], mine["id"]]
        assert all(job["status"] == "done" for job in listed) and listed[1]["prompt"] == "coach"
        assert client.get(f"/sprites/jobs/{mine['id']}/image", params={"token": TOKEN}).status_code == 200
        assert client.post(f"/agents/{agent['id']}/sprite/from-job", json={"job": mine["id"]}, headers=AUTH).status_code == 204
        assert client.get("/sprites/jobs", params={"agent": "ninguem"}, headers=AUTH).json() == []


def test_studio_cancels_a_drawing_and_stops_the_codex(settings, accounts, tmp_path, monkeypatch):
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    marker = tmp_path / "terminou.txt"
    (bin_dir / "codex").write_text(f'#!/bin/sh\nsleep 30\ntouch "{marker}"\n', encoding="utf-8")
    (bin_dir / "codex").chmod(0o755)
    monkeypatch.setenv("PATH", f"{bin_dir}:{os.environ['PATH']}")
    monkeypatch.setenv("CODEX_HOME", str(tmp_path / "codex-home"))
    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        drawing = client.post("/sprites/jobs", json={"prompt": "um"}, headers=AUTH).json()
        queued = client.post("/sprites/jobs", json={"prompt": "dois"}, headers=AUTH).json()
        deadline = time.time() + 5
        while client.get(f"/sprites/jobs/{drawing['id']}", headers=AUTH).json()["started_at"] is None and time.time() < deadline:
            time.sleep(0.05)
        # O segundo espera a vez: ainda não começou.
        assert client.get(f"/sprites/jobs/{queued['id']}", headers=AUTH).json()["started_at"] is None
        started = time.time()
        assert client.delete(f"/sprites/jobs/{queued['id']}", headers=AUTH).status_code == 204
        assert client.delete(f"/sprites/jobs/{drawing['id']}", headers=AUTH).status_code == 204
        for job_id in (drawing["id"], queued["id"]):
            job = wait_job(client, job_id, timeout=10)
            assert job["status"] == "error" and job["error"] == "cancelado"
        assert time.time() - started < 8 and not marker.exists()
        assert client.delete("/sprites/jobs/naoexiste", headers=AUTH).status_code == 404


# --- poses dos estados (v1.12.0) ---------------------------------------------------------------

#: Altura de cada pose na folha falsa (parado, trabalhando, esperando, dormindo, comemorando, erro).
SHEET_HEIGHTS = (400, 380, 410, 250, 470, 400)


def _figure(draw, cx: int, feet: int, height: int, color) -> None:
    """Um boneco pintado: cabeça, corpo e pernas, de `height` px com os pés em `feet`."""
    head = height // 4
    draw.ellipse([cx - head // 2, feet - height, cx + head // 2, feet - height + head], fill=(232, 190, 150, 255))
    draw.rectangle([cx - head // 2 - 10, feet - height + head, cx + head // 2 + 10, feet - height // 3], fill=color)
    draw.rectangle([cx - 22, feet - height // 3, cx - 6, feet], fill=(200, 160, 120, 255))
    draw.rectangle([cx + 6, feet - height // 3, cx + 22, feet], fill=(200, 160, 120, 255))


def fake_pose_sheet(shift: int = 0, transparent: bool = False) -> bytes:
    """O que o GPT devolve: a folha 3 × 2 de 1536 × 1024 em fundo magenta (ou transparente), uma
    pose por casa. Com `shift`, cada pose sai deslocada na casa (o GPT nunca centra certinho)."""
    img = Image.new("RGBA", (1536, 1024), (0, 0, 0, 0) if transparent else MAGENTA + (255,))
    draw = ImageDraw.Draw(img)
    for index, height in enumerate(SHEET_HEIGHTS):
        row, col = divmod(index, 3)
        _figure(draw, col * 512 + 256 + shift * (index % 2 * 2 - 1), row * 512 + 470, height, (40, 120 + index * 20, 60, 255))
    # Poeira solta no canto de uma casa.
    draw.rectangle([600, 30, 602, 32], fill=(10, 10, 10, 255))
    img = img.filter(ImageFilter.GaussianBlur(1.5))
    out = io.BytesIO()
    img.save(out, format="PNG")
    return out.getvalue()


def current_sprite(height: int = 600, feet_x: int = 330) -> bytes:
    """A sprite atual do agente: 640 × 640, transparente, a figura com `height` px e os pés em `feet_x`."""
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    _figure(ImageDraw.Draw(img), feet_x, SIZE - 1, height, (40, 140, 60, 255))
    out = io.BytesIO()
    img.save(out, format="PNG")
    return out.getvalue()


def _box(png: bytes):
    alpha = np.asarray(Image.open(io.BytesIO(png)).convert("RGBA"))[..., 3]
    ys, xs = np.nonzero(alpha > 24)
    feet = alpha[ys.max() - 20 : ys.max() + 1].astype(float).sum(axis=0)
    return ys.min(), ys.max(), (feet * np.arange(len(feet))).sum() / feet.sum()


def test_pose_sheet_becomes_one_pose_per_state_at_the_scale_of_the_current_sprite():
    """Cada pose sai recortada num quadro do tamanho da sprite, na escala dela (a pose parada da
    folha mede: aqui 400 px viram 600), com os pés no chão e no mesmo lugar dos da sprite atual."""
    poses = pose_cells(fake_pose_sheet(shift=20), current_sprite(600, 330))
    assert list(poses) == list(POSES)
    scale = 600 / 400
    for state, height in zip(POSES, SHEET_HEIGHTS[1:]):
        img = Image.open(io.BytesIO(poses[state]))
        assert img.size == (SIZE, SIZE) and img.mode == "RGBA"
        top, bottom, feet = _box(poses[state])
        expected = min(height * scale, SIZE * 0.97)
        assert bottom >= SIZE - 3, state  # apoiada no chão
        assert abs((bottom - top) - expected) <= 12, (state, bottom - top, expected)
        assert abs(feet - 330) <= 4, (state, feet)  # não escorrega ao trocar de pose
    # Comemorando (470 px na folha) passaria do quadro: só ela é reduzida, sem cortar a cabeça.
    assert _box(poses["done"])[0] >= 0


def test_pose_sheet_without_six_poses_is_refused():
    img = Image.new("RGBA", (1536, 1024), (0, 0, 0, 0))
    _figure(ImageDraw.Draw(img), 256, 470, 400, (40, 120, 60, 255))
    out = io.BytesIO()
    img.save(out, format="PNG")
    with pytest.raises(ValueError, match="seis poses"):
        pose_cells(out.getvalue(), current_sprite())


def test_pose_prompt_asks_for_the_same_character_in_six_cells_in_order():
    prompt = build_pose_prompt("Hermes", "Concierge da captura", "#5AC8FA", "dormindo sentado no escudo")
    assert "POSE SHEET" in prompt and "3 columns by 2 rows" in prompt and "#FF00FF" in prompt
    assert prompt.index("1. standing relaxed") < prompt.index("2. working") < prompt.index("6. something went wrong")
    assert "Hermes (Concierge da captura)" in prompt and "#5AC8FA" in prompt
    assert "dormindo sentado no escudo" in prompt and "poses.png" in prompt


def _with_fake_pose_codex(tmp_path, monkeypatch, transparent: bool = False):
    fixture = tmp_path / "folha.png"
    fixture.write_bytes(fake_pose_sheet(transparent=transparent))
    record = tmp_path / "codex-args.txt"
    fake_codex(tmp_path / "bin", record, fixture, tmp_path / "codex-home")
    monkeypatch.setenv("PATH", f"{tmp_path / 'bin'}:{os.environ['PATH']}")
    monkeypatch.setenv("CODEX_HOME", str(tmp_path / "codex-home"))
    return record


def test_agent_poses_are_painted_from_its_sprite_reviewed_and_follow_the_sprite(settings, accounts, tmp_path, monkeypatch):
    """O GPT pinta a folha a partir da sprite atual (só ela vai anexada); o Pedro confere e usa;
    as poses viram as do agente e saem quando a sprite muda (a mesma imagem de novo as mantém)."""
    record = _with_fake_pose_codex(tmp_path, monkeypatch, transparent=True)
    sprite = current_sprite()
    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        agent = client.post("/agents", json={"name": "Hermes", "color": "#5AC8FA"}, headers=AUTH).json()
        # Sem sprite não há de onde pintar as poses.
        assert client.post(f"/agents/{agent['id']}/poses/jobs", json={}, headers=AUTH).status_code == 400
        client.post(f"/agents/{agent['id']}/sprite", content=sprite, headers={**AUTH, "Content-Type": "image/png"})

        job = wait_job(client, client.post(f"/agents/{agent['id']}/poses/jobs", json={"request": "sentado no escudo"}, headers=AUTH).json()["id"])
        assert job["status"] == "done" and job["kind"] == "poses" and job["agent"] == agent["id"]
        args = record.read_text(encoding="utf-8").splitlines()
        folder = settings.home / "agentes" / "sprites" / "rascunhos" / job["id"]
        assert [args[i + 1] for i, a in enumerate(args) if a == "-i"] == [str(folder / "atual.png")]
        assert "POSE SHEET" in record.read_text(encoding="utf-8") and "sentado no escudo" in record.read_text(encoding="utf-8")
        for state in POSES:
            assert client.get(f"/sprites/jobs/{job['id']}/pose/{state}", params={"token": TOKEN}).status_code == 200
        # A folha de poses não é rascunho de sprite: fica fora da galeria.
        assert client.get("/sprites/jobs", params={"agent": agent["id"]}, headers=AUTH).json() == []

        assert client.post(f"/agents/{agent['id']}/poses", json={"job": job["id"]}, headers=AUTH).status_code == 204
        listed = next(a for a in client.get("/agents", headers=AUTH).json() if a["id"] == agent["id"])
        assert listed["poses"] == list(POSES)
        assert client.get(f"/agents/{agent['id']}/pose/working", params={"token": TOKEN}).status_code == 200
        assert client.get(f"/agents/{agent['id']}/pose/idle", params={"token": TOKEN}).status_code == 404

        # O aviso do `metis sprites` reenvia a mesma imagem: as poses ficam.
        client.post(f"/agents/{agent['id']}/sprite", content=sprite, headers={**AUTH, "Content-Type": "image/png"})
        assert next(a for a in client.get("/agents", headers=AUTH).json() if a["id"] == agent["id"])["poses"] == list(POSES)
        # Outra sprite: as poses eram da anterior e saem; as da folha velha não valem mais.
        client.post(f"/agents/{agent['id']}/sprite", content=current_sprite(560, 320), headers={**AUTH, "Content-Type": "image/png"})
        assert next(a for a in client.get("/agents", headers=AUTH).json() if a["id"] == agent["id"])["poses"] == []
        assert client.post(f"/agents/{agent['id']}/poses", json={"job": job["id"]}, headers=AUTH).status_code == 409

        # Tirar as poses volta à sprite parada em todos os estados.
        job = wait_job(client, client.post(f"/agents/{agent['id']}/poses/jobs", json={}, headers=AUTH).json()["id"])
        client.post(f"/agents/{agent['id']}/poses", json={"job": job["id"]}, headers=AUTH)
        assert client.delete(f"/agents/{agent['id']}/poses", headers=AUTH).status_code == 204
        assert next(a for a in client.get("/agents", headers=AUTH).json() if a["id"] == agent["id"])["poses"] == []


def test_paint_poses_paints_and_applies_the_poses_of_every_agent_with_a_sprite(settings, tmp_path, monkeypatch):
    """`metis sprites poses`: um desenho por agente com sprite, e as poses já viram as dele."""
    import shutil

    from harness_core.agents import AgentStore

    _with_fake_pose_codex(tmp_path, monkeypatch, transparent=True)
    store = AgentStore(settings.home)
    hermes = store.save({"name": "Hermes"})
    store.save({"name": "Sem Sprite"})
    store.set_sprite(hermes.id, current_sprite())
    lines: list[str] = []
    results = asyncio.run(paint_poses(settings.home, lambda: (shutil.which("codex"), dict(os.environ)), log=lines.append))
    assert results == {hermes.id: "ok"}
    assert store.get(hermes.id).poses == list(POSES)
    assert any("poses prontas" in line for line in lines)
