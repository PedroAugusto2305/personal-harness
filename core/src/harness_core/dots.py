"""O dot de pelúcia dos agentes: o que a MÊTIS pede ao GPT (pedido do Pedro de 2026-12-29).

O mesmo estúdio da arte pintada (`sprites.py`: Codex, rascunhos, recorte, poses numa folha) com outro
visual: um boneco de pelúcia em 3D, de pelo curto e macio, uma forma simples e uma cor só, com dois
olhos pretos lustrosos e, quando ajuda a dizer o papel, um acessório preto lustroso. A forma e a cor
dizem quem é; os olhos dizem como ele está. O estilo vem de `assets/dot-modelo.png` (ou de
`~/.harness/agentes/dots/modelo.png`, se o Pedro trocar), anexado em todo pedido.
"""

from __future__ import annotations

from pathlib import Path

DOT_MODEL = Path(__file__).parent / "assets" / "dot-modelo.png"

DOT_STYLE = (
    "STYLE REFERENCE: the first attached image is the MÊTIS dot model. Match its material, light and face exactly, "
    "not its shape or color: a soft 3D plush toy rendered like a high-end product photo, dense short velvety fur with "
    "clearly visible fine strands and a gentle fur direction, slightly fuzzy silhouette, puffy squeezable volume, "
    "diffuse studio light from the upper front-left, soft shading, ONE saturated body color. "
    "The body is one simple rounded shape that reads at 30 pixels: a big soft blob that is head and body at once, "
    "with at most two or three soft bumps or ears that make the shape. No neck, no arms, no hands, no legs, no feet, "
    "no clothes, no armor. "
    "The face is only two small eyes, close together: glossy black glass-like ovals with a soft highlight, taller than "
    "wide. Make them clearly BIGGER than in the model, about one and a half times (each eye about one seventh of the body "
    "width), so that they still read at 30 pixels. No mouth, no nose, no eyebrows, no blush. "
    "Accessories, if any, are at most two, simple, made of thick glossy black material (round glasses, a monocle with "
    "its cord, headphones, a bow tie, a tiny crown), sitting on the fur."
)

BACKGROUND = (
    "Background: fully transparent. If the image tool cannot make it transparent, use one perfectly flat solid color "
    "that is not on the character: pure magenta #FF00FF or, when the character is red, pink or purple, pure green "
    "#00FF00. No gradient, floor, shadow on the ground, glow, scenery, text or frame, and no colored light from the "
    "background on the fur."
)

FRAMING = (
    "One single character only (no sheet, no extra views): square canvas 1024x1024, straight front view at eye level, "
    "sitting firmly on its base, centered, the whole body inside the canvas with a small margin, filling most of it."
)

#: O que muda em cada estado: sem boca nem mãos, quem fala são os olhos, a postura e um objeto.
DOT_POSES = {
    "idle": "relaxed, exactly like the attached picture (this one only fixes the size)",
    "working": "concentrating: leaning slightly forward, both eyes half closed and looking down at a small glossy black "
    "laptop that stands on the ground in front of it and covers only the lowest part of the body",
    "waiting": "calling the viewer: stretched up tall and leaning a little to one side, one soft fur bump raised like a "
    "hand asking to speak, both eyes wide open, bigger and rounder, looking straight at the viewer",
    "sleeping": "asleep: the body melted down like a cushion, clearly lower and wider, both eyes closed, drawn as two "
    "thick glossy black curves that open upwards (like a U)",
    "done": "celebrating: stretched up and tilted with joy, two soft fur bumps raised, both eyes happily closed, drawn "
    "as two thick glossy black arches (like an upside-down U)",
    "error": "something went wrong: slumped and tilted to one side, the eyes drawn as two thick glossy black strokes "
    "slanted towards each other (like > <), a small glossy black adhesive bandage on the head",
}


def dot_model_image(home: Path | None = None) -> Path:
    """O modelo dos dots em uso: o que o Pedro trocou em ~/.harness, senão o que vem com a MÊTIS."""
    if home is not None:
        custom = home / "agentes" / "dots" / "modelo.png"
        if custom.is_file():
            return custom
    return DOT_MODEL


