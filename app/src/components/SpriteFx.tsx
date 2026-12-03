import { useEffect, useRef, type CSSProperties, type ReactNode } from "react";
import type { Agent } from "../types";
import type { SpriteState } from "./AgentSprite";

/**
 * v1.13.0: efeitos vivos em volta da sprite pintada. A sprite é um quadro só (pintado pelo GPT) e
 * quadros pintados nunca casam; então o que se mexe de verdade (raios que estalam, aura que pulsa,
 * faíscas que sobem, a magia pintada que pisca) é desenhado pela tela, a partir do contorno do
 * personagem e das partes acesas da pintura. Não gasta desenho do plano e não treme.
 *
 * Dois canvas: um atrás da sprite (aura) e um na frente (brilho, raios, faíscas), dentro do mesmo
 * invólucro que respira, para os efeitos acompanharem o corpo.
 */

export type FxKind = "raios" | "aura" | "faiscas" | "brilho";
export type FxStrength = "suave" | "normal" | "forte";
export type FxConfig = { effects: FxKind[]; color: string; strength: FxStrength };

export const FX_KINDS: { id: FxKind; label: string; hint: string }[] = [
  { id: "raios", label: "Raios", hint: "Raios que estalam em volta do corpo e saem da arma" },
  { id: "aura", label: "Aura", hint: "Uma aura que pulsa em volta do contorno" },
  { id: "faiscas", label: "Faíscas", hint: "Faíscas que sobem da magia (ou do corpo) e somem" },
  { id: "brilho", label: "Brilho", hint: "O que a sprite tem de aceso (arma, runas, olhos) pulsa e pisca" },
];

const KINDS = FX_KINDS.map((kind) => kind.id);

/** Abaixo disto (px de lado), a sprite é ícone de lista: sem efeitos. */
export const FX_MIN = 64;

/** Os efeitos salvos do agente, ou null se não tem nenhum. */
export function fxOf(agent: Agent): FxConfig | null {
  const effects = KINDS.filter((kind) => agent.effects?.includes(kind));
  if (!effects.length) return null;
  const strength = agent.effect_strength === "suave" || agent.effect_strength === "forte" ? agent.effect_strength : "normal";
  return { effects, color: agent.effect_color ?? "", strength };
}

/** O pedido fala em raio, fogo, aura ou magia? Os efeitos que combinam (sem acento e sem caixa). */
export function fxFromRequest(text: string): FxKind[] {
  const plain = text.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
  const found = new Set<FxKind>();
  if (/raio|relampag|eletric|trovao|tempestade|faisca eletrica|zeus/.test(plain)) ["raios", "brilho"].forEach((kind) => found.add(kind as FxKind));
  if (/fogo|chama|flamej|brasa|incandesc|lava|fenix|labareda/.test(plain)) ["faiscas", "brilho"].forEach((kind) => found.add(kind as FxKind));
  if (/aura|energia|divin|sagrad|cosmic|estrel|halo|aureola/.test(plain)) ["aura", "brilho"].forEach((kind) => found.add(kind as FxKind));
  if (/magic|arcan|runa|encantad|brilh|luminos|cajado|varinha|orbe|cristal/.test(plain)) ["brilho", "faiscas"].forEach((kind) => found.add(kind as FxKind));
  return KINDS.filter((kind) => found.has(kind));
}

// --- cor ---------------------------------------------------------------------------------

type RGB = [number, number, number];

