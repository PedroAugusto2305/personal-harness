import { useEffect, useMemo, useState } from "react";
import { isDay, placeName, RoomScene, savedPlaces } from "./RoomScene";
import { ICON, ICON_FILL, Icon } from "../icons";
import type { CoreClient } from "../lib/core";
import type { Accounts, Agent, AgentEvent, AgentType, ConnectorAccount, Routine, Session } from "../types";
import { TIPO_LABEL, tipoOf } from "../lib/agentType";
import { AgentAvatar, AgentSprite, type SpriteState } from "./AgentSprite";
import "./room.css";

/**
 * Sala dos agentes (v0.9.9, mockup "Agentes · E Sala"): cada agente numa mesa, com o balão do
 * que está fazendo e a sprite no estado da sessão; clicar numa mesa mostra o agente à direita.
 * Editar e Novo agente abrem o formulário de sempre no lugar da sala.
 */

const STATE_COLOR: Record<SpriteState, string> = {
  waiting: "var(--wait)",
  working: "var(--run)",
  idle: "var(--fnt)",
  sleeping: "var(--fnt)",
  done: "var(--ok)",
  error: "var(--err)",
};


const WEEKDAY = ["dom", "seg", "ter", "qua", "qui", "sex", "sáb"];
const DAYS = ["seg", "ter", "qua", "qui", "sex", "sáb", "dom"];

/** "sex 22h10", "hoje 20h50" ou "amanhã 9h00". */
function when(iso: string | null | undefined): string {
  if (!iso) return "";
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return "";
  const today = new Date();
  const tomorrow = new Date(today.getFullYear(), today.getMonth(), today.getDate() + 1);
  const hour = `${date.getHours()}h${String(date.getMinutes()).padStart(2, "0")}`;
  if (date.toDateString() === today.toDateString()) return `hoje ${hour}`;
  if (date.toDateString() === tomorrow.toDateString()) return `amanhã ${hour}`;
  return `${WEEKDAY[date.getDay()]} ${hour}`;
}

function routineLabel(routine: Routine): string {
  const days = routine.days.length === 7 ? "todo dia" : routine.days.length === 6 && !routine.days.includes(6) ? "seg a sáb" : routine.days.map((d) => DAYS[d]).join(", ");
  return `${routine.time} · ${days}`;
}

