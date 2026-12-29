"""O dot de pelúcia: o segundo visual do estúdio. O pedido leva o modelo, a forma e a cor do dot, a borda
de pelo sai limpa e nada disso mexe na arte pintada do agente."""

import io
import json
from pathlib import Path

import numpy as np
import pytest
from fastapi.testclient import TestClient
from PIL import Image, ImageDraw, ImageFilter

from harness_core.agents import POSES, AgentError, AgentStore
from harness_core.app import create_app
from harness_core.dots import DOT_MODEL, build_dot_pose_prompt, build_dot_prompt
from harness_core.modelos import codex_exec_model
from harness_core.sprites import FUR_EDGE, POSE_SHEET, SIZE, cutout, model_image

from .conftest import TOKEN
from .test_sprites import AUTH, _with_fake_codex, _with_fake_pose_codex, current_sprite, wait_job


def plush(color, background, size=700) -> bytes:
    """Uma bola de pelo: fios soltos em volta do corpo, num fundo liso."""
    img = Image.new("RGB", (size, size), background)
    draw, mid, rng = ImageDraw.Draw(img), size // 2, np.random.default_rng(7)
    for angle in np.linspace(0, 2 * np.pi, 900, endpoint=False):
        reach = 250 + rng.uniform(0, 9)
        draw.line([(mid + 230 * np.cos(angle), mid + 230 * np.sin(angle)), (mid + reach * np.cos(angle), mid + reach * np.sin(angle))], fill=color, width=2)
    draw.ellipse([mid - 246, mid - 246, mid + 246, mid + 246], fill=color)
    out = io.BytesIO()
    img.filter(ImageFilter.GaussianBlur(1.2)).save(out, format="PNG")
    return out.getvalue()


def test_prompt_asks_for_the_plush_with_the_shape_and_color_the_agent_already_has():
    prompt = build_dot_prompt("com óculos redondos", "Platão", "Ideias", "#FF3D9A", "a fluffy cloud")
    assert "$imagegen" in prompt and "Never draw the image with code" in prompt
    assert "plush" in prompt and "velvety fur" in prompt and "glossy black" in prompt and "No mouth" in prompt
    assert "a fluffy cloud" in prompt and "#FF3D9A" in prompt and "com óculos redondos" in prompt and "Platão" in prompt
    assert "fully transparent" in prompt and "#00FF00" in prompt and "#FF00FF" in prompt
    # Nada do estilo greco-romano pintado vaza para cá.
    assert "League of Legends" not in prompt and "Temple" not in prompt and "sandals" not in prompt
    edit = build_dot_prompt("tira os óculos", "Platão", "", "#FF3D9A", "a fluffy cloud", editing=True, references=1)
    assert "second attached image is this character's current dot" in edit and "image 3 is a reference" in edit
    # No ajuste quem manda é a imagem: a forma e a cor do desenho não voltam.
    assert "a fluffy cloud" not in edit and "#FF3D9A" not in edit


def test_pose_prompt_tells_each_state_by_the_eyes_and_the_posture():
    prompt = build_dot_pose_prompt(POSE_SHEET, "Ronda", "Vigia", "dormindo de touca")
    assert "3 columns by 2 rows" in prompt and "dormindo de touca" in prompt and "Ronda" in prompt
    order = [prompt.index(f"{i}. ") for i in range(1, 7)]
    assert order == sorted(order) and prompt.index("concentrating") < prompt.index("asleep") < prompt.index("went wrong")