def _who(name: str, description: str) -> str:
    role = f", whose role is: {description.strip()}" if description.strip() else ""
    return f"{name.strip() or 'a new agent'}{role}"


def build_dot_prompt(request: str, name: str, description: str, color: str, shape: str = "", editing: bool = False, references: int = 0) -> str:
    """Instrução completa para o `codex exec`. O pedido do usuário vai no fim, como está.
    `shape`: a forma do dot desenhado do agente (a que ele já tem na tela), que vale se o pedido não
    disser outra. `editing`: a segunda imagem é o dot atual e o pedido diz o que mudar.
    `references`: quantas imagens que o usuário anexou vêm depois dessas."""
    if editing:
        task = (
            "The second attached image is this character's current dot. Edit it according to the request below: keep the "
            "same character, shape, color, accessories and view; change only what is asked."
        )
        identity = f"Character: {_who(name, description)}."
    else:
        task = "Create one new, original plush dot character in the model's style for the character described below."
        body = f"Body shape, unless the request says otherwise: {shape.strip()}. " if shape.strip() else "Choose a simple body shape that suggests the role. "
        identity = f"Character: {_who(name, description)}. {body}Body color, unless the request says otherwise: {color}."
    if references:
        first = 3 if editing else 2
        many = references > 1
        which = f"images {first} to {first + references - 1}" if many else f"image {first}"
        task += (
            f" The attached {which} {'are references' if many else 'is a reference'} sent by the user: take from "
            f"{'them' if many else 'it'} only what the request asks (a shape, a color, an accessory, a creature...), remade as "
            f"plush in the model's style; never copy {'their' if many else 'its'} background or framing."
        )
    return "\n".join(
        [
            "Use the built-in image generation tool ($imagegen, GPT image generation) exactly once. "
            "Never draw the image with code or any other program; if the image tool is not available, "
            "stop and say so in one sentence.",
            task,
            DOT_STYLE,
            FRAMING,
            BACKGROUND,
            identity,
            f"What the user asked for (may be in Portuguese; follow it closely): {request.strip()}",
            "Copy the generated PNG to ./sprite.png exactly as generated: do not resize, crop, redraw or edit it "
            "(MÊTIS removes the background and frames it). Do not create or change any other file.",
            "When done, answer with one short sentence in Portuguese describing the dot.",
        ]
    )


def build_dot_pose_prompt(order: tuple[str, ...], name: str, description: str, request: str = "") -> str:
    """O pedido da folha de poses: o mesmo dot da imagem anexada nos seis estados, na ordem `order`,
    numa grade 3 × 2 de casas iguais."""
    cells = "\n".join(f"{index}. {DOT_POSES[state]}" for index, state in enumerate(order, start=1))
    extra = f"\n\nWhat the user asked for the poses (follow it, without changing the layout above): {request.strip()}" if request.strip() else ""
    return (
        "Use the $imagegen skill (the GPT image generator) to paint ONE image. Do not write code to draw it. "
        "Save the result as poses.png in the current folder.\n\n"
        f"The attached image is the dot of {_who(name, description)}: a soft 3D plush toy with short velvety fur and two "
        "glossy black eyes. Make a POSE SHEET of this SAME plush: one landscape 3:2 image (1536x1024) divided in a grid of "
        "3 columns by 2 rows, six cells of the same size, one pose per cell, in this order (top row from left to right, "
        f"then bottom row from left to right):\n{cells}\n\n"
        "In every cell: the very same plush as the attached picture (same shape, fur, color and accessories), the same "
        "light, the same straight front view and the same size as in cell 1, except where the pose itself stretches or "
        "flattens the body; the whole body visible, never cut; centered in its cell with a wide empty margin, never "
        "touching or crossing into another cell; its base on the same line near the bottom of the cell. Never add a mouth, "
        "a nose, eyebrows, arms, hands, legs or feet.\n\n"
        f"{BACKGROUND} No grid lines, borders, numbers, letters, symbols, effects or particles.{extra}"
    )