const clip = (text: string, size: number) => {
  const flat = text.replace(/\s+/g, " ").replace(/[*_`#>]/g, "").trim();
  return flat.length > size ? `${flat.slice(0, size - 1).trimEnd()}…` : flat;
};

const minutes = (since?: number) => (since ? Math.max(0, Math.round((Date.now() / 1000 - since) / 60)) : 0);

/** A sessão que conta para o agente: a que espera você, senão a que trabalha, senão a mais nova. */
function sessionOf(agent: Agent, sessions: Session[]): Session | null {
  const own = sessions.filter((s) => s.agent === agent.id);
  const rank = (s: Session) => (s.status === "waiting" ? 3 : s.status === "working" ? 2 : s.status === "exited" ? 0 : 1);
  return own.sort((a, b) => rank(b) - rank(a) || b.created_at - a.created_at)[0] ?? null;
}

interface Desk {
  agent: Agent;
  session: Session | null;
  state: SpriteState;
  status: string;
  bubble: string;
  message: string;
  routine: Routine | null;
}

export function deskOf(agent: Agent, sessions: Session[], events: AgentEvent[], routines: Routine[]): Desk {
  const session = sessionOf(agent, sessions);
  const sessionIds = new Set(sessions.filter((s) => s.agent === agent.id).map((s) => s.id));
  const last = events.find((e) => sessionIds.has(e.session) || e.who === agent.name || e.who.startsWith(`${agent.name} `)) ?? null;
  const routine = routines.find((r) => r.active && (r.agent === agent.id || r.agent === agent.name)) ?? null;
  const preview = last?.preview ? clip(last.preview, 160) : "";
  let state: SpriteState = "idle";
  let status = "parado";
  let bubble = preview ? clip(preview, 26) : "livre agora";
  if (session?.status === "waiting") {
    state = "waiting";
    status = session.atencao === "terminou" ? "terminou · esperando você" : "esperando você";
    if (!preview) bubble = "esperando você";
  } else if (session?.status === "working") {
    state = "working";
    const min = minutes(session.status_desde);
    status = min ? `trabalhando · ${min} min` : "trabalhando";
    if (!preview) bubble = "trabalhando…";
  } else if (session?.status === "exited") {
    state = session.exit_code ? "error" : "done";
    status = session.exit_code ? `erro · saiu com código ${session.exit_code}` : "concluiu";
  } else if (session) {
    status = session.hibernando ? "hibernando" : "parado";
  } else if (routine) {
    state = "sleeping";
    const next = when(routine.next);
    status = "dormindo";
    bubble = next ? `zzz… ${next}` : "zzz…";
  }
  const message = preview || (routine ? `Dormindo até ${when(routine.next) || routine.time}: ${routine.name}.` : "Sem conversa ainda. Abra o terminal para chamar.");
  return { agent, session, state, status, bubble, message, routine };
}

/** Primeiro parágrafo do papel: o que o agente faz. */
function mission(agent: Agent): string {
  const text = agent.prompt.replace(/^#.*$/gm, "").trim();
  const first = text.split(/\n\s*\n/)[0] ?? "";
  return clip(first || agent.description || "Sem papel escrito.", 260);
}

interface Props {
  client: CoreClient | null;
  agents: Agent[];
  accounts: Accounts;
  sessions: Session[];
  events: AgentEvent[];
  connectors: ConnectorAccount[];
  tick: number;
  selected: string | null;
  onSelect: (id: string | null) => void;
  onEdit: (id: string) => void;
  onNew: () => void;
  onLaunch: (agent: Agent) => void;
  onOpenSession: (id: string) => void;
  /** v0.9.9: apagar o agente (com confirmação; o arquivo vai para a lixeira dos agentes). */
  onDelete: (agent: Agent) => void;
  /** v1.5.0: marca o agente como de estudo ou de trabalho. */
  onSetType: (agent: Agent, tipo: AgentType) => void;
  notice: string | null;
}

/** v1.5.0: onde o terminal aberto por aqui aparece. O já aberto fica onde nasceu (a conversa de estudo,
 * tag "estudo", no Estudo; o resto em Terminais); o novo segue o tipo do agente. */
function destination(agent: Agent, live: Session | null): "estudo" | "terminais" {
  if (live) return live.tag === "estudo" ? "estudo" : "terminais";
  return tipoOf(agent) === "estudo" ? "estudo" : "terminais";
}

type RoomView = "casa" | "lista";
const VIEW_KEY = "metis.casa.vista";
const PERIOD_KEY = "metis.casa.periodo";

function stored<T extends string>(key: string, allowed: readonly T[], fallback: T | null): T | null {
  try {
    const value = localStorage.getItem(key) as T | null;
    return value && allowed.includes(value) ? value : fallback;
  } catch {
    return fallback;
  }
}

function store(key: string, value: string | null) {
  try {
    if (value) localStorage.setItem(key, value);
    else localStorage.removeItem(key);
  } catch {
    // sem armazenamento: vale até fechar
  }
}

/** Largura da ficha que flutua sobre a cena (a câmera deixa o agente fora dela). */
const SHEET_W = 336;

export function AgentsRoom(props: Props) {
  const { client, agents, sessions, tick } = props;
  const [routines, setRoutines] = useState<Routine[]>([]);
  /** Os eventos já gravados (os novos chegam ao vivo por props.events). */
  const [history, setHistory] = useState<AgentEvent[]>([]);
  /** v1.9.0: a casa (o escritório) ou a lista; e o dia ou a noite escolhidos à mão (sem escolha, a hora decide). */
  const [view, setViewState] = useState<RoomView>(() => stored(VIEW_KEY, ["casa", "lista"] as const, "casa") ?? "casa");
  const [period, setPeriodState] = useState<"dia" | "noite" | null>(() => stored(PERIOD_KEY, ["dia", "noite"] as const, null));
  const setView = (value: RoomView) => (setViewState(value), store(VIEW_KEY, value));
  const setPeriod = (value: "dia" | "noite") => {
    // Escolher o que a hora já daria volta ao automático.
    const next = value === (isDay() ? "dia" : "noite") ? null : value;
    setPeriodState(next);
    store(PERIOD_KEY, next);
  };
  const shownPeriod = period ?? (isDay() ? "dia" : "noite");
  useEffect(() => {
    if (!client) return;
    let alive = true;
    client
      .agentEvents(200)
      .then((answer) => alive && setHistory(answer.eventos))
      .catch(() => undefined);
    return () => {
      alive = false;
    };
  }, [client]);
  const events = useMemo(() => {
    const byId = new Map<number, AgentEvent>();
    for (const e of [...props.events, ...history]) if (!byId.has(e.id)) byId.set(e.id, e);
    return [...byId.values()].sort((a, b) => b.ts - a.ts);
  }, [props.events, history]);
  const [, setNow] = useState(0);

  useEffect(() => {
    if (!client) return;
    let alive = true;
    client
      .routines()
      .then((r) => alive && setRoutines(r.routines))
      .catch(() => undefined);
    return () => {
      alive = false;
    };
  }, [client, tick]);

  // Os minutos de "trabalhando · N min" andam sozinhos.
  useEffect(() => {
    const timer = window.setInterval(() => setNow((n) => n + 1), 30_000);
    return () => window.clearInterval(timer);
  }, []);

  // Esc fecha a ficha (e a câmera volta).
  useEffect(() => {
    if (!props.selected || view !== "casa") return;
    const esc = (event: KeyboardEvent) => {
      if (event.key === "Escape" && !(event.target as HTMLElement)?.closest?.("input, textarea, [contenteditable]")) props.onSelect(null);
    };
    window.addEventListener("keydown", esc);
    return () => window.removeEventListener("keydown", esc);
  }, [props.selected, view, props]);

  const desks = useMemo(() => agents.map((agent) => deskOf(agent, sessions, events, routines)), [agents, sessions, events, routines]);
  const current = desks.find((d) => d.agent.id === props.selected) ?? null;
  const places = useMemo(() => savedPlaces(agents.map((a) => a.id)), [agents, props.selected]);
  const count = (...states: SpriteState[]) => desks.filter((d) => states.includes(d.state)).length;
  const chips: { n: number; label: string; color: string; live?: boolean }[] = [
    { n: count("working"), label: "trabalhando", color: "var(--run)", live: true },
    { n: count("waiting"), label: count("waiting") === 1 ? "espera você" : "esperam você", color: "var(--wait)", live: true },
    { n: count("done"), label: count("done") === 1 ? "concluiu" : "concluíram", color: "var(--ok)" },
    { n: count("error"), label: "com erro", color: "var(--err)" },
    { n: count("idle", "sleeping"), label: "descansando", color: "var(--fnt)" },
  ].filter((c) => c.n > 0 || c.label === "trabalhando");
  const pick = (id: string) => props.onSelect(props.selected === id && view === "casa" ? null : id);
  // Na lista há sempre alguém na ficha: o escolhido, senão o primeiro.
  const listed = current ?? desks[0] ?? null;

  const openDesk = (agent: Agent) => {
    const desk = desks.find((d) => d.agent.id === agent.id);
    // A conversa de estudo encerrada não aparece no Estudo: o agente de estudo abre outra.
    const stale = desk?.session?.status === "exited" && tipoOf(agent) === "estudo";
    if (desk?.session && !stale) props.onOpenSession(desk.session.id);
    else props.onLaunch(agent);
  };

  return (
    <div className="room-screen" data-view={view}>
      <header className="room-head">
        <h1 className="screen-title">Casa dos agentes</h1>
        <div className="room-views" role="tablist" aria-label="Visão">
          {(
            [
              ["casa", "A casa", ICON.bank, ICON_FILL.bank],
              ["lista", "Lista", ICON.listView, ICON_FILL.listView],
            ] as const
          ).map(([key, label, icon, fill]) => (
            <button key={key} type="button" role="tab" aria-selected={view === key} onClick={() => setView(key)}>
              <Icon d={view === key ? (fill ?? icon) : icon} size={15} />
              {label}
            </button>
          ))}
        </div>
        <div className="room-chips">
          {chips.map((c) => (
            <span key={c.label} className="room-chip">
              <span className={c.live && c.n > 0 ? "room-chip-dot pulse" : "room-chip-dot"} style={{ background: c.color }} />
              <b>{c.n}</b> {c.label}
            </span>
          ))}
        </div>
        <span className="grow" />
        {view === "casa" && (
          <div className="room-period" role="group" aria-label={period ? `Período: ${period}, escolhido à mão` : "Período: pela hora"}>
            {(
              [
                ["dia", "De dia", ICON.sun, ICON_FILL.sun],
                ["noite", "De noite", ICON.moon, ICON_FILL.moon],
              ] as const
            ).map(([key, label, icon, fill]) => (
              <button
                key={key}
                type="button"
                aria-pressed={shownPeriod === key}
                aria-label={label}
                title={`${label}${period ? "" : " (pela hora agora)"}`}
                onClick={() => setPeriod(key)}
              >
                <Icon d={shownPeriod === key ? (fill ?? icon) : icon} size={16} />
              </button>
            ))}
          </div>
        )}
        <button type="button" className="room-new" onClick={props.onNew}>
          <Icon d={ICON.plus} size={15} />
          Novo agente
        </button>
      </header>
      {props.notice && <p className="room-notice small">{props.notice}</p>}

      {agents.length === 0 ? (
        <div className="room-empty">
          <p>Agente é um papel com prompt próprio que abre o Claude Code ou o Codex já sabendo o que fazer.</p>
          <button type="button" className="room-new" onClick={props.onNew}>
            <Icon d={ICON.plus} size={15} />
            Criar o primeiro agente
          </button>
        </div>
      ) : view === "casa" ? (
        <div className="room-house">
          <RoomScene
            client={client}
            selected={props.selected}
            onSelect={pick}
            onOpen={openDesk}
            period={period}
            zoom
            reserveRight={current ? SHEET_W + 16 : 0}
            items={desks.map((d) => ({
              agent: d.agent,
              state: d.state,
              bubble: d.bubble,
              loud: d.state === "waiting" || d.state === "error",
              color: STATE_COLOR[d.state],
              status: d.status,
            }))}
          />
          <div className="room-dock" role="toolbar" aria-label="Todos os agentes">
            {desks.map((d) => (
              <button
                key={d.agent.id}
                type="button"
                aria-pressed={d.agent.id === props.selected}
                aria-label={`${d.agent.name}, ${d.status}`}
                title={`${d.agent.name} · ${d.status}`}
                onClick={() => pick(d.agent.id)}
                onDoubleClick={() => openDesk(d.agent)}
                style={d.agent.id === props.selected ? { boxShadow: `inset 0 0 0 2px ${d.agent.color}` } : undefined}
              >
                <AgentAvatar agent={d.agent} client={client} size={34} radius={9} dim={d.state === "sleeping" || d.state === "idle"} />
                <span
                  className={d.state === "working" || d.state === "waiting" ? "room-dock-dot pulse" : "room-dock-dot"}
                  style={{ background: STATE_COLOR[d.state] }}
                />
              </button>
            ))}
          </div>
          {!current && (
            <span className="room-hint">
              <Icon d={ICON.handPointing} size={15} />
              clique para ver · arraste para mudar de posto · dois cliques abrem a conversa
            </span>
          )}
          {current && (
            <aside className="room-sheet" aria-label={`Ficha de ${current.agent.name}`} style={{ width: SHEET_W }}>
              <AgentCard desk={current} place={placeName(places[current.agent.id])} floating {...props} />
            </aside>
          )}
        </div>
      ) : (
        <div className="room-list-view">
          <div className="room-list" role="grid" aria-label="Agentes">
            <div className="room-list-head" role="row">
              <span>Agente</span>
              <span>Tipo</span>
              <span>CLI e modelo</span>
              <span>Rotina</span>
              <span>Agora</span>
              <span />
            </div>
            {desks.map((d) => {
              const on = listed?.agent.id === d.agent.id;
              return (
                <div key={d.agent.id} className="room-list-row" role="row" aria-selected={on} onClick={() => props.onSelect(d.agent.id)} onDoubleClick={() => openDesk(d.agent)}>
                  <span className="room-list-who">
                    <AgentAvatar agent={d.agent} client={client} size={34} radius={10} />
                    <span className="room-list-text">
                      <span className="room-list-name">{d.agent.name}</span>
                      <span className="room-list-role">{d.agent.description || `${d.agent.id}.md`}</span>
                    </span>
                  </span>
                  <span>
                    <span className="room-tag" data-tipo={tipoOf(d.agent)}>
                      {TIPO_LABEL[tipoOf(d.agent)]}
                    </span>
                  </span>
                  <span className="mono room-list-cli">
                    {d.agent.cli === "outra" ? d.agent.command || "outra" : d.agent.cli}
                    {d.agent.model ? ` · ${d.agent.model}` : ""}
                  </span>
                  <span className="room-list-cli">{d.routine ? routineLabel(d.routine) : "sem rotina"}</span>
                  <span className="room-list-state" style={{ color: STATE_COLOR[d.state] }}>
                    <span className={d.state === "working" || d.state === "waiting" ? "room-chip-dot pulse" : "room-chip-dot"} style={{ background: STATE_COLOR[d.state] }} />
                    {d.status}
                  </span>
                  <span>
                    <button
                      type="button"
                      className="room-icon-btn"
                      title={`Apagar ${d.agent.name}`}
                      aria-label={`Apagar ${d.agent.name}`}
                      onClick={(event) => {
                        event.stopPropagation();
                        props.onDelete(d.agent);
                      }}
                    >
                      <Icon d={ICON.trash} size={14} />
                    </button>
                  </span>
                </div>
              );
            })}
          </div>
          {listed && (
            <aside className="room-side" aria-label={`Ficha de ${listed.agent.name}`}>
              <AgentCard desk={listed} place={placeName(places[listed.agent.id])} {...props} />
            </aside>
          )}
        </div>
      )}
    </div>
  );
}

function AgentCard({
  desk,
  place,
  floating,
  client,
  accounts,
  connectors,
  onEdit,
  onLaunch,
  onOpenSession,
  onDelete,
  onSetType,
  onSelect,
}: Props & { desk: Desk; place: string; floating?: boolean }) {
  const { agent, session, routine } = desk;
  const live = session && session.status !== "exited" ? session : null;
  const target = destination(agent, live);
  const tipo = tipoOf(agent);
  const accountName =
    agent.cli === "outra" ? "—" : agent.account ? (accounts[agent.cli].accounts.find((a) => a.id === agent.account)?.name ?? agent.account) : "a conta em uso";
  const allowed =
    agent.cli === "outra"
      ? "nenhum (outra CLI)"
      : agent.connectors === "nenhum"
        ? "nenhum"
        : agent.connectors
          ? agent.connectors
              .split(",")
              .map((id) => connectors.find((c) => c.id === id)?.name ?? id)
              .join(" · ")
          : connectors.length
            ? `todas as contas (${connectors.length})`
            : "todas as contas";
  const rows: [string, string, boolean?][] = [
    ["CLI", agent.cli === "outra" ? agent.command || "outra" : agent.cli === "claude" ? "Claude Code" : "Codex"],
    ["Conta", accountName],
    ["Modelo", agent.model || "padrão da CLI"],
    ["Rotina", routine ? routineLabel(routine) : "nenhuma"],
    ["Conectores", allowed, true],
    ...(place ? ([["Lugar", place]] as [string, string][]) : []),
  ];
  const openLabel = live
    ? live.status === "waiting"
      ? "Responder agora"
      : target === "estudo"
        ? "Ir para o Estudo"
        : "Ir para a conversa"
    : target === "estudo"
      ? "Abrir no Estudo"
      : "Abrir a conversa";
  return (
    <div className="room-card" data-floating={floating ? "true" : undefined}>
      <div className="room-hero" style={{ ["--glow" as string]: agent.color }}>
        <span className="room-hero-glow" aria-hidden="true" />
        <span className="room-hero-figure">
          <AgentSprite agent={agent} client={client} size={128} state={desk.state} />
        </span>
        <span className="room-hero-floor" aria-hidden="true" />
        <span className="room-hero-state" style={{ color: STATE_COLOR[desk.state] }}>
          <span className={desk.state === "working" || desk.state === "waiting" ? "room-chip-dot pulse" : "room-chip-dot"} style={{ background: STATE_COLOR[desk.state] }} />
          {desk.status}
        </span>
        {floating && (
          <button type="button" className="room-hero-close" aria-label="Fechar a ficha" title="Fechar (Esc)" onClick={() => onSelect(null)}>
            <Icon d={ICON.close} size={15} />
          </button>
        )}
      </div>

      <div className="room-card-body">
        <div>
          <div className="room-card-title">
            <span className="room-card-name">{agent.name}</span>
            <span className="room-tag" data-tipo={tipo}>
              {TIPO_LABEL[tipo]}
            </span>
          </div>
          <div className="room-card-role">{agent.description || `${agent.id}.md`}</div>
        </div>

        <div className="room-now">
          <span className="room-label">Agora</span>
          <span className="room-now-text">{desk.message}</span>
        </div>

        <div className="room-actions">
          <button
            type="button"
            className="room-open"
            title={target === "estudo" ? "Abre no painel do agente na aba Estudo" : "Abre a conversa do agente"}
            onClick={() => (live ? onOpenSession(live.id) : onLaunch(agent))}
          >
            {openLabel}
          </button>
          <button type="button" className="room-edit" onClick={() => onEdit(agent.id)}>
            Editar
          </button>
          <button type="button" className="room-icon-btn bordered" title={`Apagar ${agent.name}`} aria-label={`Apagar ${agent.name}`} onClick={() => onDelete(agent)}>
            <Icon d={ICON.trash} size={15} />
          </button>
        </div>

        <div className="room-props">
          <div className="room-prop">
            <span className="room-prop-key">Tipo</span>
            <span className="room-prop-value">
              <span className="segmented" role="radiogroup" aria-label={`Tipo de ${agent.name}`}>
                {(["trabalho", "estudo"] as const).map((value) => (
                  <button
                    key={value}
                    type="button"
                    role="radio"
                    aria-checked={tipo === value}
                    disabled={value === "estudo" && agent.cli === "outra"}
                    title={
                      value === "estudo"
                        ? agent.cli === "outra"
                          ? "Agente de estudo é do Claude ou do Codex"
                          : "Aberto por aqui, o terminal vira uma conversa no painel do Estudo"
                        : "Aberto por aqui, o terminal abre em Terminais"
                    }
                    onClick={() => onSetType(agent, value)}
                  >
                    {TIPO_LABEL[value]}
                  </button>
                ))}
              </span>
            </span>
          </div>
          {rows.map(([key, value, link]) => (
            <div key={key} className="room-prop">
              <span className="room-prop-key">{key}</span>
              <span className="room-prop-value" style={link ? { color: "var(--acct)" } : undefined}>
                {value}
              </span>
            </div>
          ))}
        </div>

        {agent.pain && (
          <div className="room-block">
            <span className="room-label">Dor que resolve</span>
            <span className="room-block-text">{agent.pain}</span>
          </div>
        )}

        <div className="room-block">
          <span className="room-label">Missão</span>
          <span className="room-mission-text">{mission(agent)}</span>
        </div>

        <div className="room-sprite-row">
          <AgentAvatar agent={agent} client={client} size={36} radius={10} />
          <span className="room-sprite-note">
            {agent.sprite ? "Sprite desenhada pelo GPT no modelo da MÊTIS" : "Sem sprite própria: o busto greco-romano"}
          </span>
          <button type="button" className="room-link" onClick={() => onEdit(agent.id)}>
            {agent.sprite ? "gerar outras" : "criar sprite"}
          </button>
        </div>
      </div>
    </div>
  );
}
