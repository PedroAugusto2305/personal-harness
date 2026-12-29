"""Sprites dos agentes geradas por prompt: o GPT pinta (pelo Codex), a MÊTIS recorta.

Fluxo (docs/DESIGN.md, seção 4; estilo pintado na v1.11.0, pedido do Pedro):
1. `codex exec` usa a ferramenta de imagem do Codex (o gerador de imagens do GPT) e gera um
   PNG a partir do pedido. Toda sprite segue o MODELO: a imagem de referência que o Pedro
   escolheu (`assets/sprite-modelo.png`, arte pintada de jogo no estilo League of Legends, ou
   `~/.harness/agentes/sprites/modelo.png` se ele trocar) vai anexada como referência de
   estilo; do pedido vêm só as características do personagem. Num ajuste, a imagem anterior vai
   junto; numa repintura (sprite antiga em pixel art), a sprite antiga vai como referência do
   personagem.
2. Só vale imagem saída do gerador do GPT (`$CODEX_HOME/generated_images`): desenho feito por
   código não serve e vira erro.
3. O recorte (`cutout`) tira o fundo (a transparência do gerador ou, sem ela, o fundo liso, com
   borda suave e sem a cor do fundo vazando no contorno), corta no personagem e o põe num
   quadrado de SIZE px, centrado e apoiado no chão. Não há mais pixelização (era o estilo até a
   v1.10.0) nem folha de quadros: a sprite é um quadro só, e a respiração do movimento parado é
   feita pela MÊTIS na tela.
4. Os rascunhos ficam em ~/.harness/agentes/sprites/rascunhos/<trabalho>/ até alguém
   escolher um ("Usar esta").
5. Poses dos estados (v1.12.0, pedido do Pedro): a partir da sprite atual do agente, o GPT pinta
   numa imagem só uma folha 3 × 2 com o mesmo personagem parado, trabalhando, esperando você,
   dormindo, comemorando e com erro (`build_pose_prompt`). A MÊTIS separa as seis casas, recorta
   cada pose e a põe na escala da sprite atual, com os pés no mesmo lugar (`pose_cells`); a
   pose parada só mede a escala. A Casa troca a pose conforme o estado.
6. O outro visual, o dot de pelúcia (`look="dots"`), usa este mesmo caminho com o pedido e o modelo
   de `dots.py`. O rascunho guarda de qual visual é, e um não aparece na galeria do outro.
"""

from __future__ import annotations

import asyncio
import hashlib
import json
import time
import uuid
from collections import deque
from dataclasses import asdict, dataclass, field
from pathlib import Path

from .agents import POSES
from .codex_usage import end_codex
from .dots import build_dot_pose_prompt, build_dot_prompt, dot_model_image
from .modelos import codex_exec_model

#: Lado do quadrado da sprite final: nítida no palco da criação (até ~320 px de CSS em tela 2×)
#: e leve o bastante para as listas (abaixo do limite de 2 MB de agents.py).
SIZE = 640
#: Folga no alto do quadrado, para a respiração (que cresce a partir dos pés) não cortar a cabeça.
HEADROOM = 0.03
TIMEOUT_SECONDS = 360
MODEL = Path(__file__).parent / "assets" / "sprite-modelo.png"
#: Fundo pedido ao gerador quando ele não consegue a transparência: liso e fora da paleta greco-romana.
KEY_COLOR = "#FF00FF"
KEY_RGB = (255, 0, 255)
#: O outro fundo liso, para os dots vermelhos, rosa e roxos (o magenta comeria a cor deles).
GREEN_RGB = (0, 255, 0)
#: A faixa da borda que mistura fundo e personagem: a da pintura e a do pelo, com fios soltos.
PAINT_EDGE, FUR_EDGE = 4, 14
#: A sprite pronta de um trabalho, na pasta do rascunho.
SPRITE_FILE = "sprite-pintada.png"

STYLE = (
    "STYLE REFERENCE: the first attached image is the MÊTIS sprite model. Match it exactly in art style, "
    "not in identity: hand-painted 2D game character art in the style of League of Legends splash and "
    "champion art, painterly brushwork with soft blended shading, rich saturated colors, warm rim light, "
    "glossy gold and metal highlights, crisp readable silhouette, no pixel art and no visible pixel grid, "
    "no black cartoon outline. Stylized chibi-like proportions as in the model (large head, about 3 heads "
    "tall), full body standing, slight three-quarter front view, calm confident expression. "
    "Ancient Greek or Roman look (chiton, peplos, himation, toga or bronze armor, cloak with a round fibula "
    "clasp, Greek key meander trim, sandals), holding one object that symbolizes the character's role. "
    "Do NOT copy the reference character's hair, face, colors, wings or object unless the request asks for them, "
    "and do NOT copy its dark painted background or its floor glow. "
    f"Background: fully transparent; if the image tool cannot make it transparent, use one perfectly flat solid "
    f"{KEY_COLOR} magenta background, with no gradient, texture, vignette, floor, glow or shadow, and no magenta "
    "anywhere on the character. No text, no frame, no scenery, no shadow on the ground. "
    "The character will stand at its station in the Temple of Metis, the MÊTIS home scene (white and cream marble, "
    "gold and bronze, Ionic columns, warm sunlight by day and braziers by night, seen from a slightly high "
    "three-quarter angle), so it must fit there: light coming from "
    "the front-left, both feet visible and planted on the ground in a relaxed idle standing pose (still, not "
    "walking or attacking), nothing touching the ground besides the feet, and the held object close to the body."
)

#: v1.13.0: raio, fogo, aura e arma mágica pintados soltos em volta do corpo ficariam parados (e o
#: recorte joga fora o que não encosta na figura). A MÊTIS desenha os efeitos vivos em volta da
#: sprite; o GPT pinta a magia como um brilho preso à arma ou ao corpo, que a tela faz pulsar.
MAGIC = (
    "Magic, only if the request asks for it (lightning, electricity, fire, an aura, runes or a magic weapon): paint it "
    "as a bright glow in one vivid saturated color, attached to the weapon, the hands or close around the body, with a "
    "white-hot core; never as loose bolts, sparks, particles or smoke floating away from the figure. MÊTIS animates the "
    "moving bolts, sparks and aura around the sprite on its own."
)