function hexRgb(hex: string): RGB | null {
  const m = /^#?([0-9a-f]{6})$/i.exec(hex.trim());
  if (!m) return null;
  const n = parseInt(m[1], 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}

function rgbHsv(r: number, g: number, b: number): [number, number, number] {
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const d = max - min;
  let h = 0;
  if (d) {
    if (max === r) h = ((g - b) / d) % 6;
    else if (max === g) h = (b - r) / d + 2;
    else h = (r - g) / d + 4;
    h = (h * 60 + 360) % 360;
  }
  return [h, max ? d / max : 0, max / 255];
}

function hsvRgb(h: number, s: number, v: number): RGB {
  const f = (n: number) => {
    const k = (n + h / 60) % 6;
    return Math.round(255 * (v - v * s * Math.max(0, Math.min(k, 4 - k, 1))));
  };
  return [f(5), f(3), f(1)];
}

function hueDistance(a: number, b: number): number {
  const d = Math.abs(a - b) % 360;
  return d > 180 ? 360 - d : d;
}

const rgba = ([r, g, b]: RGB, alpha: number) => `rgba(${r}, ${g}, ${b}, ${Math.max(0, Math.min(1, alpha)).toFixed(3)})`;
const mixWhite = ([r, g, b]: RGB, k: number): RGB => [r + (255 - r) * k, g + (255 - g) * k, b + (255 - b) * k].map(Math.round) as RGB;

// --- leitura da sprite -----------------------------------------------------------------------

/** Lado da grade em que a sprite é lida (contorno, partes acesas). */
const N = 256;
/** Os tons quentes de pele, ouro e bronze (graus de matiz), que não são magia. */
const WARM = [14, 62] as const;

type Glow = {
  /** As partes acesas da pintura na cor do efeito (N × N, alfa = quão acesa), ou null se quase nada. */
  canvas: HTMLCanvasElement | null;
  /** Pontos acesos (x, y em 0..1), de onde saem faíscas e raios. */
  points: Float32Array;
  /** Quanto do brilho cabe: sprite clara, com muito aceso, pulsa menos (senão desbota inteira). */
  room: number;
};

type Analysis = {
  rgba: Uint8ClampedArray;
  /** Pontos do contorno (x, y em 0..1). */
  contour: Float32Array;
  /** Centro da figura e a linha dos pés (0..1). */
  cx: number;
  cy: number;
  bottom: number;
  /** Matiz da magia pintada (acesa, saturada e fora dos tons quentes de pele, ouro e bronze), ou null. */
  hue: number | null;
  silhouette: HTMLCanvasElement;
  glows: Map<string, Glow>;
};

function canvasOf(w: number, h: number): HTMLCanvasElement {
  const canvas = document.createElement("canvas");
  canvas.width = w;
  canvas.height = h;
  return canvas;
}

const analyses = new Map<string, Promise<Analysis | null>>();

/** A leitura de uma imagem, uma vez por URL (a URL tem a versão: sprite nova, leitura nova). */
export function analyzeSprite(url: string): Promise<Analysis | null> {
  let hit = analyses.get(url);
  if (!hit) {
    hit = readSprite(url).catch(() => null);
    analyses.set(url, hit);
    if (analyses.size > 90) analyses.delete(analyses.keys().next().value as string);
  }
  return hit;
}

async function readSprite(url: string): Promise<Analysis | null> {
  // Pelo fetch (o núcleo libera a origem do app): o canvas não fica "sujo" e dá para ler os pixels.
  const response = await fetch(url, { cache: "no-store" });
  if (!response.ok) return null;
  const bitmap = await createImageBitmap(await response.blob());
  const canvas = canvasOf(N, N);
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  if (!ctx) return null;
  ctx.drawImage(bitmap, 0, 0, N, N);
  bitmap.close?.();
  const data = ctx.getImageData(0, 0, N, N).data;
  const inside = (i: number) => data[i * 4 + 3] > 110;

  const contour: number[] = [];
  const hist = new Float32Array(36);
  let count = 0;
  let sx = 0;
  let sy = 0;
  let bottom = 0;
  for (let y = 0; y < N; y++) {
    for (let x = 0; x < N; x++) {
      const i = y * N + x;
      if (!inside(i)) continue;
      count++;
      sx += x;
      sy += y;
      bottom = Math.max(bottom, y);
      if (x === 0 || y === 0 || x === N - 1 || y === N - 1 || !inside(i - 1) || !inside(i + 1) || !inside(i - N) || !inside(i + N)) {
        contour.push((x + 0.5) / N, (y + 0.5) / N);
      }
      const [h, s, v] = rgbHsv(data[i * 4], data[i * 4 + 1], data[i * 4 + 2]);
      // Pele, ouro e bronze (o modelo pede "glossy gold highlights") ficam entre 14° e 62° em toda
      // sprite: não contam como magia (medido nas 9 sprites do Pedro, todas davam 20° a 33°).
      if (v > 0.72 && s > 0.35 && (h < WARM[0] || h > WARM[1])) hist[Math.floor(h / 10) % 36] += s * s * v ** 8;
    }
  }
  if (count < 60) return null;

  let best = 0;
  for (let b = 1; b < 36; b++) if (hist[b] > hist[best]) best = b;
  let hue: number | null = null;
  const peak = hist[(best + 35) % 36] + hist[best] + hist[(best + 1) % 36];
  if (peak > count * 0.004) {
    let ax = 0;
    let ay = 0;
    for (const b of [best - 1, best, best + 1]) {
      const k = (b + 36) % 36;
      const angle = ((k + 0.5) * 10 * Math.PI) / 180;
      ax += Math.cos(angle) * hist[k];
      ay += Math.sin(angle) * hist[k];
    }
    hue = ((Math.atan2(ay, ax) * 180) / Math.PI + 360) % 360;
  }

  const silhouette = canvasOf(N, N);
  const sctx = silhouette.getContext("2d");
  if (sctx) {
    const mask = sctx.createImageData(N, N);
    for (let i = 0; i < N * N; i++) {
      mask.data[i * 4] = mask.data[i * 4 + 1] = mask.data[i * 4 + 2] = 255;
      mask.data[i * 4 + 3] = data[i * 4 + 3];
    }
    sctx.putImageData(mask, 0, 0);
  }

  return {
    rgba: data,
    contour: Float32Array.from(contour),
    cx: sx / count / N,
    cy: sy / count / N,
    bottom: (bottom + 1) / N,
    hue,
    silhouette,
    glows: new Map(),
  };
}

/** As partes acesas da pintura perto de uma cor (com o miolo branco quente que fica no meio delas). */
function glowOf(a: Analysis, hue: number | null): Glow {
  const key = hue === null ? "sem-cor" : String(Math.round(hue / 4));
  const hit = a.glows.get(key);
  if (hit) return hit;
  const data = a.rgba;
  const weight = new Float32Array(N * N);
  const white = new Uint8Array(N * N);
  let figure = 0;
  for (let i = 0; i < N * N; i++) {
    const alpha = data[i * 4 + 3] / 255;
    if (alpha < 0.45) continue;
    figure++;
    const [h, s, v] = rgbHsv(data[i * 4], data[i * 4 + 1], data[i * 4 + 2]);
    // O mais aceso da pintura, de qualquer cor (a ponta da arma, a coroa, o raio pintado)…
    let w = s > 0.2 && v > 0.84 ? Math.min(1, (v - 0.84) / 0.14) * 0.8 : 0;
    // …e, mais forte, o que é da cor do efeito.
    if (hue !== null && s > 0.28 && v > 0.68) {
      const d = hueDistance(h, hue);
      if (d < 32) w = Math.max(w, Math.min(1, (v - 0.68) / 0.27) * Math.sqrt(1 - d / 32));
    }
    if (v > 0.93 && s <= 0.2) white[i] = 1;
    weight[i] = w * alpha;
  }
  {
    // O miolo branco de um raio pintado só conta se encosta no aceso (senão é o branco da roupa).
    for (let y = 3; y < N - 3; y++) {
      for (let x = 3; x < N - 3; x++) {
        const i = y * N + x;
        if (!white[i]) continue;
        let near = false;
        for (let dy = -3; dy <= 3 && !near; dy++) for (let dx = -3; dx <= 3 && !near; dx++) near = weight[i + dy * N + dx] > 0.3;
        if (near) weight[i] = 0.85 * (data[i * 4 + 3] / 255);
      }
    }
  }
  const points: number[] = [];
  let lit = 0;
  for (let i = 0; i < N * N; i++) if (weight[i] > 0.4) lit++;
  const stride = Math.max(1, Math.floor(lit / 900));
  let seen = 0;
  for (let i = 0; i < N * N; i++) {
    if (weight[i] <= 0.4) continue;
    if (seen++ % stride === 0) points.push(((i % N) + 0.5) / N, (Math.floor(i / N) + 0.5) / N);
  }
  let canvas: HTMLCanvasElement | null = null;
  if (lit >= 12 && lit >= figure * 0.0015) {
    canvas = canvasOf(N, N);
    const ctx = canvas.getContext("2d");
    if (ctx) {
      const out = ctx.createImageData(N, N);
      for (let i = 0; i < N * N; i++) {
        out.data[i * 4] = data[i * 4];
        out.data[i * 4 + 1] = data[i * 4 + 1];
        out.data[i * 4 + 2] = data[i * 4 + 2];
        out.data[i * 4 + 3] = Math.round(weight[i] * 255);
      }
      ctx.putImageData(out, 0, 0);
    }
  }
  // Até 6% da figura acesa, o brilho vai inteiro; acima disso, encolhe na raiz da proporção.
  const share = figure ? lit / figure : 0;
  const glow = { canvas, points: Float32Array.from(points), room: share > 0.06 ? Math.sqrt(0.06 / share) : 1 };
  a.glows.set(key, glow);
  return glow;
}

// --- o relógio: um requestAnimationFrame só para todas as sprites com efeito --------------------

type Runner = { visible: boolean; frame: (t: number, dt: number) => void };
const runners = new Set<Runner>();
let raf = 0;
let last = 0;

function tick(now: number) {
  raf = runners.size ? requestAnimationFrame(tick) : 0;
  // ~30 quadros por segundo bastam para raio e faísca, e a sala inteira cabe nisso.
  if (last && now - last < 30) return;
  const dt = last ? Math.min(0.1, (now - last) / 1000) : 0;
  last = now;
  for (const runner of runners) if (runner.visible) runner.frame(now / 1000, dt);
}

function play(runner: Runner) {
  runners.add(runner);
  if (!raf) {
    last = 0;
    raf = requestAnimationFrame(tick);
  }
}

function stop(runner: Runner) {
  runners.delete(runner);
  if (!runners.size && raf) {
    cancelAnimationFrame(raf);
    raf = 0;
  }
}

// --- o desenho ---------------------------------------------------------------------------------

/** Folga em volta da sprite onde os efeitos podem passar (fração do lado). */
const MARGIN = 0.3;
const STRENGTH: Record<FxStrength, number> = { suave: 0.55, normal: 1, forte: 1.6 };
/** Quanto cada estado acende os efeitos: trabalhando estala mais, dormindo quase apaga. */
const STATE: Record<SpriteState, { bolts: number; sparks: number; glow: number; aura: number }> = {
  idle: { bolts: 1, sparks: 1, glow: 1, aura: 1 },
  working: { bolts: 1.7, sparks: 1.6, glow: 1.25, aura: 1.2 },
  waiting: { bolts: 1.1, sparks: 1, glow: 1.1, aura: 1.1 },
  done: { bolts: 1.5, sparks: 2, glow: 1.3, aura: 1.3 },
  error: { bolts: 0.5, sparks: 0.4, glow: 0.6, aura: 0.6 },
  sleeping: { bolts: 0, sparks: 0.15, glow: 0.35, aura: 0.45 },
};

type Bolt = { born: number; life: number; next: number; ends: number[]; paths: number[][]; width: number };
type Spark = { x: number; y: number; vx: number; vy: number; age: number; life: number; size: number; phase: number; soft: boolean };

function zigzag(x0: number, y0: number, x1: number, y1: number, rough: number, depth: number): number[] {
  let pts = [x0, y0, x1, y1];
  let amp = rough * Math.hypot(x1 - x0, y1 - y0);
  for (let d = 0; d < depth; d++) {
    const next = [pts[0], pts[1]];
    for (let i = 0; i < pts.length - 2; i += 2) {
      const ax = pts[i];
      const ay = pts[i + 1];
      const bx = pts[i + 2];
      const by = pts[i + 3];
      const len = Math.hypot(bx - ax, by - ay) || 1;
      const off = (Math.random() * 2 - 1) * amp;
      next.push((ax + bx) / 2 - ((by - ay) / len) * off, (ay + by) / 2 + ((bx - ax) / len) * off, bx, by);
    }
    pts = next;
    amp *= 0.55;
  }
  return pts;
}

function dotSprite(color: RGB): HTMLCanvasElement {
  const dot = canvasOf(32, 32);
  const ctx = dot.getContext("2d");
  if (ctx) {
    const g = ctx.createRadialGradient(16, 16, 0, 16, 16, 16);
    g.addColorStop(0, "rgba(255, 255, 255, 1)");
    g.addColorStop(0.22, rgba(mixWhite(color, 0.5), 0.95));
    g.addColorStop(0.5, rgba(color, 0.4));
    g.addColorStop(1, rgba(color, 0));
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, 32, 32);
  }
  return dot;
}

