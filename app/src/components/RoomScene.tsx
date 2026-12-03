import { useEffect, useMemo, useRef, useState } from "react";
import sceneDay from "../assets/templo-dia.jpg";
import sceneNight from "../assets/templo-noite.jpg";
import type { CoreClient } from "../lib/core";
import type { Agent } from "../types";
import { AgentSprite, type SpriteState } from "./AgentSprite";

/**
 * A casa de trabalho dos agentes: o Templo de Métis (v1.11.0, pedido do Pedro), pintado pelo GPT
 * no mesmo estilo das sprites (League of Legends), de dia (6h às 18h) e de noite. Métis é a titã
 * da sabedoria e do bom conselho, mãe de Atena: a estátua dela, com a coruja, fica no meio.
 *
 * Cada agente tem um posto que é o papel dele, com um círculo dourado no chão onde ele fica de pé:
 * o tesouro (vendas e planilhas), o relógio de sol (constância do estudo), a prancheta do
 * arquiteto, o quadro de tábuas (tarefas), o posto do mensageiro (captura rápida), o cofre
 * (segurança), o oráculo (prompts), a academia (o professor) e a vigia com o farol (produção). O
 * arquivo fica livre para o próximo agente. Agente novo vai para o posto que é dele, se houver, ou
 * para o primeiro livre.
 *
 * Arrastar deixa o agente onde ele for solto (livre no mapa); soltar perto de um posto encaixa nele,
 * e se o posto tinha dono os dois trocam. O lugar fica guardado nesta janela.
 *
 * Os pontos são em % da largura e da altura do desenho (3:2, 1536 × 1024): sempre os pés.
 */

export const SLOTS: { x: number; y: number; nome: string; posto?: boolean; dono?: string }[] = [
  { x: 24.1, y: 28.6, nome: "tesouro", posto: true, dono: "agamenon" },
  { x: 49.6, y: 28.2, nome: "relógio de sol", posto: true, dono: "aurora" },
  { x: 75.2, y: 28.8, nome: "prancheta do arquiteto", posto: true, dono: "dedalo" },
  { x: 26, y: 52.1, nome: "quadro de tábuas", posto: true, dono: "gerente-de-projetos" },
  { x: 74.9, y: 52, nome: "posto do mensageiro", posto: true, dono: "hermes" },
  { x: 18.8, y: 70.5, nome: "cofre", posto: true, dono: "imu" },
  { x: 21.3, y: 91.6, nome: "oráculo", posto: true, dono: "paladino" },
  { x: 50, y: 91.8, nome: "academia", posto: true, dono: "platao" },
  { x: 79, y: 91, nome: "vigia", posto: true, dono: "ronda" },
  { x: 81.2, y: 69.9, nome: "arquivo", posto: true },
  { x: 50, y: 69, nome: "diante da estátua" },
  { x: 36, y: 78, nome: "piso da esquerda" },
  { x: 64, y: 78, nome: "piso da direita" },
  { x: 36.5, y: 60, nome: "ao lado da estátua" },
  { x: 63.5, y: 60, nome: "ao lado da estátua" },
  { x: 8, y: 58, nome: "perto da oliveira" },
  { x: 92, y: 58, nome: "perto da oliveira" },
];

/** Brilhos vivos por cima do desenho parado: as chamas tremem e a água da estátua cintila.
 * Em % do desenho, com o raio em % da largura. */
const LIGHTS: { x: number; y: number; r: number; kind: "fogo" | "agua" }[] = [
  { x: 77.9, y: 75.5, r: 5, kind: "fogo" },
  { x: 84.3, y: 58.5, r: 3.2, kind: "fogo" },
  { x: 50, y: 57.5, r: 9, kind: "agua" },
];

// v1.11.0: chave nova; os lugares do escritório antigo não valem no templo.
const PLACES_KEY = "metis.sala.lugares.templo";

type Point = { x: number; y: number };
/** Um dos lugares da lista (índice) ou um ponto livre do mapa (em % do desenho). */
export type Place = number | Point;

function isPoint(place: unknown): place is Point {
  return !!place && typeof place === "object" && Number.isFinite((place as Point).x) && Number.isFinite((place as Point).y);
}

function loadPlaces(): Record<string, Place> {
  try {
    const saved = JSON.parse(localStorage.getItem(PLACES_KEY) ?? "{}");
    return saved && typeof saved === "object" ? saved : {};
  } catch {
    return {};
  }
}

function savePlaces(places: Record<string, Place>) {
  try {
    localStorage.setItem(PLACES_KEY, JSON.stringify(places));
  } catch {
    // sem armazenamento: a arrumação vale só agora
  }
}