CANVAS = (
    "One single character only (no sprite sheet, no extra poses or views): portrait canvas 2:3 (1024x1536), "
    "the character centered, the whole body inside the canvas with a small margin, filling most of the height."
)


def model_image(home: Path | None = None, look: str = "arte") -> Path:
    """O modelo em uso: o que o Pedro trocou em ~/.harness, senão o que vem com a MÊTIS."""
    if look == "dots":
        return dot_model_image(home)
    if home is not None:
        custom = home / "agentes" / "sprites" / "modelo.png"
        if custom.is_file():
            return custom
    return MODEL


def build_prompt(request: str, name: str, description: str, color: str, editing: bool, restyle: bool = False, references: int = 0) -> str:
    """Instrução completa para o `codex exec`. O pedido do usuário vai no fim, como está.
    `editing`: a segunda imagem é a sprite atual (já pintada) e o pedido diz o que mudar.
    `restyle`: a segunda imagem é a sprite antiga em pixel art, a ser repintada no estilo novo.
    `references`: quantas imagens que o usuário anexou vêm depois dessas (v1.12.0)."""
    who = name.strip() or "a new agent"
    role = f", whose role is: {description.strip()}" if description.strip() else ""
    if restyle:
        task = (
            "The second attached image is this character's OLD sprite, drawn in an old pixel-art style (it may be "
            "tiny, blocky or a sheet of several frames; use only the first frame). Repaint the SAME character in the "
            "model's painted style: keep its identity exactly (hair, face, skin, clothing, armor, colors, wings or "
            "other features, and the held object), but drop the pixel art, the black outline and the chibi pixel "
            "look. Do not add or remove anything."
        )
    elif editing:
        task = (
            "The second attached image is this character's current sprite. Edit it according to the request below: "
            "keep the same character, pose and the model's painted style; change only what is asked."
        )
    else:
        task = "Create one new character sprite in the model's style for the character described below."
    if references:
        first = 3 if (editing or restyle) else 2
        which = f"image {first}" if references == 1 else f"images {first} to {first + references - 1}"
        task += (
            f" The attached {which} {'is a reference' if references == 1 else 'are references'} sent by the user: "
            f"take from {'it' if references == 1 else 'them'} only what the request asks (an outfit, a weapon, a hairstyle, "
            "a color, a creature...), repainted in the model's style; never copy "
            f"{'its' if references == 1 else 'their'} art style, background or framing."
        )
    return "\n".join(
        [
            "Use the built-in image generation tool ($imagegen, GPT image generation) exactly once. "
            "Never draw the image with code or any other program; if the image tool is not available, "
            "stop and say so in one sentence.",
            task,
            STYLE,
            MAGIC,
            CANVAS,
            f"Main clothing or accent color, unless the request says otherwise: {color}.",
            f"Character: {who}{role}.",
            f"Characteristics requested by the user (may be in Portuguese; follow them closely): {request.strip()}",
            "Copy the generated PNG to ./sprite.png exactly as generated: do not resize, crop, redraw or edit it "
            "(MÊTIS removes the background and frames it). Do not create or change any other file.",
            "When done, answer with one short sentence in Portuguese describing the sprite.",
        ]
    )


# --- recorte -----------------------------------------------------------------


def _open(data: bytes):
    import io

    from PIL import Image

    return Image.open(io.BytesIO(data)).convert("RGBA")


def _flat_background(rgb):
    """A cor do fundo liso, tirada da moldura da imagem, ou None se a moldura não é lisa (o
    gerador pintou um cenário): aí não há como recortar sem estragar o personagem."""
    import numpy as np

    h, w = rgb.shape[:2]
    band = max(2, min(h, w) // 100)
    ring = np.concatenate(
        [rgb[:band].reshape(-1, 3), rgb[-band:].reshape(-1, 3), rgb[:, :band].reshape(-1, 3), rgb[:, -band:].reshape(-1, 3)]
    ).astype(int)
    bg = np.median(ring, axis=0)
    near = np.abs(ring - bg).sum(axis=1) <= 60
    return bg if near.mean() >= 0.85 else None


def _shift(a, dy: int, dx: int):
    """O array deslocado de (dy, dx), com zero (ou False) no que entra pela borda."""
    import numpy as np

    out = np.zeros_like(a)
    h, w = a.shape[:2]
    out[max(dy, 0) : h + min(dy, 0), max(dx, 0) : w + min(dx, 0)] = a[max(-dy, 0) : h + min(-dy, 0), max(-dx, 0) : w + min(-dx, 0)]
    return out


NEIGHBORS = ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1))


