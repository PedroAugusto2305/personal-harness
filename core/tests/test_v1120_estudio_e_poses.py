"""v1.12.0: o estúdio da sprite ocupa a tela ao lado do formulário, o chat ganhou opções, e as
sprites ganharam poses por estado (pedidos do Pedro em 2026-12-03).

Não há testes de interface no app; estes guardam, no fonte, as regras combinadas.
"""

import re
from pathlib import Path

SRC = Path(__file__).resolve().parents[2] / "app" / "src"


def read(rel: str) -> str:
    return (SRC / rel).read_text(encoding="utf-8")


def test_studio_takes_the_space_beside_the_form_and_the_chat_drops_below_when_narrow():
    css = read("components/room.css")
    agents = read("components/Agents.tsx")
    # A coluna estreita de 340 px saiu: o estúdio pega todo o espaço que sobra.
    assert ".ae-side" not in css and "ae-side" not in agents
    main = re.search(r"\.ae \.ae-main \{([^}]*)\}", css.split("estúdio da sprite", 1)[1])
    assert main and "flex: 0 1 720px" in main.group(1)
    studio = re.search(r"\.ae-studio \{([^}]*)\}", css)
    assert studio and "flex: 1 1 0" in studio.group(1) and "container: studio / inline-size" in studio.group(1)
    # Com espaço (a janela de 1792 px do Pedro com a barra aberta), o chat vira uma coluna ao lado do
    # palco; a regra vem depois das do estúdio estreito, para valer por cima delas.
    wide = css.index("@container studio (min-width: 700px)")
    assert wide > css.index(".studio-drop {")
    assert "grid-template-columns: minmax(0, 1fr) minmax(290px, 360px)" in css[wide:]


def test_chat_has_the_new_options():
    chat = read("components/SpriteChat.tsx")
    # Parte da sprite atual, de um rascunho ou do zero; 1 a 3 versões; até 3 referências.
    assert 'type From = "atual" | "rascunho" | "zero"' in chat
    assert "from_agent: request.from === \"atual\"" in chat
    assert "[1, 2, 3].map" in chat and "const MAX_REFS = 3" in chat
    assert "onPaste=" in chat and "onDrop=" in chat and 'type="file"' in chat
    # Sugestões por tema, caixa de várias linhas, cancelar, outra versão, ajustar, comparar, Templo.
    for topic in ("Cabelo", "Roupa", "Armadura", "Objeto", "Asas", "Cores"):
        assert f"  {topic}: [" in chat
    assert "<textarea" in chat and "event.shiftKey" in chat
    assert "client.cancelSprite(" in chat and "Outra versão" in chat and "Ajustar esta" in chat
    assert "Comparar com a atual" in chat and "templo-dia.jpg" in chat and "templo-noite.jpg" in chat
    # A galeria do agente vem do núcleo (os rascunhos sobrevivem a reiniciar).
    assert "client\n      .spriteHistory(agent.id, agent.name)" in chat or "client.spriteHistory(agent.id, agent.name)" in chat


def test_studio_paints_reviews_and_plays_the_poses_of_each_state():
    chat = read("components/SpriteChat.tsx")
    core = read("lib/core.ts")
    for method in ("poseUrl(", "startPoses(", "spriteJobPoseUrl(", "usePoses(", "clearPoses("):
        assert method in core
    assert "client.startPoses(agent.id" in chat and "client.usePoses(agent.id, proposal.id)" in chat
    assert "Gerar as poses" in chat and "Usar estas poses" in chat and "Tocar os estados" in chat
    # A pose aparece no palco com o movimento do estado, como na Casa.
    assert "state={poseView}" in chat


def test_house_swaps_the_painted_pose_by_state_and_keeps_the_smooth_motion():
    sprite = read("components/AgentSprite.tsx")
    assert 'state && state !== "idle" && agent.poses?.includes(state)' in sprite
    assert "client.poseUrl(agent.id, pose, agent.updated_at)" in sprite
    # As poses já baixadas: trocar de estado não pisca em branco.
    assert "new Image().src = url" in sprite
    # O palco do estúdio põe a pose dentro do mesmo .sprite-anim da Casa (sinais com tamanho contido).
    assert '<span className="sprite-anim" data-state={state}' in sprite and "Math.min(fit.size, 110)" in sprite