/** Lugar de cada agente: o guardado vale (lugar da lista ou ponto livre); quem não tem (agente
 * novo) ganha o posto que é dele no templo ou o primeiro lugar sem dono que ninguém ocupa. */
export function placesFor(ids: string[], saved: Record<string, Place>): Record<string, Place> {
  const out: Record<string, Place> = {};
  const taken = new Set<number>();
  for (const id of ids) {
    const place = saved[id];
    if (isPoint(place)) {
      out[id] = place;
    } else if (typeof place === "number" && Number.isInteger(place) && place >= 0 && !taken.has(place)) {
      out[id] = place;
      taken.add(place);
    }
  }
  // Quem tem posto próprio no templo vai para ele, se ninguém o pegou.
  for (const id of ids) {
    if (id in out) continue;
    const own = SLOTS.findIndex((slot) => slot.dono === id);
    if (own >= 0 && !taken.has(own)) {
      out[id] = own;
      taken.add(own);
    }
  }
  let next = 0;
  for (const id of ids) {
    if (id in out) continue;
    while (taken.has(next) || SLOTS[next]?.dono) next++;
    out[id] = next;
    taken.add(next);
  }
  return out;
}

/** O desenho (3:2, a sala de ponta a ponta); os lugares são em % dele. As medidas aqui são
 * unidades do desenho de 1536 × 1024 (o ímã dos postos, MAGNET, é nelas). */
const FRAME = { w: 1536, h: 1024 };
const CROP = { x: 0, y: 0, w: 1536, h: 1024 };
const SCENE_W = CROP.w;
const SCENE_H = CROP.h;

function toCrop(p: { x: number; y: number }): { x: number; y: number } {
  return { x: (((p.x / 100) * FRAME.w - CROP.x) / CROP.w) * 100, y: (((p.y / 100) * FRAME.h - CROP.y) / CROP.h) * 100 };
}

/** Lugar além da lista (mais agentes que lugares): uma fileira no piso da frente. */
function slotPoint(index: number): { x: number; y: number } {
  if (index < SLOTS.length) return toCrop(SLOTS[index]);
  const extra = index - SLOTS.length;
  return toCrop({ x: 30 + (extra % 7) * 6.5, y: 85 + Math.floor(extra / 7) * 3 });
}

function placePoint(place: Place): Point {
  return isPoint(place) ? { x: place.x, y: place.y } : slotPoint(place);
}

/** Até onde (em pixels do desenho) um posto puxa o agente solto perto dele. */
const MAGNET = 80;

/** O posto mais perto do ponto, se ele caiu a menos de MAGNET dele; senão -1 (fica livre). */
function deskNear(point: Point): number {
  let best = -1;
  let bestD = MAGNET;
  SLOTS.forEach((slot, index) => {
    if (!slot.posto) return;
    const p = slotPoint(index);
    const d = Math.hypot(((p.x - point.x) / 100) * SCENE_W, ((p.y - point.y) / 100) * SCENE_H);
    if (d < bestD) {
      best = index;
      bestD = d;
    }
  });
  return best;
}

/** Dia das 6h às 18h; o resto é noite. */
export function isDay(date = new Date()): boolean {
  const hour = date.getHours();
  return hour >= 6 && hour < 18;
}

export interface SceneAgent {
  agent: Agent;
  state: SpriteState;
  bubble: string;
  loud: boolean;
  color: string;
  status: string;
}

/** Nome do lugar do agente na sala ("cofre", "piso da esquerda", "lugar livre"). */
export function placeName(place: Place | undefined): string {
  if (place === undefined) return "";
  if (isPoint(place)) return "lugar livre";
  return SLOTS[place]?.nome ?? "piso da frente";
}

/** Os lugares guardados, para a ficha dizer onde cada um senta. */
export function savedPlaces(ids: string[]): Record<string, Place> {
  return placesFor(ids, loadPlaces());
}

interface Props {
  client: CoreClient | null;
  items: SceneAgent[];
  selected: string | null;
  onSelect: (id: string) => void;
  onOpen: (agent: Agent) => void;
  /** v1.9.0: dia ou noite escolhido à mão; sem ele, a hora decide. */
  period?: "dia" | "noite" | null;
  /** v1.9.0: com alguém escolhido, a câmera aproxima e o deixa no meio do espaço livre. */
  zoom?: boolean;
  /** Largura coberta por cima da cena à direita (a ficha), que a câmera evita. */
  reserveRight?: number;
}

/** Quanto a câmera aproxima no agente escolhido. */
const ZOOM = 1.5;

