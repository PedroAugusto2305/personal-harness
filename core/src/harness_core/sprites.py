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

from .codex_usage import end_codex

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
    "The character will stand at its desk in the MÊTIS office scene (a cozy Greco-Roman library: wood, marble, "
    "gold, candlelight, seen from a slightly high three-quarter angle), so it must fit there: light coming from "
    "the front-left, both feet visible and planted on the ground in a relaxed idle standing pose (still, not "
    "walking or attacking), nothing touching the ground besides the feet, and the held object close to the body."
)

CANVAS = (
    "One single character only (no sprite sheet, no extra poses or views): portrait canvas 2:3 (1024x1536), "
    "the character centered, the whole body inside the canvas with a small margin, filling most of the height."
)


def model_image(home: Path | None = None) -> Path:
    """O modelo em uso: o que o Pedro trocou em ~/.harness, senão o que vem com a MÊTIS."""
    if home is not None:
        custom = home / "agentes" / "sprites" / "modelo.png"
        if custom.is_file():
            return custom
    return MODEL


def build_prompt(request: str, name: str, description: str, color: str, editing: bool, restyle: bool = False) -> str:
    """Instrução completa para o `codex exec`. O pedido do usuário vai no fim, como está.
    `editing`: a segunda imagem é a sprite atual (já pintada) e o pedido diz o que mudar.
    `restyle`: a segunda imagem é a sprite antiga em pixel art, a ser repintada no estilo novo."""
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
    return "\n".join(
        [
            "Use the built-in image generation tool ($imagegen, GPT image generation) exactly once. "
            "Never draw the image with code or any other program; if the image tool is not available, "
            "stop and say so in one sentence.",
            task,
            STYLE,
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


def _matte(rgb, bg, fill: int = 96, band: int = 4):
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
    # No fundo magenta pedido ao gerador (cor que o personagem não usa), os bolsões fechados entre
    # mechas de cabelo, asas ou braços também são fundo, mesmo sem ligação com a borda.
    magenta = np.abs(np.asarray(bg, dtype=float) - KEY_RGB).sum() < 60
    if magenta:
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
    return color.astype("uint8"), (alpha * 255).round().astype("uint8")


def cutout(data: bytes, size: int = SIZE) -> bytes:
    """Imagem do gerador → PNG quadrado de `size` px com o personagem pintado, fundo
    transparente, centrado e apoiado no chão, sem perder a suavidade da pintura."""
    import io

    import numpy as np
    from PIL import Image

    src = _open(data)
    rgba = np.asarray(src)
    if rgba[..., 3].min() < 200:  # o gerador já deu a transparência
        color, alpha = rgba[..., :3], rgba[..., 3]
    else:
        bg = _flat_background(rgba[..., :3])
        if bg is None:
            raise ValueError("o GPT pintou um cenário no fundo e não dá para recortar o personagem; tente de novo")
        color, alpha = _matte(rgba[..., :3], bg)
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


def old_sprite_reference(png: bytes, side: int = 768) -> bytes:
    """A sprite antiga (pixel art pequena) aumentada sem borrar, num fundo neutro, para o GPT ver
    o personagem que vai repintar."""
    import io

    from PIL import Image

    src = _open(png)
    k = max(1, side // max(src.size))
    big = src.resize((src.size[0] * k, src.size[1] * k), Image.Resampling.NEAREST)
    canvas = Image.new("RGBA", (max(side, big.size[0]), max(side, big.size[1])), (236, 232, 224, 255))
    canvas.alpha_composite(big, ((canvas.size[0] - big.size[0]) // 2, (canvas.size[1] - big.size[1]) // 2))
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

    def start(self, prompt: str, name: str, description: str, color: str, base: str | None, on_change, old_sprite: bytes | None = None) -> SpriteJob:
        """Um pedido de sprite. `base`: o rascunho a ajustar. `old_sprite`: a sprite antiga (pixel
        art) de um agente, para repintar o mesmo personagem no estilo novo."""
        if base and not self.image(base):
            raise KeyError(base)
        job = SpriteJob(id=uuid.uuid4().hex[:12], prompt=prompt.strip(), base=base, restyle=old_sprite is not None)
        self.jobs[job.id] = job
        self._order.append(job.id)
        if old_sprite is not None:
            folder = self.job_dir(job.id)
            folder.mkdir(parents=True, exist_ok=True)
            (folder / "antiga.png").write_bytes(old_sprite_reference(old_sprite))
        task = asyncio.create_task(self._run(job, name, description, color, on_change))
        self._tasks.add(task)
        task.add_done_callback(self._tasks.discard)
        return job

    async def _run(self, job: SpriteJob, name: str, description: str, color: str, on_change) -> None:
        folder = self.job_dir(job.id)
        folder.mkdir(parents=True, exist_ok=True)
        (folder / "pedido.json").write_text(
            json.dumps({"prompt": job.prompt, "base": job.base, "restyle": job.restyle, "name": name, "color": color}, ensure_ascii=False),
            encoding="utf-8",
        )
        if self._turn is None:
            self._turn = asyncio.Lock()
        try:
            async with self._turn:
                await self._draw(job, folder, name, description, color)
            job.status = "done"
        except Exception as exc:  # qualquer falha vira mensagem no chat
            job.status, job.error = "error", str(exc)
        finally:
            job.finished_at = time.time()
            on_change(job)

    async def _draw(self, job: SpriteJob, folder: Path, name: str, description: str, color: str) -> None:
        started = time.time()
        executable, env = self.codex_env()
        if not executable:
            raise RuntimeError("o Codex não está instalado (comando codex não encontrado)")
        args = [
            executable,
            "exec",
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
        # O modelo vai sempre; no ajuste, a sprite anterior vai em segundo (a recortada, com o
        # personagem inteiro); na repintura, a sprite antiga aumentada.
        args += ["-i", str(model_image(self.home))]
        if job.restyle:
            args += ["-i", str(folder / "antiga.png")]
        elif job.base:
            args += ["-i", str(self.job_dir(job.base) / "original.png")]
        # "--": as imagens aceitam vários valores, e o pedido não pode virar mais uma.
        args += ["--", build_prompt(job.prompt, name, description, color, editing=bool(job.base), restyle=job.restyle)]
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
        # Só vale a imagem que saiu do gerador do GPT (a original em alta, guardada pelo Codex):
        # um sprite.png sem ela foi desenhado por código e não segue o modelo.
        codex_home = Path(env.get("CODEX_HOME") or Path.home() / ".codex")
        produced = pick_generated(generated_since(codex_home, started - 1), folder / "sprite.png", self._claimed) or folder / "nao-gerada.png"
        if not produced.is_file() and (folder / "sprite.png").is_file():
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
        # Sem pixelização: só tira o fundo e enquadra o personagem pintado.
        (folder / SPRITE_FILE).write_bytes(await asyncio.to_thread(cutout, raw))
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
            lambda _job: done.set(),
            old_sprite=old.read_bytes(),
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