def _matte(rgb, bg, fill: int = 96, band: int = PAINT_EDGE):
    """Alfa do personagem num fundo liso. O fundo é o que se parece com a cor do fundo e está
    ligado às bordas (o miolo do personagem pode ter um tom parecido sem ser fundo). Na faixa de
    `band` px em volta dele, a borda suavizada do gerador mistura fundo e personagem: a cor do
    personagem ali vem do miolo vizinho, o alfa sai de quanto o pixel anda do fundo até essa cor,
    e a cor final perde a parte do fundo (sem halo rosa)."""
    import numpy as np
    from PIL import Image, ImageDraw

    color = rgb.astype(float)
    dist = np.abs(color - bg).sum(axis=2)
    h, w = dist.shape
    # .copy(): a imagem feita do array divide a memória com ele, e o preenchimento não escreve nela.
    candidate = Image.fromarray(np.where(dist < fill, 255, 0).astype("uint8"), "L").copy()
    border = [(x, 0) for x in range(w)] + [(x, h - 1) for x in range(w)] + [(0, y) for y in range(h)] + [(w - 1, y) for y in range(h)]
    for seed in border:
        if candidate.getpixel(seed) == 255:
            ImageDraw.floodfill(candidate, seed, 128)
    outside = np.asarray(candidate) == 128
    # No fundo pedido ao gerador (magenta ou verde, cor que o personagem não usa), os bolsões fechados
    # entre mechas de cabelo, asas ou braços também são fundo, mesmo sem ligação com a borda.
    magenta = np.abs(np.asarray(bg, dtype=float) - KEY_RGB).sum() < 60
    green = np.abs(np.asarray(bg, dtype=float) - GREEN_RGB).sum() < 60
    if magenta or green:
        outside |= dist < fill
    near = outside.copy()
    for _ in range(band):
        near = near | np.any([_shift(near, dy, dx) for dy, dx in NEIGHBORS[:4]], axis=0)
    edge = near & ~outside
    unknown = outside | edge
    # A cor do personagem empurrada do miolo para a faixa da borda, um anel por vez (média dos vizinhos).
    fg = np.where(unknown[..., None], 0.0, color)
    known = ~unknown
    for _ in range(band + 2):
        total = np.zeros_like(fg)
        count = np.zeros((h, w))
        for dy, dx in NEIGHBORS:
            k = _shift(known, dy, dx)
            total += _shift(fg, dy, dx) * k[..., None]
            count += k
        grow = ~known & (count > 0)
        fg[grow] = total[grow] / count[grow][:, None]
        known = known | grow
    span = fg - bg
    norm = (span**2).sum(axis=2)
    alpha = np.ones((h, w))
    ok = unknown & known & (norm > 900)  # cor do personagem bem diferente do fundo: dá para medir
    alpha[ok] = np.clip(((color - bg) * span).sum(axis=2)[ok] / norm[ok], 0.0, 1.0)
    alpha[unknown & ~ok] = np.clip((dist[unknown & ~ok] - 24) / (fill - 24), 0.0, 1.0)
    alpha[outside & (dist < 24)] = 0.0
    # Tira a cor do fundo misturada no contorno: c = (c - (1 - a)·fundo) / a.
    soft = unknown & (alpha > 0.02) & (alpha < 1)
    a = alpha[soft][:, None]
    color[soft] = np.clip((color[soft] - (1 - a) * bg) / a, 0, 255)
    if magenta:
        # O que ainda puxa para o magenta na borda (vermelho e azul acima do verde) volta ao neutro.
        spill = np.clip(np.minimum(color[..., 0], color[..., 2]) - color[..., 1], 0, None) * unknown
        color[..., 0] -= spill
        color[..., 2] -= spill
    elif green:
        color[..., 1] -= np.clip(color[..., 1] - np.maximum(color[..., 0], color[..., 2]), 0, None) * unknown
    return color.astype("uint8"), (alpha * 255).round().astype("uint8")


def _alpha(rgba, band: int = PAINT_EDGE):
    """Cor e alfa do que o gerador pintou: a transparência dele ou, sem ela, o recorte do fundo liso."""
    if rgba[..., 3].min() < 200:  # o gerador já deu a transparência
        return rgba[..., :3], rgba[..., 3]
    bg = _flat_background(rgba[..., :3])
    if bg is None:
        raise ValueError("o GPT pintou um cenário no fundo e não dá para recortar o personagem; tente de novo")
    return _matte(rgba[..., :3], bg, band=band)