export function RoomScene({ client, items, selected, onSelect, onOpen, period, zoom, reserveRight = 0 }: Props) {
  const box = useRef<HTMLDivElement>(null);
  const [size, setSize] = useState({ w: 0, h: 0 });
  const [saved, setSaved] = useState(loadPlaces);
  const [autoDay, setDay] = useState(isDay);
  const day = period ? period === "dia" : autoDay;
  const [drag, setDrag] = useState<{ id: string; x: number; y: number; moved: boolean } | null>(null);
  const start = useRef<{ x: number; y: number } | null>(null);

  const ids = useMemo(() => items.map((i) => i.agent.id), [items]);
  const places = useMemo(() => placesFor(ids, saved), [ids, saved]);

  // Agente novo ganhou lugar: fica guardado, para os outros não mudarem quando alguém sair.
  useEffect(() => {
    if (ids.some((id) => saved[id] !== places[id])) {
      const next = { ...saved, ...places };
      setSaved(next);
      savePlaces(next);
    }
  }, [ids, places, saved]);

  // Dia ou noite, conferido a cada minuto.
  useEffect(() => {
    const timer = window.setInterval(() => setDay(isDay()), 60_000);
    return () => window.clearInterval(timer);
  }, []);

  useEffect(() => {
    const el = box.current;
    if (!el) return;
    const observer = new ResizeObserver(() => setSize({ w: el.clientWidth, h: el.clientHeight }));
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

  // O desenho cobre a sala inteira (como object-fit: cover), centrado: o que sobra sai das bordas.
  // v1.9.0: em janela muito larga, a cena para de crescer em 112% da altura e o fundo desfocado completa.
  const scale = size.w && size.h ? Math.min(Math.max(size.w / SCENE_W, size.h / SCENE_H), (size.h * 1.12) / SCENE_H) : 0;
  const sw = SCENE_W * scale;
  const sh = SCENE_H * scale;
  const offset = { x: (size.w - sw) / 2, y: (size.h - sh) / 2 };
  // A câmera: com alguém escolhido, aproxima e põe o agente no meio do que a ficha não cobre.
  const camera = (() => {
    const chosen = zoom && selected ? items.find((i) => i.agent.id === selected) : null;
    if (!chosen || !scale) return { x: 0, y: 0, z: 1 };
    const home = placePoint(placesFor(ids, saved)[chosen.agent.id] ?? 0);
    const px = { x: offset.x + (home.x / 100) * sw, y: offset.y + (home.y / 100) * sh - sh * 0.06 };
    const free = Math.max(200, size.w - reserveRight);
    const fit = (target: number, p: number, start: number, length: number, room: number) => {
      const t = target - ZOOM * p;
      const lo = room - ZOOM * (start + length);
      const hi = -ZOOM * start;
      return lo > hi ? (lo + hi) / 2 : Math.min(Math.max(t, lo), hi);
    };
    return { x: fit(free * 0.5, px.x, offset.x, sw, size.w), y: fit(size.h * 0.55, px.y, offset.y, sh, size.h), z: ZOOM };
  })();

  const toScene = (event: { clientX: number; clientY: number }) => {
    const rect = box.current!.getBoundingClientRect();
    const lx = (event.clientX - rect.left - camera.x) / camera.z;
    const ly = (event.clientY - rect.top - camera.y) / camera.z;
    return { x: ((lx - offset.x) / sw) * 100, y: ((ly - offset.y) / sh) * 100 };
  };

  // Sprite própria (corpo inteiro) na escala dos móveis: 15% da altura do desenho, pouco menos que
  // duas cadeiras da mesa redonda (com 20% ela ficava do tamanho de três). O busto padrão, menor.
  const full = Math.max(56, Math.round(sh * 0.15));
  const bust = Math.max(32, Math.round(sh * 0.075));

  /** O ponto dentro do pedaço da sala que aparece (o desenho cobre a sala e pode sobrar das bordas),
   * com espaço para a sprite inteira acima dos pés e o nome embaixo. */
  const inView = (point: Point, px: number): Point => {
    const side = Math.max(24, px * 0.3);
    const x0 = ((-offset.x + side) / sw) * 100;
    const x1 = ((size.w - offset.x - side) / sw) * 100;
    const y0 = ((-offset.y + px + 6) / sh) * 100;
    const y1 = ((size.h - offset.y - 24) / sh) * 100;
    return { x: Math.min(Math.max(point.x, x0), x1), y: Math.min(Math.max(point.y, y0), y1) };
  };

  const drop = (id: string, point: Point) => {
    // Perto de um posto, encaixa nele (ocupado, os dois trocam); longe de todos, fica onde soltou.
    const desk = deskNear(point);
    const from = places[id];
    const next: Record<string, Place> = { ...saved, ...places };
    if (desk < 0) {
      next[id] = { x: Math.round(point.x * 100) / 100, y: Math.round(point.y * 100) / 100 };
    } else {
      next[id] = desk;
      const other = Object.keys(places).find((key) => key !== id && places[key] === desk);
      if (other) next[other] = from;
    }
    setSaved(next);
    savePlaces(next);
  };

  return (
    <div className="scene" ref={box} data-period={day ? "dia" : "noite"} style={{ ["--poster" as string]: `url("${day ? sceneDay : sceneNight}")` }}>
      <div className="scene-world" style={{ transform: camera.z === 1 ? undefined : `translate(${camera.x}px, ${camera.y}px) scale(${camera.z})` }}>
        {scale > 0 && (
          <img
            key={day ? "dia" : "noite"}
            className="scene-image"
            src={day ? sceneDay : sceneNight}
            alt=""
            draggable={false}
            style={{ left: offset.x, top: offset.y, width: sw, height: sh }}
          />
        )}
        {scale > 0 &&
          LIGHTS.map((light, index) => (
            <span
              key={index}
              className="scene-light"
              data-kind={light.kind}
              aria-hidden="true"
              style={{
                left: offset.x + (light.x / 100) * sw,
                top: offset.y + (light.y / 100) * sh,
                width: (light.r / 50) * sw,
                height: (light.r / 50) * sw * (light.kind === "agua" ? 0.45 : 1),
                animationDelay: `-${index * 0.7}s`,
              }}
            />
          ))}
        {scale > 0 &&
          items.map((item) => {
            const id = item.agent.id;
            const home = placePoint(places[id] ?? 0);
            const dragging = drag?.id === id && drag.moved;
            const on = id === selected;
            const px = item.agent.sprite ? full : bust;
            const point = inView(dragging ? { x: drag.x, y: drag.y } : home, px);
            const sleeping = item.state === "sleeping";
            const talks = !sleeping && (item.loud || on || item.state === "working" || item.state === "done") && !!item.bubble;
            const live = item.state === "working" || item.state === "waiting";
            return (
              <button
                key={id}
                type="button"
                className="scene-agent"
                data-on={on ? "true" : undefined}
                data-dragging={dragging ? "true" : undefined}
                data-state={item.state}
                style={{
                  left: offset.x + (point.x / 100) * sw,
                  top: offset.y + (point.y / 100) * sh,
                  zIndex: dragging ? 999 : Math.round(point.y * 10) + (on ? 500 : 0),
                  ["--h" as string]: `${px}px`,
                }}
                aria-pressed={on}
                aria-label={`${item.agent.name}, ${item.status}. Ver agente`}
                title={`${item.agent.name} · ${item.status} · arraste para mudar de lugar`}
                onPointerDown={(event) => {
                  if (event.button !== 0) return;
                  start.current = { x: event.clientX, y: event.clientY };
                  (event.currentTarget as HTMLElement).setPointerCapture?.(event.pointerId);
                  setDrag({ id, ...toScene(event), moved: false });
                }}
                onPointerMove={(event) => {
                  if (!drag || drag.id !== id || !start.current) return;
                  const movedNow = drag.moved || Math.hypot(event.clientX - start.current.x, event.clientY - start.current.y) > 5;
                  setDrag({ id, ...toScene(event), moved: movedNow });
                }}
                onPointerUp={(event) => {
                  const current = drag;
                  setDrag(null);
                  start.current = null;
                  if (!current || current.id !== id) return;
                  if (current.moved) drop(id, inView(toScene(event), px));
                  else onSelect(id);
                }}
                onPointerCancel={() => {
                  setDrag(null);
                  start.current = null;
                }}
                onDoubleClick={() => onOpen(item.agent)}
              >
                {on && !dragging && (
                  <svg className="scene-caret" width="18" height="18" viewBox="0 0 256 256" aria-hidden="true" style={{ color: item.agent.color }}>
                    <path fill="currentColor" d="M213.66,101.66l-80,80a8,8,0,0,1-11.32,0l-80-80A8,8,0,0,1,48,88H208a8,8,0,0,1,5.66,13.66Z" />
                  </svg>
                )}
                {talks && (
                  <span className="scene-bubble" data-state={item.state}>
                    <span className="pixel-bubble">{item.bubble}</span>
                    <span className="scene-bubble-tail" aria-hidden="true">
                      <span />
                      <span />
                    </span>
                  </span>
                )}
                {sleeping && (
                  <span className="scene-zzz" aria-hidden="true">
                    z z z
                  </span>
                )}
                <span className="scene-sprite">
                  <AgentSprite agent={item.agent} client={client} size={px} state={item.state} />
                </span>
                <span className="scene-name" style={on ? { borderColor: item.agent.color } : item.state === "waiting" ? { borderColor: "var(--wait)" } : undefined}>
                  <span className={live ? "scene-dot pulse" : "scene-dot"} style={{ background: item.color }} />
                  {item.agent.name}
                </span>
              </button>
            );
          })}
      </div>
    </div>
  );
}