@pytest.mark.parametrize("color,background", [((130, 160, 255), (255, 0, 255)), ((255, 61, 154), (0, 255, 0)), ((255, 59, 48), (0, 255, 0))])
def test_fur_edge_is_soft_and_keeps_no_trace_of_the_background(color, background):
    """O fundo verde existe para os dots vermelhos, rosa e roxos, que o magenta comeria."""
    rgba = np.asarray(Image.open(io.BytesIO(cutout(plush(color, background), band=FUR_EDGE)))).astype(int)
    alpha, soft = rgba[..., 3], (rgba[..., 3] > 60) & (rgba[..., 3] < 250)
    assert alpha[0, 0] == 0 and alpha[SIZE // 2, SIZE // 2] == 255 and soft.sum() > 300
    assert np.abs(rgba[SIZE // 2, SIZE // 2, :3] - color).max() <= 6
    r, g, b = (rgba[..., i][soft] for i in range(3))
    leak = np.minimum(r, b) - g if background[1] == 0 else g - np.maximum(r, b)
    assert np.percentile(leak, 98) <= 12


def test_model_can_be_replaced_without_touching_the_painted_one(tmp_path):
    assert DOT_MODEL.is_file() and model_image(tmp_path, "dots") == DOT_MODEL
    mine = tmp_path / "agentes" / "dots" / "modelo.png"
    mine.parent.mkdir(parents=True)
    mine.write_bytes(b"x")
    assert model_image(tmp_path, "dots") == mine and model_image(tmp_path) != mine


def test_the_dot_and_the_painted_sprite_live_side_by_side(tmp_path):
    store = AgentStore(tmp_path)
    agent = store.save({"name": "Hermes"}).id
    painted, dot = current_sprite(600), current_sprite(400)
    poses = {state: current_sprite(500) for state in POSES}
    store.set_sprite(agent, painted)
    store.set_poses(agent, poses)
    with pytest.raises(AgentError, match="imagem neste visual"):
        store.set_poses(agent, poses, "dots")
    store.set_sprite(agent, dot, look="dots")
    store.set_poses(agent, poses, "dots")
    now = store.get(agent)
    assert now.sprite and now.dot and now.poses == list(POSES) == now.dot_poses
    assert store.sprite_path(agent).read_bytes() == painted and store.sprite_path(agent, look="dots").read_bytes() == dot
    # Outro dot leva as poses dele; as da arte pintada ficam.
    store.set_sprite(agent, current_sprite(420), look="dots")
    assert store.get(agent).dot_poses == [] and store.get(agent).poses == list(POSES)
    store.clear_sprite(agent, "dots")
    assert not store.get(agent).dot and store.get(agent).sprite
    store.set_sprite(agent, dot, look="dots")
    store.delete(agent)
    kept = sorted(p.name for p in (tmp_path / "agentes" / ".lixeira").glob("*.png"))
    assert sum("-dot" in name for name in kept) == 1 and len(kept) == 2 + len(POSES)
    with pytest.raises(AgentError, match="visual desconhecido"):
        store._folder("outro")


def test_studio_draws_adjusts_and_applies_the_dot(settings, accounts, tmp_path, monkeypatch):
    record = _with_fake_codex(tmp_path, monkeypatch)
    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        agent = client.post("/agents", json={"name": "Hermes", "color": "#5AC8FA"}, headers=AUTH).json()["id"]
        client.post(f"/agents/{agent}/sprite", content=current_sprite(), headers=AUTH)
        ask = {"prompt": "uma gota com fone", "name": "Hermes", "agent": agent, "look": "dots", "shape": "a water drop", "color": "#5AC8FA"}
        # A sprite pintada não serve de dot atual.
        assert "dot do GPT" in client.post("/sprites/jobs", json={**ask, "from_agent": True}, headers=AUTH).json()["detail"]
        job = wait_job(client, client.post("/sprites/jobs", json=ask, headers=AUTH).json()["id"])
        folder = settings.home / "agentes" / "sprites" / "rascunhos" / job["id"]
        args = record.read_text(encoding="utf-8").splitlines()
        assert job["status"] == "done" and job["look"] == "dots"
        assert [args[i + 1] for i, a in enumerate(args) if a == "-i"] == [str(folder / "modelo.png")]
        assert "a water drop" in record.read_text(encoding="utf-8")
        # Cada visual tem a própria galeria, também depois de o núcleo reiniciar (o pedido guarda o visual).
        listed = lambda look: [j["id"] for j in client.get("/sprites/jobs", params={"agent": agent, "look": look}, headers=AUTH).json()]
        assert listed("dots") == [job["id"]] and listed("arte") == []
        assert json.loads((folder / "pedido.json").read_text(encoding="utf-8"))["look"] == "dots"

        before = Path(settings.home / "agentes" / "sprites" / f"{agent}.png").read_bytes()
        assert client.post(f"/agents/{agent}/sprite/from-job", json={"job": job["id"]}, headers=AUTH).status_code == 204
        now = client.get("/agents", headers=AUTH).json()[0]
        assert now["dot"] and now["sprite"] and Path(settings.home / "agentes" / "sprites" / f"{agent}.png").read_bytes() == before
        assert client.get(f"/agents/{agent}/sprite", params={"token": TOKEN, "look": "dots"}).content != before
        # O ajuste de um rascunho segue o visual dele, mesmo sem dizer.
        edit = wait_job(client, client.post("/sprites/jobs", json={"prompt": "sem fone", "base": job["id"]}, headers=AUTH).json()["id"])
        assert edit["look"] == "dots" and "current dot" in record.read_text(encoding="utf-8")
        assert client.get("/sprites/modelo", params={"token": TOKEN, "look": "dots"}).content == DOT_MODEL.read_bytes()
        assert client.get(f"/agents/{agent}/sprite", params={"token": TOKEN, "look": "outro"}).status_code == 422
        assert client.delete(f"/agents/{agent}/sprite", params={"look": "dots"}, headers=AUTH).status_code == 204
        now = client.get("/agents", headers=AUTH).json()[0]
        assert not now["dot"] and now["sprite"]
    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        listed = client.get("/sprites/jobs", params={"agent": agent, "look": "dots"}, headers=AUTH).json()
        assert {j["id"] for j in listed} >= {job["id"]} and all(j["look"] == "dots" for j in listed)


def test_dot_poses_come_from_the_dot_and_do_not_touch_the_painted_ones(settings, accounts, tmp_path, monkeypatch):
    record = _with_fake_pose_codex(tmp_path, monkeypatch, transparent=True)
    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        agent = client.post("/agents", json={"name": "Hermes"}, headers=AUTH).json()["id"]
        client.post(f"/agents/{agent}/sprite", content=current_sprite(600), headers=AUTH)
        assert client.post(f"/agents/{agent}/poses/jobs", json={"look": "dots"}, headers=AUTH).status_code == 400
        client.post(f"/agents/{agent}/sprite", params={"look": "dots"}, content=current_sprite(500), headers=AUTH)
        job = wait_job(client, client.post(f"/agents/{agent}/poses/jobs", json={"look": "dots"}, headers=AUTH).json()["id"])
        assert job["status"] == "done" and job["look"] == "dots" and "plush" in record.read_text(encoding="utf-8")
        assert client.post(f"/agents/{agent}/poses", json={"job": job["id"]}, headers=AUTH).status_code == 204
        now = client.get("/agents", headers=AUTH).json()[0]
        assert now["dot_poses"] == list(POSES) and now["poses"] == []
        assert client.get(f"/agents/{agent}/pose/done", params={"token": TOKEN, "look": "dots"}).status_code == 200
        assert client.get(f"/agents/{agent}/pose/done", params={"token": TOKEN}).status_code == 404
        assert client.delete(f"/agents/{agent}/poses", params={"look": "dots"}, headers=AUTH).status_code == 204
        assert client.get("/agents", headers=AUTH).json()[0]["dot_poses"] == []


def test_a_retired_default_model_gives_way_to_one_the_account_still_has(tmp_path):
    """Em 2026-12-29 o gpt-5.6-sol do config.toml saiu da conta e o Codex recusava todo desenho."""
    listed = [("gpt-6.3-astra", 1, "list"), ("gpt-6.2-sol", 3, "list"), ("gpt-6-sol", 8, "list"), ("gpt-5.6-sol", 9, "hide")]
    (tmp_path / "models_cache.json").write_text(json.dumps({"models": [{"slug": s, "priority": p, "visibility": v} for s, p, v in listed]}), encoding="utf-8")
    config = tmp_path / "config.toml"
    assert codex_exec_model(tmp_path) == []
    for wanted, flags in [("gpt-5.6-sol", ["-m", "gpt-6.2-sol"]), ("gpt-4-velho", ["-m", "gpt-6.3-astra"]), ("gpt-6-sol", []), ("meu/provedor", [])]:
        config.write_text(f'model = "{wanted}"\n', encoding="utf-8")
        assert codex_exec_model(tmp_path) == flags, wanted
    (tmp_path / "models_cache.json").unlink()
    assert codex_exec_model(tmp_path) == []