type RunnerOptions = {
  analysis: Analysis;
  back: HTMLCanvasElement;
  front: HTMLCanvasElement;
  size: number;
  config: FxConfig;
  fallback: string;
  state: { current: SpriteState };
};

function makeRunner({ analysis: a, back, front, size, config, fallback, state }: RunnerOptions): (Runner & { dispose: () => void }) | null {
  const bctx = back.getContext("2d");
  const fctx = front.getContext("2d");
  if (!bctx || !fctx) return null;
  const dpr = Math.min(2, window.devicePixelRatio || 1);
  const full = size * (1 + MARGIN * 2);
  const px = Math.max(1, Math.min(1100, Math.round(full * dpr)));
  const scale = px / full;
  const S = size * scale;
  const O = size * MARGIN * scale;
  for (const canvas of [back, front]) {
    canvas.width = px;
    canvas.height = px;
  }
  const X = (nx: number) => O + nx * S;
  const Y = (ny: number) => O + ny * S;

  // A cor: a escolhida; senão a da magia pintada na sprite; senão a do agente, acesa (a cor do
  // agente pode ser escura, e efeito escuro não brilha).
  const chosen = config.color ? hexRgb(config.color) : null;
  const agent = hexRgb(fallback) ?? [130, 160, 255];
  const [agentHue, agentSat] = rgbHsv(...agent);
  const color: RGB =
    chosen ?? (a.hue !== null ? hsvRgb(a.hue, 0.75, 1) : agentSat > 0.15 ? hsvRgb(agentHue, Math.min(0.8, Math.max(0.55, agentSat)), 1) : [220, 236, 255]);
  const [ch, cs] = rgbHsv(...color);
  const hue = cs > 0.15 ? ch : null;
  const hot = mixWhite(color, 0.72);
  const has = (kind: FxKind) => config.effects.includes(kind);
  const k = STRENGTH[config.strength];
  const glow = has("brilho") || has("raios") || has("faiscas") ? glowOf(a, hue) : { canvas: null, points: new Float32Array(), room: 1 };
  const lit = glow.points.length / 2;
  const phase = Math.random() * 10;
  const dot = dotSprite(color);
  const width = Math.max(1.2, S * 0.014);

  // Aura: a silhueta na cor, borrada pela sombra do canvas (vale em qualquer WebKit), pronta uma vez.
  let aura: HTMLCanvasElement | null = null;
  if (has("aura")) {
    const tint = canvasOf(N, N);
    const tctx = tint.getContext("2d");
    aura = canvasOf(px, px);
    const actx = aura.getContext("2d");
    if (tctx && actx) {
      tctx.fillStyle = rgba(color, 1);
      tctx.fillRect(0, 0, N, N);
      tctx.globalCompositeOperation = "destination-in";
      tctx.drawImage(a.silhouette, 0, 0);
      actx.shadowOffsetX = px * 2;
      for (const [blur, alpha] of [
        [S * 0.08, 1],
        [S * 0.035, 0.9],
        [S * 0.014, 1],
      ]) {
        actx.shadowColor = rgba(color, alpha);
        actx.shadowBlur = blur;
        actx.drawImage(tint, O - px * 2, O, S, S);
      }
    }
  }

  // Brilho: as partes acesas e um halo delas (o "bloom"), também prontos uma vez.
  let bloom: HTMLCanvasElement | null = null;
  if (glow.canvas) {
    bloom = canvasOf(px, px);
    const gctx = bloom.getContext("2d");
    if (gctx) {
      gctx.shadowOffsetX = px * 2;
      gctx.shadowColor = rgba(color, 1);
      gctx.shadowBlur = S * 0.035;
      gctx.drawImage(glow.canvas, O - px * 2, O, S, S);
      gctx.drawImage(glow.canvas, O - px * 2, O, S, S);
    }
  }

  const bolts: Bolt[] = [];
  const sparks: Spark[] = [];
  let boltDue = 0.4 + Math.random();
  let sparkDue = 0;
  let wispDue = 0;
  let flash = 0;

  const contourPoint = (maxY = 1): [number, number] => {
    const c = a.contour;
    for (let tries = 0; tries < 8; tries++) {
      const i = Math.floor(Math.random() * (c.length / 2)) * 2;
      if (c[i + 1] <= maxY || tries === 7) return [c[i], c[i + 1]];
    }
    return [a.cx, a.cy];
  };
  const litPoint = (): [number, number] => {
    const i = Math.floor(Math.random() * lit) * 2;
    return [glow.points[i], glow.points[i + 1]];
  };
  const outward = (x: number, y: number): [number, number] => {
    const dx = x - a.cx;
    const dy = (y - a.cy) * 0.8;
    const len = Math.hypot(dx, dy) || 1;
    return [dx / len, dy / len];
  };

  const shapeBolt = (bolt: Bolt) => {
    const [x0, y0, mx, my, x1, y1] = bolt.ends;
    const rough = 0.32;
    const first = zigzag(X(x0), Y(y0), X(mx), Y(my), rough, 4);
    const second = zigzag(X(mx), Y(my), X(x1), Y(y1), rough, 4);
    const main = first.concat(second.slice(2));
    const paths = [main];
    if (Math.random() < 0.5 && main.length > 12) {
      // Um galho: sai de um ponto do meio, desviado para fora.
      const j = (2 + Math.floor(Math.random() * (main.length / 2 - 4))) * 2;
      const bx = main[j];
      const by = main[j + 1];
      const tx = main[j + 2] - main[j - 2];
      const ty = main[j + 3] - main[j - 1];
      const turn = (Math.random() < 0.5 ? -1 : 1) * (0.5 + Math.random() * 0.6);
      const len = Math.hypot(X(x1) - X(x0), Y(y1) - Y(y0)) * (0.25 + Math.random() * 0.25);
      const ang = Math.atan2(ty, tx) + turn;
      paths.push(zigzag(bx, by, bx + Math.cos(ang) * len, by + Math.sin(ang) * len, 0.35, 3));
    }
    bolt.paths = paths;
  };

  const spawnBolt = (t: number) => {
    const fromLit = lit >= 10 && Math.random() < 0.55;
    const [x0, y0] = fromLit ? litPoint() : contourPoint(a.bottom - 0.04);
    let ends: number[] | null = null;
    if (Math.random() < 0.65) {
      // Um arco que abraça o corpo: de um ponto do contorno a outro perto, curvado para fora.
      for (let tries = 0; tries < 16 && !ends; tries++) {
        const [x1, y1] = contourPoint(a.bottom - 0.04);
        const d = Math.hypot(x1 - x0, y1 - y0);
        if (d < 0.1 || d > 0.34) continue;
        const [ox, oy] = outward((x0 + x1) / 2, (y0 + y1) / 2);
        const bow = 0.04 + d * 0.35;
        ends = [x0, y0, (x0 + x1) / 2 + ox * bow, (y0 + y1) / 2 + oy * bow, x1, y1];
      }
    }
    if (!ends) {
      // Um estalo para fora, no ar.
      const [ox, oy] = outward(x0, y0);
      const turn = (Math.random() - 0.5) * 1.2;
      const dx = ox * Math.cos(turn) - oy * Math.sin(turn);
      const dy = ox * Math.sin(turn) + oy * Math.cos(turn);
      const len = 0.08 + Math.random() * 0.13;
      ends = [x0, y0, x0 + dx * len * 0.5, y0 + dy * len * 0.5, x0 + dx * len, y0 + dy * len];
    }
    const bolt: Bolt = { born: t, life: 0.14 + Math.random() * 0.2, next: 0, ends, paths: [], width: width * (0.8 + Math.random() * 0.5) };
    shapeBolt(bolt);
    bolts.push(bolt);
    if (fromLit) flash = 1;
  };

  const spawnSpark = (soft: boolean) => {
    const fromLit = !soft && lit >= 20 && Math.random() < 0.75;
    const [nx, ny] = fromLit ? litPoint() : contourPoint(a.bottom - 0.1);
    const [ox] = outward(nx, ny);
    sparks.push({
      x: X(nx),
      y: Y(ny),
      vx: (ox * 0.04 + (Math.random() - 0.5) * 0.06) * S,
      vy: -(soft ? 0.05 + Math.random() * 0.06 : 0.12 + Math.random() * 0.2) * S,
      age: 0,
      life: soft ? 1.3 + Math.random() * 1.1 : 0.6 + Math.random() * 1,
      size: S * (soft ? 0.05 + Math.random() * 0.05 : 0.012 + Math.random() * 0.014),
      phase: Math.random() * 7,
      soft,
    });
  };

  const drawSparks = (ctx: CanvasRenderingContext2D, soft: boolean, dt: number, power: number) => {
    for (let i = sparks.length - 1; i >= 0; i--) {
      const p = sparks[i];
      if (p.soft !== soft) continue;
      p.age += dt;
      if (p.age >= p.life) {
        sparks.splice(i, 1);
        continue;
      }
      p.vx += Math.sin(p.age * 5 + p.phase) * S * 0.04 * dt;
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      const f = p.age / p.life;
      const twinkle = soft ? 1 : 0.6 + 0.4 * Math.sin(p.age * 22 + p.phase);
      ctx.globalAlpha = Math.min(1, (soft ? 0.22 : 0.95) * power) * twinkle * (f < 0.15 ? f / 0.15 : (1 - f) ** 1.2);
      const r = p.size * (soft ? 1 + f * 0.8 : 2.2);
      ctx.drawImage(dot, p.x - r, p.y - r, r * 2, r * 2);
    }
  };

  const frame = (t: number, dt: number) => {
    const mood = STATE[state.current] ?? STATE.idle;
    bctx.setTransform(1, 0, 0, 1, 0, 0);
    bctx.clearRect(0, 0, px, px);
    fctx.setTransform(1, 0, 0, 1, 0, 0);
    fctx.clearRect(0, 0, px, px);
    const wobble = Math.sin(t * 13.7 + phase) * Math.sin(t * 7.3 + 1.1);

    if (aura) {
      const power = Math.min(1, (0.62 + 0.28 * Math.sin(t * 2.2 + phase) + 0.08 * wobble) * k * mood.aura);
      const sc = 1 + 0.03 * Math.sin(t * 1.4 + phase);
      const ax = O + 0.5 * S;
      const ay = O + a.bottom * S;
      bctx.globalAlpha = Math.max(0, power);
      bctx.setTransform(sc, 0, 0, sc, ax * (1 - sc), ay * (1 - sc));
      bctx.drawImage(aura, 0, 0);
      bctx.setTransform(1, 0, 0, 1, 0, 0);
      bctx.globalCompositeOperation = "lighter";
      wispDue -= dt * 5 * k * mood.aura;
      while (wispDue <= 0 && sparks.length < 120) {
        spawnSpark(true);
        wispDue += 1;
      }
      drawSparks(bctx, true, dt, k * mood.aura);
      bctx.globalCompositeOperation = "source-over";
      bctx.globalAlpha = 1;
    }

    fctx.globalCompositeOperation = "lighter";
    flash = Math.max(0, flash - dt * 6);
    if (glow.canvas && bloom && (has("brilho") || flash > 0)) {
      const base = has("brilho") ? (0.36 + 0.26 * Math.sin(t * 3.1 + phase) + 0.12 * wobble) * k * mood.glow : 0;
      const power = Math.min(0.9, (Math.max(0, base) + flash * 0.6) * glow.room);
      fctx.globalAlpha = power;
      fctx.drawImage(bloom, 0, 0);
      fctx.globalAlpha = power * 0.6;
      fctx.drawImage(glow.canvas, O, O, S, S);
    }

    if (has("raios") && mood.bolts > 0) {
      boltDue -= dt * 2.6 * k * mood.bolts;
      while (boltDue <= 0) {
        spawnBolt(t);
        // De vez em quando, uma rajada: dois ou três de uma vez.
        if (Math.random() < 0.18) spawnBolt(t);
        boltDue += 0.35 + Math.random() * 0.9;
      }
    }
    fctx.lineJoin = "round";
    fctx.lineCap = "round";
    for (let i = bolts.length - 1; i >= 0; i--) {
      const bolt = bolts[i];
      const f = (t - bolt.born) / bolt.life;
      if (f >= 1 || f < 0) {
        bolts.splice(i, 1);
        continue;
      }
      if (t >= bolt.next) {
        shapeBolt(bolt);
        bolt.next = t + 0.045 + Math.random() * 0.03;
      }
      const alpha = (1 - f) ** 0.6 * (0.65 + 0.35 * Math.random());
      for (const [pass, w, blur, tone] of [
        [0, bolt.width * 3.4, bolt.width * 5, color],
        [1, bolt.width, 0, hot],
      ] as const) {
        fctx.globalAlpha = pass ? alpha : alpha * 0.8;
        fctx.strokeStyle = rgba(tone, 1);
        fctx.shadowColor = rgba(color, 1);
        fctx.shadowBlur = blur;
        bolt.paths.forEach((path, n) => {
          fctx.lineWidth = n ? w * 0.6 : w;
          fctx.beginPath();
          fctx.moveTo(path[0], path[1]);
          for (let j = 2; j < path.length; j += 2) fctx.lineTo(path[j], path[j + 1]);
          fctx.stroke();
        });
      }
      fctx.shadowBlur = 0;
    }

    if (has("faiscas")) {
      sparkDue -= dt * 11 * k * mood.sparks;
      while (sparkDue <= 0 && sparks.length < 120) {
        spawnSpark(false);
        sparkDue += 1;
      }
    }
    drawSparks(fctx, false, dt, 1);
    fctx.globalCompositeOperation = "source-over";
    fctx.globalAlpha = 1;
  };

  return {
    visible: true,
    frame,
    dispose: () => {
      bctx.clearRect(0, 0, px, px);
      fctx.clearRect(0, 0, px, px);
    },
  };
}

