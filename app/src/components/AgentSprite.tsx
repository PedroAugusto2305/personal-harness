import { useEffect, useMemo, useRef, useState, type CSSProperties } from "react";
import type { CoreClient } from "../lib/core";
import type { Agent } from "../types";
import { FX_MIN, LiveSprite, analyzeSprite, fxOf, type FxConfig } from "./SpriteFx";

/** Hash simples e estável do nome, para o desenho padrão não mudar entre aberturas. */
function hash(text: string): number {
  let h = 2166136261;
  for (let i = 0; i < text.length; i++) {
    h ^= text.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return h >>> 0;
}

function darken(hex: string, factor = 0.68): string {
  const m = /^#?([0-9a-f]{6})$/i.exec(hex.trim());
  if (!m) return hex;
  const n = parseInt(m[1], 16);
  const part = (shift: number) => Math.round(((n >> shift) & 255) * factor);
  return `rgb(${part(16)}, ${part(8)}, ${part(0)})`;
}

// Busto 16 × 16, de frente. Letras viram cores na paleta abaixo.
const BUST = [
  "................",
  "................",
  "......oooo......",
  ".....ohhhho.....",
  "....ohhhhhho....",
  "....ohssssho....",
  "....oseSSeso....",
  "....osssssso....",
  "....ossmmsso....",
  ".....osssso.....",
  "......oSSo......",
  "..oowwwwwwwwoo..",
  ".owwwwwwwwwwwwo.",
  ".owwwWwwwwWwwwo.",
  "owwwwWwwwwWwwwwo",
  "owwwwWwwwwWwwwwo",
];

type Patch = [row: number, col: number, code: string][];
const span = (row: number, from: number, to: number, code: string): Patch =>
  Array.from({ length: to - from + 1 }, (_, i) => [row, from + i, code] as [number, number, string]);

// Manto (clâmide) no ombro, preso por uma fíbula de ouro, e a faixa da toga na cor do agente.
const CLOAK: Patch = [
  [11, 4, "c"], [11, 5, "g"], [11, 6, "c"],
  ...span(12, 2, 5, "c"), [12, 6, "C"],
  [13, 1, "c"], [13, 2, "C"], [13, 5, "c"], [13, 6, "c"], [13, 7, "C"],
  [14, 1, "c"], [14, 2, "C"], [14, 7, "c"], [14, 8, "c"], [14, 9, "C"],
  [15, 1, "c"], [15, 2, "C"], [15, 9, "c"], [15, 10, "c"], [15, 11, "C"],
];

const HEADGEAR: Record<string, Patch> = {
  // Coroa de louros dourada.
  louros: [
    [2, 6, "G"], [2, 9, "G"], [3, 5, "g"], [3, 10, "g"],
    [4, 4, "g"], [4, 5, "G"], [4, 10, "G"], [4, 11, "g"], [5, 4, "g"], [5, 11, "g"],
  ],
  // Elmo coríntio de bronze, com crista na cor do agente.
  elmo: [
    ...span(0, 6, 9, "c"), [1, 5, "c"], ...span(1, 6, 9, "c"), [1, 10, "C"],
    ...span(2, 6, 9, "b"), ...span(3, 5, 10, "b"), [3, 5, "B"], ...span(4, 5, 10, "b"), [4, 5, "B"],
    [5, 5, "b"], [5, 10, "b"], [5, 7, "B"], [5, 8, "B"],
    [6, 5, "b"], [6, 10, "b"], [6, 7, "B"], [6, 8, "B"],
    [7, 5, "b"], [7, 10, "b"], [8, 5, "B"], [8, 10, "B"],
  ],
  // Diadema de ouro com uma pedra na cor do agente.
  diadema: [...span(4, 5, 10, "g"), [4, 7, "c"], [4, 8, "c"]],
  // Véu de vestal na cor do agente.
  veu: [
    ...span(2, 6, 9, "c"), ...span(3, 5, 10, "c"), ...span(4, 5, 10, "c"), [4, 5, "C"], [4, 10, "C"],
    [5, 5, "c"], [5, 10, "c"], [6, 4, "c"], [6, 11, "c"], [7, 4, "c"], [7, 11, "c"],
    [8, 4, "C"], [8, 11, "C"], [9, 4, "c"], [9, 11, "c"], [10, 4, "c"], [10, 5, "C"], [10, 10, "C"], [10, 11, "c"],
  ],
  // Só o cabelo: o filósofo.
  nada: [],
};

const BEARD: Record<string, Patch> = {
  nenhuma: [],
  curta: [[8, 5, "h"], [8, 10, "h"], ...span(9, 6, 9, "h")],
  longa: [[8, 5, "h"], [8, 10, "h"], ...span(9, 6, 9, "h"), ...span(10, 6, 9, "h"), ...span(11, 6, 9, "H"), [12, 7, "H"], [12, 8, "H"]],
};

const SKINS = ["#f1c7a1", "#e2a979", "#c88956", "#8f5b3c"];
const HAIRS = ["#2b1d14", "#5a3a22", "#a8743c", "#cfc9bf"];

/** A sprite padrão: um busto greco-romano desenhado a partir do nome, na cor do agente. */
export function GreekBust({ seed, color, size = 32 }: { seed: string; color: string; size?: number }) {
  const cells = useMemo(() => {
    const bits = hash(seed);
    const gear = Object.keys(HEADGEAR)[bits % 5];
    const skin = SKINS[(bits >>> 3) % SKINS.length];
    const hairColor = HAIRS[(bits >>> 6) % HAIRS.length];
    const beardKey = gear === "veu" ? "nenhuma" : gear === "elmo" ? (["nenhuma", "curta"] as const)[(bits >>> 9) % 2] : (["nenhuma", "curta", "longa"] as const)[(bits >>> 9) % 3];
    const palette: Record<string, string> = {
      o: "#1c1828",
      e: "#1c1828",
      s: skin,
      S: darken(skin, 0.86),
      m: darken(skin, 0.62),
      h: hairColor,
      H: darken(hairColor, 0.8),
      w: "#ece6d8",
      W: "#c9c0ad",
      c: color,
      C: darken(color),
      g: "#e2b44c",
      G: "#a87b2c",
      b: "#c58a42",
      B: "#8a5a28",
    };
    const grid = BUST.map((row) => row.split(""));
    for (const [r, c, code] of [...CLOAK, ...BEARD[beardKey], ...HEADGEAR[gear]]) grid[r][c] = code;
    const out: { x: number; y: number; fill: string }[] = [];
    grid.forEach((row, y) => row.forEach((code, x) => code !== "." && out.push({ x, y, fill: palette[code] })));
    return out;
  }, [seed, color]);

  return (
    <svg className="pixel" width={size} height={size} viewBox="0 0 16 16" shapeRendering="crispEdges" aria-hidden="true">
      {cells.map((cell) => (
        <rect key={`${cell.x}-${cell.y}`} x={cell.x} y={cell.y} width="1.02" height="1.02" fill={cell.fill} />
      ))}
    </svg>
  );
}

/** Mantido para quem ainda importa o nome antigo. */
export const PixelAvatar = GreekBust;

/** Estados animados do DESIGN.md: código por cima da sprite parada, o personagem nunca muda de cara. */
export type SpriteState = "idle" | "working" | "waiting" | "sleeping" | "done" | "error";

export function spriteState(session: { status: string; exit_code: number | null }): SpriteState {
  if (session.status === "working") return "working";
  if (session.status === "waiting") return "waiting";
  if (session.status === "exited") return session.exit_code ? "error" : "done";
  return "idle";
}

export function AgentSprite({ agent, client, size = 32, state }: { agent: Agent; client: CoreClient | null; size?: number; state?: SpriteState }) {
  const figure = <AgentFigure agent={agent} client={client} size={size} state={state} />;
  if (!state) return figure;
  return (
    <span className="sprite-anim" data-state={state} style={{ ["--s" as string]: `${size}px`, ["--d" as string]: breathOffset(agent.id) }} title={STATE_TITLE[state]}>
      {figure}
    </span>
  );
}

/** Cada agente respira no seu tempo: um atraso negativo fixo, tirado do id, para a sala não
 * respirar em coro. */
export function breathOffset(id: string): string {
  let h = 0;
  for (const ch of id) h = (h * 31 + ch.charCodeAt(0)) >>> 0;
  return `-${(h % 36) / 10}s`;
}

const STATE_TITLE: Record<SpriteState, string> = {
  idle: "parado",
  working: "trabalhando",
  waiting: "esperando você",
  sleeping: "dormindo",
  done: "concluiu",
  error: "erro",
};

/**
 * Até este tamanho (px do lado), a sprite é pixel art do estilo antigo (até a v1.10.0, ~55 a 96 px)
 * e pede pixel marcado; acima, é arte pintada (v1.11.0, 640 px), que sempre reduz suave.
 */
export const PIXEL_ART_MAX = 160;

/** Tira de quadros (movimento parado das sprites antigas em pixel art): um quadro de cada vez, em loop. */
export function SpriteStrip({ url, frames, size, seconds = 1.6, crisp }: { url: string; frames: number; size: number; seconds?: number; crisp?: boolean }) {
  return (
    <span
      className="pixel sprite-strip"
      role="img"
      aria-hidden="true"
      style={{
        width: size,
        height: size,
        backgroundImage: `url("${url}")`,
        backgroundSize: `${size * frames}px ${size}px`,
        animationDuration: `${seconds}s`,
        animationTimingFunction: `steps(${frames})`,
        ["--strip" as string]: `${-size * frames}px`,
        // Reduzida, fica melhor suave do que com pixels pulados (as sprites têm ~80 px).
        // `crisp` vem do palco da criação (SpriteStage), que já decidiu: pixel marcado ou suave.
        imageRendering: crisp !== undefined ? (crisp ? "pixelated" : "auto") : size < 80 ? "auto" : undefined,
      }}
    />
  );
}

/** v1.12.0: a pose pintada do estado, se o agente tem (parado é a própria sprite). */
export function poseOf(agent: Agent, state?: SpriteState | null): SpriteState | null {
  return state && state !== "idle" && agent.poses?.includes(state) ? state : null;
}

/** As poses já baixadas (a troca de estado não pisca em branco enquanto a imagem chega). */
const preloaded = new Set<string>();

function AgentFigure({ agent, client, size, state }: { agent: Agent; client: CoreClient | null; size: number; state?: SpriteState }) {
  const poses = agent.sprite && client && state ? (agent.poses ?? []) : [];
  const posesKey = poses.join(",");
  // v1.13.0: os efeitos vivos, só nas sprites grandes (a Casa, o Hoje, o Estudo), nunca nos ícones.
  const fx = agent.sprite && client && size >= FX_MIN && (agent.sprite_frames ?? 0) <= 1 ? fxOf(agent) : null;
  useEffect(() => {
    if (!client) return;
    for (const pose of poses) {
      const url = client.poseUrl(agent.id, pose, agent.updated_at);
      if (preloaded.has(url)) continue;
      preloaded.add(url);
      new Image().src = url;
      // Com efeitos, a leitura do contorno da pose também já fica pronta: trocar de estado não apaga o raio.
      if (fx) void analyzeSprite(url);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [client, agent.id, agent.updated_at, posesKey, !!fx]);
  const pose = poseOf(agent, state);
  if (agent.sprite && client && (agent.sprite_frames ?? 0) > 1) {
    return <SpriteStrip url={client.spriteUrl(agent.id, agent.updated_at, true)} frames={agent.sprite_frames!} size={size} />;
  }
  if (agent.sprite && client) {
    const src = pose ? client.poseUrl(agent.id, pose, agent.updated_at) : client.spriteUrl(agent.id, agent.updated_at);
    const img = (
      <img
        className={fx ? "sprite-img" : "sprite-img sprite-paint"}
        src={src}
        width={size}
        height={size}
        alt=""
        draggable={false}
        decoding="async"
        onLoad={(event) => {
          // v1.11.0: a arte pintada (640 px) sempre reduz suave. Só a pixel art antiga, aumentada,
          // fica com o pixel marcado. Com efeitos, quem se mexe é o invólucro (LiveSprite).
          const img = event.currentTarget;
          const pixelArt = img.naturalWidth <= PIXEL_ART_MAX;
          if (!fx) img.classList.toggle("sprite-paint", !pixelArt);
          img.style.imageRendering = pixelArt && img.naturalWidth < size * (window.devicePixelRatio || 1) ? "pixelated" : "auto";
        }}
      />
    );
    if (!fx) return img;
    return (
      <LiveSprite url={src} size={size} config={fx} state={state} color={agent.color} className="sprite-paint">
        {img}
      </LiveSprite>
    );
  }
  return <GreekBust seed={agent.id + agent.name} color={agent.color} size={size} />;
}

/**
 * Escala nítida de pixel art: o maior tamanho em que cada pixel da sprite vira um número inteiro de
 * pixels da tela (sem pixel mais largo que o vizinho) e que ainda cabe em `box` px de CSS.
 * Se essa escala inteira deixa a sprite pequena demais (menos de 75% do espaço, o que acontece em
 * tela 1× ou em espaço apertado), ocupa o espaço todo: com os pixels marcados a partir de 1,5× e
 * suave abaixo disso (e ao reduzir).
 */
export function crispFit(natural: number, box: number, dpr: number): { size: number; crisp: boolean; pixelated: boolean } {
  if (!(natural > 0) || !(box > 0)) return { size: Math.max(0, box || 0), crisp: false, pixelated: false };
  const ratio = dpr > 0 ? dpr : 1;
  const k = Math.floor((box * ratio) / natural + 1e-6);
  const size = (natural * k) / ratio;
  if (k >= 1 && size >= box * 0.75) return { size, crisp: true, pixelated: true };
  return { size: box, crisp: false, pixelated: (box * ratio) / natural >= 1.5 };
}

/** O que o palco mostra: uma sprite (parada e, se tiver, a tira do movimento) ou o busto padrão. */
export type StageSource =
  | { kind: "image"; still: string; strip?: string | null; frames?: number }
  | { kind: "bust"; seed: string; color: string };

/** A sprite de um agente salvo, no formato do palco. */
export function agentStageSource(agent: Agent, client: CoreClient | null): StageSource {
  if (agent.sprite && client) {
    const frames = agent.sprite_frames ?? 0;
    return {
      kind: "image",
      still: client.spriteUrl(agent.id, agent.updated_at),
      strip: frames > 1 ? client.spriteUrl(agent.id, agent.updated_at, true) : null,
      frames,
    };
  }
  return { kind: "bust", seed: agent.id + agent.name, color: agent.color };
}

/** O busto padrão é desenhado numa grade de 16 × 16 e, grosso assim, ocupa só 60% do palco. */
const BUST_CELLS = 16;
const BUST_SHARE = 0.6;

/**
 * Palco da sprite (padrão da aba de criação de agentes): a sprite inteira, apoiada no chão e
 * centrada, no maior tamanho nítido que cabe no espaço do palco. A arte pintada (v1.11.0) ocupa o
 * palco todo, reduzida suave, e respira; a pixel art antiga e o busto usam a escala inteira. Mede o palco e a sprite e refaz a
 * conta quando a janela muda de tamanho ou de tela (outra densidade de pixels).
 */
export function SpriteStage({
  source,
  label,
  className,
  state,
  fx,
  fxColor = "#82a0ff",
}: {
  source: StageSource;
  label?: string;
  className?: string;
  state?: SpriteState;
  /** v1.13.0: os efeitos vivos em volta da arte pintada (o palco do estúdio mostra antes de salvar). */
  fx?: FxConfig | null;
  fxColor?: string;
}) {
  const box = useRef<HTMLSpanElement>(null);
  const [room, setRoom] = useState({ w: 0, h: 0, dpr: typeof window === "undefined" ? 1 : window.devicePixelRatio || 1 });
  const still = source.kind === "image" ? source.still : null;
  const [natural, setNatural] = useState<{ url: string | null; px: number }>({ url: null, px: 0 });

  useEffect(() => {
    const el = box.current;
    if (!el) return;
    const measure = () => {
      const rect = el.getBoundingClientRect();
      const style = getComputedStyle(el);
      const w = rect.width - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
      const h = rect.height - parseFloat(style.paddingTop) - parseFloat(style.paddingBottom);
      const dpr = window.devicePixelRatio || 1;
      setRoom((r) => (Math.abs(r.w - w) < 0.5 && Math.abs(r.h - h) < 0.5 && r.dpr === dpr ? r : { w, h, dpr }));
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    // A janela foi para outra tela: a densidade muda sem o palco mudar de tamanho.
    const density = window.matchMedia(`(resolution: ${window.devicePixelRatio || 1}dppx)`);
    density.addEventListener("change", measure);
    window.addEventListener("resize", measure);
    return () => {
      observer.disconnect();
      density.removeEventListener("change", measure);
      window.removeEventListener("resize", measure);
    };
  }, [room.dpr]);

  useEffect(() => {
    if (!still) return;
    let alive = true;
    const img = new Image();
    img.onload = () => alive && setNatural({ url: still, px: img.naturalHeight || img.naturalWidth });
    img.onerror = () => alive && setNatural({ url: still, px: -1 });
    img.src = still;
    return () => {
      alive = false;
    };
  }, [still]);

  const side = Math.max(0, Math.min(room.w, room.h)) * (source.kind === "bust" ? BUST_SHARE : 1);
  const px = source.kind === "bust" ? BUST_CELLS : natural.url === still ? natural.px : 0;
  const painted = source.kind === "image" && px > PIXEL_ART_MAX;
  // Arte pintada, ou sem saber o tamanho da sprite (não carregou): ocupa o palco e reduz suave.
  const fit = painted || px < 0 ? { size: side, crisp: false, pixelated: false } : px > 0 ? crispFit(px, side, room.dpr) : null;

  let figure = null;
  if (fit && fit.size > 0) {
    if (source.kind === "bust") {
      figure = <GreekBust seed={source.seed} color={source.color} size={fit.size} />;
    } else if (source.strip && (source.frames ?? 0) > 1) {
      figure = <SpriteStrip url={source.strip} frames={source.frames!} size={fit.size} crisp={fit.pixelated} />;
    } else {
      const live = painted && !!fx?.effects.length;
      const motion = state ? "sprite-paint" : "sprite-paint breathing";
      figure = (
        <img
          className={live ? "sprite-img" : painted ? `sprite-img ${motion}` : "pixel sprite-img"}
          src={source.still}
          alt=""
          draggable={false}
          style={{ width: fit.size, height: fit.size, imageRendering: fit.pixelated ? "pixelated" : "auto" }}
        />
      );
      if (live) {
        figure = (
          <LiveSprite url={source.still} size={fit.size} config={fx!} state={state} color={fxColor} className={motion}>
            {figure}
          </LiveSprite>
        );
      }
      // v1.12.0: o palco do estúdio mostra a pose com o movimento do estado, como na Casa.
      if (painted && state) {
        figure = (
          <span className="sprite-anim" data-state={state} style={{ ["--s" as string]: `${Math.min(fit.size, 110)}px`, ["--d" as string]: "0s" }}>
            {figure}
          </span>
        );
      }
    }
  }

  return (
    <span
      ref={box}
      className={className ? `sprite-stage ${className}` : "sprite-stage"}
      role={label ? "img" : undefined}
      aria-label={label}
      aria-hidden={label ? undefined : true}
      data-crisp={fit?.crisp ? "true" : undefined}
    >
      {figure}
    </span>
  );
}

/**
 * Busto do agente recortado da própria sprite (v1.9.0, o protótipo aprovado): a cabeça e os ombros
 * do primeiro quadro, num quadrado com o fundo na cor do agente. Quem não tem sprite mostra o busto
 * greco-romano desenhado. `still` congela no primeiro quadro (listas longas).
 */
export function AgentAvatar({
  agent,
  client,
  size = 36,
  radius,
  dim,
}: {
  agent: Agent;
  client: CoreClient | null;
  size?: number;
  radius?: number;
  /** Descansando: sem cor e mais escuro. */
  dim?: boolean;
}) {
  const style: CSSProperties = {
    width: size,
    height: size,
    borderRadius: radius ?? Math.round(size * 0.28),
    backgroundColor: tintOf(agent.color, 0.18),
    filter: dim ? "saturate(0.35) brightness(0.8)" : undefined,
  };
  if (agent.sprite && client) {
    const frames = Math.max(1, agent.sprite_frames ?? 1);
    const url = client.spriteUrl(agent.id, agent.updated_at, frames > 1);
    // Pixel art antiga (tira de quadros, chibi de ~2,5 cabeças): aumentada 1,8× e o primeiro quadro
    // centrado na horizontal, sobra a cabeça e o peito. Arte pintada (v1.11.0, ~3 cabeças e mais
    // estreita): aumentada 2,6× e mais no alto, para sobrar o mesmo enquadramento.
    const zoom = frames > 1 ? 180 : 260;
    const x = frames > 1 ? (0.4 / (1.8 * frames - 1)) * 100 : 50;
    const y = frames > 1 ? 12 : 7;
    return (
      <span
        // A pixel art antiga aumenta com o pixel marcado; a arte pintada, suave.
        className={frames > 1 ? "agent-avatar pixel" : "agent-avatar"}
        aria-hidden="true"
        style={{ ...style, backgroundImage: `url("${url}"), none`, backgroundSize: `${frames * zoom}% ${zoom}%`, backgroundPosition: `${x}% ${y}%` }}
      />
    );
  }
  return (
    <span className="agent-avatar" aria-hidden="true" style={{ ...style, display: "grid", placeItems: "center" }}>
      <GreekBust seed={agent.id + agent.name} color={agent.color} size={Math.round(size * 0.86)} />
    </span>
  );
}

function tintOf(hex: string, alpha: number): string {
  const m = /^#?([0-9a-f]{6})$/i.exec(hex.trim());
  if (!m) return `rgba(130, 160, 255, ${alpha})`;
  const n = parseInt(m[1], 16);
  return `rgba(${(n >> 16) & 255}, ${(n >> 8) & 255}, ${n & 255}, ${alpha})`;
}
