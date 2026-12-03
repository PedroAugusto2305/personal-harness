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
    assert 'className="sprite-img sprite-paint"' in sprite
    assert "img.naturalWidth <= PIXEL_ART_MAX" in sprite
    # O palco: a arte pintada ocupa o espaço todo (sem a escala inteira de pixel) e respira.
    assert "const painted = source.kind === \"image\" && px > PIXEL_ART_MAX;" in sprite
    assert '"sprite-img sprite-paint breathing"' in sprite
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
