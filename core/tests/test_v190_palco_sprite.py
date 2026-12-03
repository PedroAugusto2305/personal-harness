"""O palco da sprite na criação de agentes: a sprite inteira, nítida e no tamanho do palco.

Não há testes de interface no app; estes guardam, no fonte, as regras do padrão definido.
"""

import re
from pathlib import Path

SRC = Path(__file__).resolve().parents[2] / "app" / "src"


def read(rel: str) -> str:
    return (SRC / rel).read_text(encoding="utf-8")


def test_editor_and_chat_use_the_stage():
    agents = read("components/Agents.tsx")
    chat = read("components/SpriteChat.tsx")
    # v1.12.0: o palco grande mora no estúdio da sprite (SpriteChat), ao lado do formulário.
    assert '<SpriteStage className="ae-hero-figure"' in chat
    assert "<SpriteChat" in agents and "current={stage}" in agents
    # Nada de tamanho fixo no palco: a figura sai da medida do palco.
    assert "size={120}" not in agents and "size={120}" not in chat
    assert '<SpriteStage className="sprite-preview"' in chat
    # A sprite escolhida guarda o trabalho inteiro, para o palco animar os quadros dela.
    assert "useState<SpriteJob | null>" in agents
    assert "chosenSprite.id" in agents


def test_stage_uses_whole_pixel_scale_and_follows_the_window():
    sprite = read("components/AgentSprite.tsx")
    assert "export function crispFit(" in sprite
    assert "Math.floor((box * ratio) / natural" in sprite
    assert "box * 0.75" in sprite
    assert "new ResizeObserver(measure)" in sprite
    assert "devicePixelRatio" in sprite


def test_hero_height_follows_the_window():
    css = read("components/room.css")
    hero = re.search(r"\.ae-hero \{(.*?)\}", css, re.S)
    assert hero and "clamp(" in hero.group(1)
    figure = re.search(r"\.ae-hero-figure \{(.*?)\}", css, re.S)
    assert figure and "inset:" in figure.group(1)
