"""Sprites pintadas (v1.11.0): a tela mostra a arte pintada suave, sem escala de pixel, e a faz
respirar; a pixel art antiga e o busto padrão continuam com o pixel marcado.

Não há testes de interface no app; estes guardam, no fonte, as regras do estilo novo.
"""

import re
from pathlib import Path

SRC = Path(__file__).resolve().parents[2] / "app" / "src"


def read(rel: str) -> str:
    return (SRC / rel).read_text(encoding="utf-8")


def test_painted_sprite_is_smooth_everywhere():
    sprite = read("components/AgentSprite.tsx")
    assert "export const PIXEL_ART_MAX = 160;" in sprite
    # A figura das listas e da sala: suave, a não ser a pixel art antiga aumentada.
    # (v1.13.0: com efeitos vivos, quem recebe o movimento é o invólucro LiveSprite.)
    assert 'className={fx ? "sprite-img" : "sprite-img sprite-paint"}' in sprite
    assert "img.naturalWidth <= PIXEL_ART_MAX" in sprite
    # O palco: a arte pintada ocupa o espaço todo (sem a escala inteira de pixel) e respira.
    assert "const painted = source.kind === \"image\" && px > PIXEL_ART_MAX;" in sprite
    assert 'const motion = state ? "sprite-paint" : "sprite-paint breathing";' in sprite and "`sprite-img ${motion}`" in sprite
    # O avatar só fica com pixel marcado na pixel art antiga (tira de quadros).
    assert 'className={frames > 1 ? "agent-avatar pixel" : "agent-avatar"}' in sprite
    shell = read("components/shell.css")
    avatar = re.search(r"\.agent-avatar \{(.*?)\}", shell, re.S)
    assert avatar and "image-rendering: auto" in avatar.group(1)


def test_painted_sprite_breathes_softly_and_states_still_win():
    css = read("styles.css")
    assert "@keyframes sprite-breathe-soft" in css
    soft = css.index(".sprite-anim > .sprite-paint,")
    # Os estados (trabalhando, dormindo…) vêm depois e trocam a respiração.
    assert soft < css.index('.sprite-anim[data-state="working"] > *')
    assert soft < css.index('.sprite-anim[data-state="sleeping"] > *')
    rule = css[soft : css.index("}", soft)]
    assert "transform-origin: 50% 100%" in rule and "ease-in-out" in rule
    assert ".sprite-paint.breathing" in css[css.index("prefers-reduced-motion: reduce") :]


def test_sprite_chat_describes_the_new_style():
    chat = read("components/SpriteChat.tsx")
    assert "arte pintada no estilo de League of Legends" in chat
    assert "pixel art" not in chat
    assert '<img className="sprite-model"' in chat


def test_painted_states_move_smoothly_and_each_agent_breathes_in_its_own_time():
    css = read("styles.css")
    # Os estados na arte pintada: suaves, sem o degrau de um pixel da pixel art.
    for state, name in (("working", "paint-work"), ("done", "paint-hop"), ("error", "paint-shake")):
        start = css.index(f'.sprite-anim[data-state="{state}"] > .sprite-paint')
        rule = css[start : css.index("}", start)]
        assert name in rule and "steps(" not in rule
        assert f"@keyframes {name}" in css
    assert "var(--d, 0s)" in css
    sprite = read("components/AgentSprite.tsx")
    assert "export function breathOffset(" in sprite
    assert '["--d" as string]: breathOffset(agent.id)' in sprite


def test_agents_live_in_the_temple_of_metis_each_at_its_own_station():
    scene = read("components/RoomScene.tsx")
    assert 'import sceneDay from "../assets/templo-dia.jpg";' in scene
    assert 'import sceneNight from "../assets/templo-noite.jpg";' in scene
    assert "<video" not in scene and 'className="scene-image"' in scene
    assets = SRC / "assets"
    assert (assets / "templo-dia.jpg").is_file() and (assets / "templo-noite.jpg").is_file()
    assert not list(assets.glob("escritorio-*"))
    # O posto de cada agente atual, pelo papel dele.
    for agent, station in (
        ("agamenon", "tesouro"),
        ("aurora", "relógio de sol"),
        ("dedalo", "prancheta do arquiteto"),
        ("gerente-de-projetos", "quadro de tábuas"),
        ("hermes", "posto do mensageiro"),
        ("imu", "cofre"),
        ("paladino", "oráculo"),
        ("platao", "academia"),
        ("ronda", "vigia"),
    ):
        assert re.search(rf'nome: "{station}", posto: true, dono: "{agent}"', scene), agent
    assert 'const PLACES_KEY = "metis.sala.lugares.templo";' in scene
    assert "SLOTS.findIndex((slot) => slot.dono === id)" in scene
    # Sem pernas escondidas atrás de mesa: no templo todos ficam de pé no posto.
    assert "clipPath" not in scene and "data-seated" not in scene
    room = read("components/room.css")
    assert ".scene-light" in room and "@keyframes scene-flicker" in room
    assert "data-seated" not in room