def cutout(data: bytes, size: int = SIZE, band: int = PAINT_EDGE) -> bytes:
    """Imagem do gerador → PNG quadrado de `size` px com o personagem pintado, fundo
    transparente, centrado e apoiado no chão, sem perder a suavidade da pintura."""
    import io

    import numpy as np
    from PIL import Image

    color, alpha = _alpha(np.asarray(_open(data)), band)
    # Restos soltos de quase nada (poeira da borda) não contam para o recorte.
    solid = alpha > 24
    if not solid.any():
        raise ValueError("a imagem não tem personagem visível")
    ys, xs = np.nonzero(solid)
    top, bottom, left, right = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
    figure = Image.fromarray(np.dstack([color, alpha])[top:bottom, left:right].astype("uint8"), "RGBA")
    fh, fw = figure.size[1], figure.size[0]
    room = size * (1 - HEADROOM)
    scale = min(room / fh, size / fw)
    nw, nh = max(1, round(fw * scale)), max(1, round(fh * scale))
    # Reduz com o alfa pré-multiplicado: sem franja escura nem clara em volta.
    figure = figure.convert("RGBa").resize((nw, nh), Image.Resampling.LANCZOS).convert("RGBA")
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    # Sem máscara: o quadrado é transparente, e colar com a própria máscara elevaria o alfa da
    # borda ao quadrado (contorno mais fino e escuro).
    canvas.paste(figure, ((size - nw) // 2, size - nh))
    out = io.BytesIO()
    canvas.save(out, format="PNG", optimize=True)
    return out.getvalue()


def old_sprite_reference(png: bytes, side: int = 768, smooth: bool = False) -> bytes:
    """A sprite antiga (pixel art pequena) aumentada sem borrar, num fundo neutro, para o GPT ver
    o personagem que vai repintar. `smooth`: uma sprite já pintada (a atual de um agente, para
    ajustar), aumentada suave."""
    import io

    from PIL import Image

    src = _open(png)
    if smooth:
        k = side / max(src.size)
        big = src.resize((max(1, round(src.size[0] * k)), max(1, round(src.size[1] * k))), Image.Resampling.LANCZOS)
    else:
        k = max(1, side // max(src.size))
        big = src.resize((src.size[0] * k, src.size[1] * k), Image.Resampling.NEAREST)
    canvas = Image.new("RGBA", (max(side, big.size[0]), max(side, big.size[1])), (236, 232, 224, 255))
    canvas.alpha_composite(big, ((canvas.size[0] - big.size[0]) // 2, (canvas.size[1] - big.size[1]) // 2))
    out = io.BytesIO()
    canvas.convert("RGB").save(out, format="PNG")
    return out.getvalue()


#: Imagens de referência que o usuário pode anexar a um pedido, e o lado máximo de cada uma.
MAX_REFERENCES = 3
REFERENCE_SIDE = 1536


def user_reference(data: bytes) -> bytes:
    """Uma imagem que o usuário anexou como referência: vira PNG RGB, no máximo REFERENCE_SIDE px
    de lado (fundo transparente vira o neutro das referências). ValueError se não for imagem."""
    import io

    from PIL import Image, UnidentifiedImageError

    try:
        src = Image.open(io.BytesIO(data))
        src.load()
    except (UnidentifiedImageError, OSError) as exc:
        raise ValueError("a referência precisa ser uma imagem (PNG, JPEG, WebP…)") from exc
    src = src.convert("RGBA")
    k = min(1.0, REFERENCE_SIDE / max(src.size))
    if k < 1:
        src = src.resize((max(1, round(src.size[0] * k)), max(1, round(src.size[1] * k))), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", src.size, (236, 232, 224, 255))
    canvas.alpha_composite(src)
    out = io.BytesIO()
    canvas.convert("RGB").save(out, format="PNG")
    return out.getvalue()


def codex_error(stderr: str) -> str:
    """O motivo de o Codex não entregar, tirado da saída de erro: a última linha "ERROR: …" (ex.:
    o limite de uso da conta, com a hora em que volta) e, sem ela, a última linha com texto. A
    última linha sozinha costuma ser ruído (tempo de um hook, aviso de plugin)."""
    lines = [line.strip() for line in stderr.splitlines() if line.strip()]
    errors = [line.split("ERROR:", 1)[1].strip() for line in lines if "ERROR:" in line and "rmcp::" not in line]
    if errors:
        return errors[-1]
    return lines[-1] if lines else ""


def generated_since(codex_home: Path, since: float) -> list[Path]:
    """As imagens que o Codex guardou em $CODEX_HOME/generated_images desde um instante."""
    folder = codex_home / "generated_images"
    if not folder.is_dir():
        return []
    found = []
    for path in folder.rglob("*.png"):
        try:
            if path.stat().st_mtime >= since:
                found.append(path)
        except OSError:
            continue
    return sorted(found, key=lambda p: p.stat().st_mtime)


def pick_generated(candidates: list[Path], copy: Path | None, claimed: set[str]) -> Path | None:
    """Qual imagem do gerador é deste pedido. A pasta é dividida com outros usos do Codex: vale a
    idêntica à cópia que o Codex pôs no pedido; sem cópia igual (ele reduziu), a mais nova que
    nenhum outro pedido usou. Desenho que não está na pasta não serve (não saiu do GPT)."""
    free = [p for p in candidates if str(p) not in claimed]
    if copy is not None and copy.is_file():
        digest = hashlib.sha256(copy.read_bytes()).hexdigest()
        for path in reversed(free):
            if hashlib.sha256(path.read_bytes()).hexdigest() == digest:
                return path
    return free[-1] if free else None


# --- poses dos estados (v1.12.0) ---------------------------------------------

#: A folha de poses, 3 colunas × 2 linhas, nesta ordem (de cima, da esquerda para a direita). A
#: primeira, parado, é a sprite de novo: só serve para medir a escala das outras.
POSE_SHEET = ("idle", *POSES)
POSE_COLS, POSE_ROWS = 3, 2
POSE_FILE = "pose-{}.png"

POSE_TEXT = {
    "idle": "standing relaxed, exactly like the attached sprite (this pose only fixes the size)",
    "working": "working hard and focused, busy with their object or craft (writing, calculating, forging, studying...), standing",
    "waiting": "waiting for the user: looking at the viewer, one hand raised as if calling or asking a question, attentive face",
    "sleeping": "asleep: sitting on the floor or leaning on their object, eyes closed, head tilted, peaceful",
    "done": "celebrating a finished task: arms (or the object) raised high in victory, a big happy smile",
    "error": "something went wrong: worried and frustrated, a hand on the forehead, the object lowered",
}


def build_pose_prompt(name: str, description: str, color: str, request: str = "") -> str:
    """O pedido da folha de poses: o mesmo personagem da sprite anexada em seis poses, numa
    grade 3 × 2 de casas iguais, cada pose dentro da sua casa, num fundo magenta liso."""
    who = name.strip() or "the character"
    about = f" ({description.strip()})" if description.strip() else ""
    order = "\n".join(f"{index}. {POSE_TEXT[state]}" for index, state in enumerate(POSE_SHEET, start=1))
    extra = f"\n\nWhat the user asked for the poses (follow it, without changing the layout above): {request.strip()}" if request.strip() else ""
    return (
        "Use the $imagegen skill (the GPT image generator) to paint ONE image. Do not write code to draw it. "
        "Save the result as poses.png in the current folder.\n\n"
        f"The attached image is the sprite of {who}{about}, a Greco-Roman character of MÊTIS, hand-painted 2D game art "
        "in the style of League of Legends. Paint a POSE SHEET of this SAME character: one landscape 3:2 image (1536x1024) "
        "divided in a grid of 3 columns by 2 rows, six cells of the same size, one full-body pose per cell, in this order "
        "(top row from left to right, then bottom row from left to right):\n"
        f"{order}\n\n"
        "In every cell: the very same character as the attached sprite (same face, hair, body, outfit, armor, colors, "
        f"object and proportions; the {color} accents stay), the same painterly style, the same three-quarter view and the "
        "same size as in cell 1 (smaller only when sitting); the whole body from head to feet, never cut; centered in its "
        "cell with a clear empty margin, never touching or crossing into another cell; feet on the same ground line near "
        "the bottom of the cell.\n\n"
        "Background: one flat, solid magenta (#FF00FF) for the whole sheet. No grid lines, no borders, no floor, no "
        "shadows on the ground, no effects or particles, no text, no numbers, no letters, no labels, no watermark." + extra
    )


def _cuts(profile, parts: int) -> list[int]:
    """Onde cortar a folha em `parts` faixas iguais: perto de cada divisão, a linha com menos
    personagem (o vão entre duas poses). Uma pose que passou um pouco da casa não sai cortada."""
    import numpy as np

    n = len(profile)
    reach = max(1, n // (parts * 4))
    cuts = [0]
    for k in range(1, parts):
        mid = n * k // parts
        lo, hi = max(1, mid - reach), min(n - 1, mid + reach)
        # Empate entre linhas vazias: a mais perto da divisão.
        score = profile[lo:hi].astype(float) + np.abs(np.arange(lo, hi) - mid) / reach * 0.5
        cuts.append(lo + int(np.argmin(score)))
    cuts.append(n)
    return cuts


def _main_figure(solid):
    """Só o personagem da casa: tira o que entra pela borda dela (um pedaço da pose vizinha) e a
    poeira. As partes soltas do próprio personagem (um objeto que ele segura afastado) ficam."""
    import numpy as np
    from PIL import Image, ImageDraw

    h, w = solid.shape
    f = 4  # os componentes são achados numa versão 4× menor (rápido e liga o que quase encosta)
    ph, pw = -(-h // f) * f, -(-w // f) * f
    padded = np.zeros((ph, pw), bool)
    padded[:h, :w] = solid
    small = padded.reshape(ph // f, f, pw // f, f).any(axis=(1, 3))
    # .copy(): a imagem feita do array divide a memória com ele, e o preenchimento não escreve nela.
    marks = Image.fromarray(np.where(small, 255, 0).astype("uint8"), "L").copy()
    count = 0
    while count < 250:
        free = np.argwhere(np.asarray(marks) == 255)
        if not len(free):
            break
        count += 1
        ImageDraw.floodfill(marks, (int(free[0][1]), int(free[0][0])), count)
    labels = np.asarray(marks).astype(int)
    labels[labels == 255] = 0  # passou de 250 pedaços: o resto é poeira
    if not count:
        return solid
    sizes = np.bincount(labels.ravel(), minlength=count + 1)
    sizes[0] = 0
    main = int(np.argmax(sizes))
    edge = set(np.unique(np.concatenate([labels[0], labels[-1], labels[:, 0], labels[:, -1]]).tolist())) - {0}
    keep = np.zeros(count + 1, bool)
    for label in range(1, count + 1):
        keep[label] = label == main or (sizes[label] >= sizes[main] * 0.015 and label not in edge)
    big = np.repeat(np.repeat(keep[labels], f, axis=0), f, axis=1)[:h, :w]
    return solid & big


def _feet_x(alpha) -> float:
    """O meio dos pés: a média horizontal do alfa no décimo de baixo da figura."""
    import numpy as np

    rows = max(1, alpha.shape[0] // 10)
    foot = alpha[-rows:].astype(float).sum(axis=0)
    total = foot.sum()
    return float((foot * np.arange(len(foot))).sum() / total) if total else alpha.shape[1] / 2


def _sprite_metrics(png: bytes, size: int) -> tuple[float, float]:
    """A altura da figura e o meio dos pés na sprite atual, em px de um quadro de `size`."""
    import numpy as np

    img = _open(png)
    alpha = np.asarray(img)[..., 3]
    scale = size / max(img.size)
    ys, xs = np.nonzero(alpha > 24)
    if not len(ys):
        return size * (1 - HEADROOM), size / 2
    top, bottom, left, right = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
    return (bottom - top) * scale, (left + _feet_x(alpha[top:bottom, left:right])) * scale


def pose_cells(sheet: bytes, current: bytes, size: int = SIZE, band: int = PAINT_EDGE) -> dict[str, bytes]:
    """Folha de poses do gerador → um PNG de `size` px por estado (sem o parado). Cada pose sai
    recortada, na escala da sprite atual (a pose parada da folha mede quanto aumentar ou reduzir)
    e com o meio dos pés onde estão os da sprite atual: trocar de pose não faz o personagem
    crescer nem escorregar. Uma pose maior que o quadro (os braços para cima) é reduzida só ela."""
    import io

    import numpy as np
    from PIL import Image

    color, alpha = _alpha(np.asarray(_open(sheet)), band)
    solid = alpha > 24
    rows = _cuts(solid.sum(axis=1), POSE_ROWS)
    figures = []
    for r in range(POSE_ROWS):
        y0, y1 = rows[r], rows[r + 1]
        cols = _cuts(solid[y0:y1].sum(axis=0), POSE_COLS)
        for c in range(POSE_COLS):
            x0, x1 = cols[c], cols[c + 1]
            mask = _main_figure(solid[y0:y1, x0:x1])
            if mask.sum() < (y1 - y0) * (x1 - x0) * 0.01:
                raise ValueError("o GPT não pintou as seis poses separadas; tente de novo")
            ys, xs = np.nonzero(mask)
            top, bottom, left, right = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
            cell_alpha = np.where(mask, alpha[y0:y1, x0:x1], 0)[top:bottom, left:right]
            figures.append((color[y0:y1, x0:x1][top:bottom, left:right], cell_alpha))
    height, feet = _sprite_metrics(current, size)
    scale = height / figures[0][1].shape[0]
    out: dict[str, bytes] = {}
    for state, (rgb, a) in zip(POSE_SHEET, figures):
        if state == "idle":
            continue
        fh, fw = a.shape
        s = min(scale, size * (1 - HEADROOM) / fh, size / fw)
        nw, nh = max(1, round(fw * s)), max(1, round(fh * s))
        figure = Image.fromarray(np.dstack([rgb, a]).astype("uint8"), "RGBA")
        figure = figure.convert("RGBa").resize((nw, nh), Image.Resampling.LANCZOS).convert("RGBA")
        x = min(max(round(feet - _feet_x(a) * s), 0), size - nw)
        canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        canvas.paste(figure, (x, size - nh))
        buffer = io.BytesIO()
        canvas.save(buffer, format="PNG", optimize=True)
        out[state] = buffer.getvalue()
    return out


# --- trabalhos ---------------------------------------------------------------


@dataclass
class SpriteJob:
    id: str
    prompt: str
    base: str | None
    status: str = "running"  # running → done | error
    #: Quadros do movimento parado. Desde o estilo pintado (v1.11.0) é sempre 0: a sprite é um
    #: quadro só e a MÊTIS a faz respirar na tela. Fica no formato por compatibilidade.
    frames: int = 0
    #: Repintura: o trabalho redesenha no estilo novo a sprite antiga (pixel art) de um agente.
    restyle: bool = False
    error: str | None = None
    note: str = ""
    created_at: float = field(default_factory=time.time)
    finished_at: float | None = None
    #: v1.12.0: o agente do rascunho (para a galeria dele), se o pedido saiu do editor de um agente.
    agent: str | None = None
    #: O nome do personagem no pedido (os rascunhos de antes da v1.12.0 só têm o nome).
    name: str = ""
    #: Ajuste da sprite atual do agente (a imagem dele foi junto como a anterior).
    from_agent: bool = False
    #: Quantas imagens de referência o usuário anexou.
    refs: int = 0
    #: Quando o GPT começou de fato (os pedidos esperam a vez, um de cada vez); None = na fila.
    started_at: float | None = None
    #: "sprite" (um rascunho de sprite) ou "poses" (a folha de poses dos estados de um agente).
    kind: str = "sprite"
    #: De qual visual é o desenho: "arte" (a arte pintada) ou "dots" (o dot de pelúcia).
    look: str = "arte"

    def to_dict(self) -> dict:
        return asdict(self)


class SpriteStudio:
    def __init__(self, home: Path, codex_env) -> None:
        """`codex_env()` devolve (executável, ambiente) da conta do Codex em uso."""
        self.home = home
        self.dir = home / "agentes" / "sprites" / "rascunhos"
        self.codex_env = codex_env
        self.jobs: dict[str, SpriteJob] = {}
        self._order: deque[str] = deque(maxlen=200)
        self._tasks: set[asyncio.Task] = set()
        # Um pedido de cada vez: a pasta de imagens do Codex é uma só, e dois juntos trocariam as imagens.
        self._turn: asyncio.Lock | None = None
        self._claimed: set[str] = set()
        self._running: dict[str, asyncio.Task] = {}
        self._load()

    def _load(self) -> None:
        """v1.12.0: os rascunhos prontos de antes (o núcleo reiniciou) voltam para a galeria: cada
        pasta com o pedido e a sprite pintada vira um trabalho pronto, do mais velho ao mais novo."""
        if not self.dir.is_dir():
            return
        found: list[SpriteJob] = []
        for folder in self.dir.iterdir():
            sprite, asked = folder / SPRITE_FILE, folder / "pedido.json"
            if not (folder.name.isalnum() and sprite.is_file() and asked.is_file()):
                continue
            try:
                data = json.loads(asked.read_text(encoding="utf-8"))
                reply = folder / "resposta.txt"
                done = sprite.stat().st_mtime
                found.append(
                    SpriteJob(
                        id=folder.name,
                        prompt=str(data.get("prompt") or ""),
                        base=data.get("base") or None,
                        status="done",
                        restyle=bool(data.get("restyle")),
                        note=reply.read_text(encoding="utf-8").strip()[:300] if reply.is_file() else "",
                        created_at=float(data.get("created_at") or asked.stat().st_mtime),
                        finished_at=done,
                        agent=data.get("agent") or None,
                        name=str(data.get("name") or ""),
                        from_agent=bool(data.get("from_agent")),
                        refs=int(data.get("refs") or 0),
                        started_at=float(data.get("created_at") or asked.stat().st_mtime),
                        look="dots" if data.get("look") == "dots" else "arte",
                    )
                )
            except (OSError, ValueError, TypeError):
                continue
        for job in sorted(found, key=lambda j: j.created_at)[-(self._order.maxlen or 200) :]:
            self.jobs[job.id] = job
            self._order.append(job.id)

    def history(self, agent: str | None = None, name: str = "", look: str = "arte") -> list[SpriteJob]:
        """Os rascunhos de um agente num visual, do mais novo ao mais velho: os que levam o id dele e
        os de antes da v1.12.0 (sem id) com o mesmo nome."""
        name = name.strip().casefold()
        out = []
        for job in self.jobs.values():
            if job.status == "error" or job.kind != "sprite" or job.look != look:
                continue
            if (agent and job.agent == agent) or (name and not job.agent and job.name.strip().casefold() == name):
                out.append(job)
        return sorted(out, key=lambda j: j.created_at, reverse=True)

    def cancel(self, job_id: str) -> bool:
        """Para um pedido em andamento ou na fila (o Codex sai junto). False se já tinha acabado."""
        task = self._running.get(job_id)
        if task is None or task.done():
            return False
        task.cancel()
        return True

    def job_dir(self, job_id: str) -> Path:
        if not job_id or not job_id.isalnum():
            raise KeyError(job_id)
        return self.dir / job_id

    def image(self, job_id: str, anim: bool = False) -> Path | None:
        """A sprite de um trabalho pronto. A tira do movimento parado (`anim`) não existe mais no
        estilo pintado: fica None, e quem usa a sprite fica só com a imagem parada."""
        job = self.jobs.get(job_id)
        if anim:
            return None
        path = self.job_dir(job_id) / SPRITE_FILE
        return path if job and job.status == "done" and path.is_file() else None

    def pose_image(self, job_id: str, state: str) -> Path | None:
        """Uma pose de uma folha de poses pronta (v1.12.0)."""
        job = self.jobs.get(job_id)
        if job is None or job.kind != "poses" or job.status != "done" or state not in POSES:
            return None
        path = self.job_dir(job_id) / POSE_FILE.format(state)
        return path if path.is_file() else None

    def start_poses(self, agent: str, name: str, description: str, color: str, current: bytes, on_change, request: str = "", look: str = "arte") -> SpriteJob:
        """v1.12.0: as poses dos estados de um agente, pintadas a partir da sprite atual dele (um
        desenho só: a folha 3 × 2). `request`: o que o Pedro quiser a mais nas poses."""
        job = SpriteJob(id=uuid.uuid4().hex[:12], prompt=request.strip(), base=None, agent=agent, name=name.strip(), kind="poses", look=look)
        self.jobs[job.id] = job
        self._order.append(job.id)
        folder = self.job_dir(job.id)
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "atual.png").write_bytes(old_sprite_reference(current, side=1024, smooth=True))
        # A sprite de que as poses saíram: mede a escala e diz se elas ainda valem para o agente.
        (folder / "sprite-atual.png").write_bytes(current)
        self._launch(job, name, description, color, on_change)
        return job

    def poses_source(self, job_id: str) -> bytes | None:
        path = self.job_dir(job_id) / "sprite-atual.png"
        return path.read_bytes() if path.is_file() else None

    def start(
        self,
        prompt: str,
        name: str,
        description: str,
        color: str,
        base: str | None,
        on_change,
        old_sprite: bytes | None = None,
        *,
        agent: str | None = None,
        current: bytes | None = None,
        references: list[bytes] | tuple[bytes, ...] = (),
        look: str = "arte",
        shape: str = "",
    ) -> SpriteJob:
        """Um pedido de sprite. `base`: o rascunho a ajustar. `old_sprite`: a sprite antiga (pixel
        art) de um agente, para repintar o mesmo personagem no estilo novo. `current`: a sprite
        atual do agente (já pintada), para ajustá-la. `references`: imagens que o usuário anexou
        (já convertidas por `user_reference`). `agent`: de quem é o rascunho, para a galeria.
        `look`: o visual (o ajuste de um rascunho segue o dele). `shape`: a forma do dot."""
        if base and not self.image(base):
            raise KeyError(base)
        if base:
            look = self.jobs[base].look
        if len(references) > MAX_REFERENCES:
            raise ValueError(f"no máximo {MAX_REFERENCES} imagens de referência")
        job = SpriteJob(
            id=uuid.uuid4().hex[:12],
            prompt=prompt.strip(),
            base=base,
            restyle=old_sprite is not None,
            agent=agent,
            name=name.strip(),
            from_agent=current is not None and not base and old_sprite is None,
            refs=len(references),
            look=look,
        )
        self.jobs[job.id] = job
        self._order.append(job.id)
        folder = self.job_dir(job.id)
        if old_sprite is not None or job.from_agent or references:
            folder.mkdir(parents=True, exist_ok=True)
        if old_sprite is not None:
            (folder / "antiga.png").write_bytes(old_sprite_reference(old_sprite))
        elif job.from_agent:
            (folder / "atual.png").write_bytes(old_sprite_reference(current, side=1024, smooth=True))
        for index, data in enumerate(references, start=1):
            (folder / f"referencia-{index}.png").write_bytes(data)
        self._launch(job, name, description, color, on_change, shape)
        return job

    def _launch(self, job: SpriteJob, name: str, description: str, color: str, on_change, shape: str = "") -> None:
        task = asyncio.create_task(self._run(job, name, description, color, on_change, shape))
        self._tasks.add(task)
        self._running[job.id] = task
        task.add_done_callback(self._tasks.discard)
        task.add_done_callback(lambda _t, key=job.id: self._running.pop(key, None))

    async def _run(self, job: SpriteJob, name: str, description: str, color: str, on_change, shape: str = "") -> None:
        folder = self.job_dir(job.id)
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "pedido.json").write_text(
            json.dumps(
                {
                    "prompt": job.prompt,
                    "base": job.base,
                    "restyle": job.restyle,
                    "name": name,
                    "color": color,
                    "agent": job.agent,
                    "from_agent": job.from_agent,
                    "refs": job.refs,
                    "kind": job.kind,
                    "look": job.look,
                    "created_at": job.created_at,
                },
                ensure_ascii=False,
            ),
            encoding="utf-8",
        )
        if self._turn is None:
            self._turn = asyncio.Lock()
        try:
            async with self._turn:
                job.started_at = time.time()
                on_change(job)
                await self._draw(job, folder, name, description, color, shape)
            job.status = "done"
        except asyncio.CancelledError:
            job.status, job.error = "error", "cancelado"
        except Exception as exc:  # qualquer falha vira mensagem no chat
            job.status, job.error = "error", str(exc)
        finally:
            job.finished_at = time.time()
            on_change(job)

    async def _draw(self, job: SpriteJob, folder: Path, name: str, description: str, color: str, shape: str = "") -> None:
        started = time.time()
        executable, env = self.codex_env()
        if not executable:
            raise RuntimeError("o Codex não está instalado (comando codex não encontrado)")
        codex_home = Path(env.get("CODEX_HOME") or Path.home() / ".codex")
        dots = job.look == "dots"
        edge = FUR_EDGE if dots else PAINT_EDGE
        args = [
            executable,
            "exec",
            *codex_exec_model(codex_home),
            "--skip-git-repo-check",
            "--ephemeral",
            "--sandbox",
            "workspace-write",
            "-c",
            'approval_policy="never"',
            "-C",
            str(folder),
            "-o",
            str(folder / "resposta.txt"),
        ]
        if job.kind == "poses":
            # As poses: só a sprite atual vai, e ela mesma dá o estilo.
            args += ["-i", str(folder / "atual.png")]
            prompt = build_dot_pose_prompt(POSE_SHEET, name, description, job.prompt) if dots else build_pose_prompt(name, description, color, job.prompt)
            drawn = folder / "poses.png"
        else:
            # O modelo vai sempre; no ajuste, a sprite anterior vai em segundo (a recortada, com o
            # personagem inteiro); na repintura, a sprite antiga aumentada.
            model = model_image(self.home, job.look)
            if dots:
                # O modelo dos dots é recortado: vai num fundo neutro, para o GPT não ler o transparente como preto.
                (folder / "modelo.png").write_bytes(old_sprite_reference(model.read_bytes(), side=768, smooth=True))
                model = folder / "modelo.png"
            args += ["-i", str(model)]
            if job.restyle:
                args += ["-i", str(folder / "antiga.png")]
            elif job.base:
                args += ["-i", str(self.job_dir(job.base) / "original.png")]
            elif job.from_agent:
                args += ["-i", str(folder / "atual.png")]
            for index in range(1, job.refs + 1):
                args += ["-i", str(folder / f"referencia-{index}.png")]
            editing = bool(job.base) or job.from_agent
            if dots:
                prompt = build_dot_prompt(job.prompt, name, description, color, shape, editing=editing, references=job.refs)
            else:
                prompt = build_prompt(job.prompt, name, description, color, editing=editing, restyle=job.restyle, references=job.refs)
            drawn = folder / "sprite.png"
        # "--": as imagens aceitam vários valores, e o pedido não pode virar mais uma.
        args += ["--", prompt]
        proc = await asyncio.create_subprocess_exec(
            *args,
            stdin=asyncio.subprocess.DEVNULL,
            stdout=asyncio.subprocess.DEVNULL,
            stderr=asyncio.subprocess.PIPE,
            env=env,
            start_new_session=True,  # no tempo esgotado, o binário nativo sai junto (ver end_codex)
        )
        try:
            _, err = await asyncio.wait_for(proc.communicate(), TIMEOUT_SECONDS)
        except TimeoutError:
            await end_codex(proc, grace=0)
            raise RuntimeError("o Codex demorou mais de 6 minutos") from None
        except asyncio.CancelledError:
            # Cancelado na tela: o Codex sai junto, e a imagem dele (se saiu) não vira rascunho.
            await end_codex(proc, grace=0)
            raise
        # Só vale a imagem que saiu do gerador do GPT (a original em alta, guardada pelo Codex):
        # um sprite.png sem ela foi desenhado por código e não segue o modelo.
        produced = pick_generated(generated_since(codex_home, started - 1), drawn, self._claimed) or folder / "nao-gerada.png"
        if not produced.is_file() and drawn.is_file():
            raise RuntimeError("o Codex não usou o gerador de imagens do GPT (a imagem foi feita de outro jeito); tente de novo")
        if not produced.is_file():
            reply = folder / "resposta.txt"
            detail = reply.read_text(encoding="utf-8").strip() if reply.is_file() else ""
            if not detail and err:
                detail = codex_error(err.decode("utf-8", "replace"))
            raise RuntimeError(f"o Codex não entregou a imagem{': ' + detail[:300] if detail else ''}")
        self._claimed.add(str(produced))
        raw = produced.read_bytes()
        (folder / "original.png").write_bytes(raw)
        if job.kind == "poses":
            cells = await asyncio.to_thread(pose_cells, raw, (folder / "sprite-atual.png").read_bytes(), band=edge)
            for state, data in cells.items():
                (folder / POSE_FILE.format(state)).write_bytes(data)
        else:
            # Sem pixelização: só tira o fundo e enquadra o personagem pintado.
            (folder / SPRITE_FILE).write_bytes(await asyncio.to_thread(cutout, raw, band=edge))
        reply = folder / "resposta.txt"
        job.note = reply.read_text(encoding="utf-8").strip()[:300] if reply.is_file() else ""


# --- repintura dos agentes atuais -------------------------------------------------


async def repaint(home: Path, codex_env, agent_ids: list[str] | None = None, log=print) -> dict[str, str]:
    """Repinta no estilo novo as sprites dos agentes (todos com sprite, ou só `agent_ids`): o
    mesmo personagem, a partir da sprite antiga, e já aplica como a sprite do agente. Devolve o
    resultado de cada um ("ok" ou o erro). Um por vez, como no estúdio."""
    from .agents import AgentStore

    store = AgentStore(home)
    studio = SpriteStudio(home, codex_env)
    results: dict[str, str] = {}
    for agent in (store.get(item["id"]) for item in store.list()):
        if agent_ids and agent.id not in agent_ids:
            continue
        old = store.sprite_path(agent.id)
        if old is None:
            continue
        log(f"{agent.name}: repintando…")
        done = asyncio.Event()
        job = studio.start(
            "Repaint the same character from the old sprite.",
            agent.name,
            agent.description,
            agent.color,
            None,
            lambda job: done.set() if job.status != "running" else None,
            old_sprite=old.read_bytes(),
            agent=agent.id,
        )
        await done.wait()
        if job.status != "done":
            results[agent.id] = job.error or "falhou"
            log(f"{agent.name}: não deu ({results[agent.id]})")
            continue
        backup = home / "agentes" / "sprites" / "pixel-art"
        backup.mkdir(parents=True, exist_ok=True)
        for suffix in ("", "-parado"):
            path = store.sprites / f"{agent.id}{suffix}.png"
            if path.is_file():
                (backup / path.name).write_bytes(path.read_bytes())
        store.set_sprite(agent.id, (studio.job_dir(job.id) / SPRITE_FILE).read_bytes())
        results[agent.id] = "ok"
        log(f"{agent.name}: pronta (rascunho {job.id})")
    return results


async def paint_poses(home: Path, codex_env, agent_ids: list[str] | None = None, request: str = "", log=print) -> dict[str, str]:
    """v1.12.0: pinta e aplica as poses dos estados dos agentes (todos com sprite, ou só
    `agent_ids`), a partir da sprite atual de cada um. Um desenho por agente, um por vez."""
    from .agents import AgentStore

    store = AgentStore(home)
    studio = SpriteStudio(home, codex_env)
    results: dict[str, str] = {}
    for agent in (store.get(item["id"]) for item in store.list()):
        if agent_ids and agent.id not in agent_ids:
            continue
        current = store.sprite_path(agent.id)
        if current is None:
            continue
        log(f"{agent.name}: pintando as poses…")
        done = asyncio.Event()
        job = studio.start_poses(
            agent.id, agent.name, agent.description, agent.color, current.read_bytes(),
            lambda job: done.set() if job.status != "running" else None, request,
        )
        await done.wait()
        if job.status != "done":
            results[agent.id] = job.error or "falhou"
            log(f"{agent.name}: não deu ({results[agent.id]})")
            continue
        store.set_poses(agent.id, {state: studio.pose_image(job.id, state).read_bytes() for state in POSES})
        results[agent.id] = "ok"
        log(f"{agent.name}: poses prontas (folha {job.id})")
    return results
