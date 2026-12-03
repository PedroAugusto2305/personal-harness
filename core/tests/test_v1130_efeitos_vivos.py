"""v1.13.0: efeitos vivos em volta da sprite pintada (pedido do Pedro em 2026-12-03: "tem alguns
agentes que eu vou pedir pra colocar raios em volta do corpo ou alguma arma mágica, é pra isso ter
animação e ficar se movimentando").

A sprite continua um quadro só; quem se mexe é a tela (SpriteFx.tsx). O núcleo guarda quais efeitos,
a cor e a força no arquivo do agente.
"""

from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from harness_core.agents import EFFECTS, AgentError, AgentStore, parse_agent
from harness_core.app import create_app
from harness_core.sprites import build_prompt

from .conftest import TOKEN

AUTH = {"X-Harness-Token": TOKEN}
SRC = Path(__file__).resolve().parents[2] / "app" / "src"


def read(rel: str) -> str:
    return (SRC / rel).read_text(encoding="utf-8")


def test_store_keeps_effects_in_the_agent_file_and_the_form_does_not_erase_them(settings):
    store = AgentStore(settings.home)
    created = store.save({"name": "Dédalo", "color": "#5B8CFF", "prompt": "Arquiteto."})
    assert created.effects == [] and created.effect_color == "" and created.effect_strength == "normal"

    # Na ordem de EFFECTS, sem repetir; a cor vai em minúsculas.
    saved = store.set_effects(created.id, ["brilho", "raios", "raios"], "#7FD8FF", "forte")
    assert saved.effects == ["raios", "brilho"] and saved.effect_color == "#7fd8ff" and saved.effect_strength == "forte"
    meta, body = parse_agent((store.dir / "dedalo.md").read_text(encoding="utf-8"))
    assert meta["efeitos"] == "raios,brilho" and meta["efeito_cor"] == "#7fd8ff" and meta["efeito_forca"] == "forte"
    assert body.strip() == "Arquiteto."

    # Salvar o formulário (que não manda os efeitos) mantém os efeitos.
    edited = store.save({"name": "Dédalo", "color": "#5B8CFF", "prompt": "Arquiteto e inventor."}, created.id)
    assert edited.effects == ["raios", "brilho"] and edited.effect_color == "#7fd8ff" and edited.prompt == "Arquiteto e inventor."

    # Cor vazia = automática; força normal não escreve nada.
    plain = store.set_effects(created.id, ["aura"], "", "normal")
    assert plain.effects == ["aura"] and plain.effect_color == "" and plain.effect_strength == "normal"
    assert store.set_effects(created.id, [], "", "normal").effects == []

    for bad in (dict(effects=["fumaca"]), dict(effects=["aura"], color="azul"), dict(effects=["aura"], strength="maxima")):
        with pytest.raises(AgentError):
            store.set_effects(created.id, bad["effects"], bad.get("color", ""), bad.get("strength", "normal"))
    with pytest.raises(AgentError):
        store.set_effects("ninguem", ["aura"])
    assert set(EFFECTS) == {"raios", "aura", "faiscas", "brilho"}


def test_effects_endpoint_saves_and_lists(settings, accounts):
    with TestClient(create_app(settings, accounts=accounts, poll_codex=False, poll_ports=False)) as client:
        agent = client.post("/agents", json={"name": "Dédalo"}, headers=AUTH).json()
        assert agent["effects"] == [] and agent["effect_strength"] == "normal"
        response = client.put(f"/agents/{agent['id']}/effects", json={"effects": ["raios", "faiscas"], "color": "#FF7A3D", "strength": "suave"}, headers=AUTH)
        assert response.status_code == 200
        listed = client.get("/agents", headers=AUTH).json()[0]
        assert listed["effects"] == ["raios", "faiscas"] and listed["effect_color"] == "#ff7a3d" and listed["effect_strength"] == "suave"
        assert client.put(f"/agents/{agent['id']}/effects", json={"effects": ["fumaca"]}, headers=AUTH).status_code == 400
        assert client.put(f"/agents/{agent['id']}/effects", json={"effects": [], "color": "azul"}, headers=AUTH).status_code == 422
        assert client.put("/agents/ninguem/effects", json={"effects": []}, headers=AUTH).status_code == 404
        assert client.put(f"/agents/{agent['id']}/effects", json={"effects": []}).status_code == 401


def test_prompt_asks_the_magic_attached_to_the_body_so_the_screen_animates_it():
    prompt = build_prompt("raios em volta do corpo", "Dédalo", "arquiteto", "#5B8CFF", editing=False)
    assert "never as loose bolts, sparks, particles or smoke floating away from the figure" in prompt
    assert "MÊTIS animates the moving bolts, sparks and aura around the sprite" in prompt


def test_screen_draws_the_live_effects_around_the_painted_sprite():
    fx = read("components/SpriteFx.tsx")
    sprite = read("components/AgentSprite.tsx")
    css = read("styles.css")
    for kind in ('id: "raios"', 'id: "aura"', 'id: "faiscas"', 'id: "brilho"'):
        assert kind in fx
    # Lê os pixels pelo fetch (canvas limpo), um relógio só para todas as sprites, e respeita
    # quem pediu menos movimento.
    assert "await fetch(url" in fx and "createImageBitmap" in fx and "getImageData" in fx
    assert "requestAnimationFrame(tick)" in fx and "IntersectionObserver" in fx
    assert "prefers-reduced-motion: reduce" in fx
    # Pele, ouro e bronze (em toda sprite, medidos de 20° a 33° nas 9 do Pedro) não viram a cor da
    # magia automática: sem magia de outra cor, vale a cor do agente, acesa.
    assert "const WARM = [14, 62] as const" in fx and "(h < WARM[0] || h > WARM[1])" in fx
    # Sprite clara, com muito aceso, pulsa menos (senão desbota inteira).
    assert "Math.sqrt(0.06 / share)" in fx and "Math.min(0.9," in fx
    # Na Casa só nas sprites grandes; o invólucro recebe o movimento do estado.
    assert "export const FX_MIN = 64" in fx
    assert "size >= FX_MIN" in sprite and '<LiveSprite url={src} size={size} config={fx} state={state} color={agent.color} className="sprite-paint">' in sprite
    assert ".sprite-live {" in css and ".sprite-fx-front {" in css


def test_studio_picks_effects_color_and_strength_and_turns_them_on_from_the_request():
    chat = read("components/SpriteChat.tsx")
    core = read("lib/core.ts")
    assert "setEffects(agentId: string" in core and "/effects`" in core
    assert "Efeitos vivos" in chat and "client.setEffects(agent.id, fx)" in chat
    assert "Automática" in chat and 'type="color"' in chat and "FX_STRENGTHS.map" in chat
    # O palco mostra a prévia antes de salvar, no rascunho, na sprite atual e nas poses.
    assert chat.count("fx={live}") >= 4
    # "Usar esta" num desenho pedido com raio, fogo, aura ou magia liga os efeitos que combinam.
    assert "fxFromRequest(`${job.prompt} ${job.note" in chat and "onClick={() => use(shown)}" in chat
    fx = read("components/SpriteFx.tsx")
    assert "raio|relampag|eletric" in fx and "fogo|chama" in fx
    assert '  Magia: ["raios em volta do corpo"' in chat