/**
 * A sprite com os efeitos vivos: o invólucro tem o tamanho da sprite e recebe o movimento do
 * estado (respirar, pular…); os dois canvas passam da borda (MARGIN) para os raios e a aura caberem.
 */
export function LiveSprite({
  url,
  size,
  config,
  state,
  color,
  className,
  children,
}: {
  url: string;
  size: number;
  config: FxConfig;
  state?: SpriteState;
  /** A cor do agente: a dos efeitos quando não há cor escolhida nem magia pintada. */
  color: string;
  className?: string;
  children: ReactNode;
}) {
  const wrap = useRef<HTMLSpanElement>(null);
  const back = useRef<HTMLCanvasElement>(null);
  const front = useRef<HTMLCanvasElement>(null);
  const current = useRef<SpriteState>(state ?? "idle");
  current.current = state ?? "idle";
  const key = `${config.effects.join(",")}|${config.color}|${config.strength}`;

  useEffect(() => {
    let alive = true;
    let runner: (Runner & { dispose: () => void }) | null = null;
    let observer: IntersectionObserver | null = null;
    void analyzeSprite(url).then((analysis) => {
      if (!alive || !analysis || !back.current || !front.current) return;
      runner = makeRunner({ analysis, back: back.current, front: front.current, size, config, fallback: color, state: current });
      if (!runner) return;
      if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
        // Sem movimento: um quadro parado (a aura e o brilho acesos, sem raio nem faísca).
        runner.frame(1.2, 0);
        return;
      }
      const target = wrap.current;
      if (target && "IntersectionObserver" in window) {
        observer = new IntersectionObserver((entries) => {
          if (runner) runner.visible = entries.some((entry) => entry.isIntersecting);
        });
        observer.observe(target);
      }
      play(runner);
    });
    return () => {
      alive = false;
      observer?.disconnect();
      if (runner) {
        stop(runner);
        runner.dispose();
      }
    };
    // `config` entra pela chave (o objeto muda a cada render).
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [url, size, key, color]);

  const margin = size * MARGIN;
  const layer: CSSProperties = { left: -margin, top: -margin, width: size + margin * 2, height: size + margin * 2 };
  return (
    <span
      ref={wrap}
      className={className ? `sprite-live ${className}` : "sprite-live"}
      style={{ width: size, height: size }}
      data-fx={config.effects.join(" ")}
    >
      <canvas ref={back} className="sprite-fx sprite-fx-back" style={layer} aria-hidden="true" />
      {children}
      <canvas ref={front} className="sprite-fx sprite-fx-front" style={layer} aria-hidden="true" />
    </span>
  );
}
