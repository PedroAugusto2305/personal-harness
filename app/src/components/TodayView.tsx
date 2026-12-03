import { useEffect, useMemo, useState } from "react";
import { KindIcon } from "./KindIcon";
import { ICON, Icon } from "../icons";
import { useCardDrag } from "../lib/cardDrag";
import type { CoreClient } from "../lib/core";
import { money, pct, resetIn, shortPath, tokens } from "../lib/format";
import type {
  Accounts,
  Agent,
  AgentEvent,
  Approval,
  BoardProject,
  BrainGraphData,
  ConnectorAccount,
  RateWindow,
  Routine,
  RoutineDraft,
  RoutineRun,
  SessionGlance,
  Session,
  Stage,
  Suggestion,
  TodayData,
  Usage,
} from "../types";
import { AgentAvatar, AgentSprite } from "./AgentSprite";
import { deskOf } from "./AgentsRoom";
import { BrandIcon, brandFor } from "./BrandIcon";
import { ProjectGraph } from "./ProjectGraph";
import { useTodaySpend } from "./StatusBar";
import { SuggestionCard } from "./SuggestionCard";
import "./today.css";
import { Select } from "../ui/Select";
import { Modal } from "../ui/Modal";

interface Props {
  client: CoreClient | null;
  tick: number;
  agents: Agent[];
  sessions: Session[];
  approvals: Approval[];
  hasSlack: boolean;
  onOpenSession: (id: string) => void;
  onOpenTasks: (project: string) => void;
  onDecide: (id: string, approve: boolean) => void;
  onToast: (message: string) => void;
  /** v0.8: sugestões de precedente esperando o Pedro, de todos os projetos. */
  suggestionsTick: number;
  onOpenNote: (title: string) => void;
  /** v0.9.8: cota dos planos, por conta. */
  usage: Usage;
  accounts: Accounts;
  onOpenAccounts: () => void;
  /** v0.9.9: o Hoje do mockup. */
  events: AgentEvent[];
  connectors: ConnectorAccount[];
  onView: (view: "kanban" | "brain" | "agents" | "connectors") => void;
  onOpenKanban: (project?: string) => void;
}

const DAY_SHORT = ["seg", "ter", "qua", "qui", "sex", "sáb", "dom"];
const STATUS: Record<string, { label: string; tone: string }> = {
  rodou: { label: "rodou", tone: "ok" },
  recuperada: { label: "rodou ao acordar", tone: "ok" },
  manual: { label: "rodou (manual)", tone: "ok" },
  pulou: { label: "pulou", tone: "warn" },
  erro: { label: "erro", tone: "err" },
};
const EMPTY: RoutineDraft = { name: "", agent: "", cli: "claude", folder: "", days: [0, 1, 2, 3, 4, 5], time: "09:00", catchup: 60, notify: true, active: true, prompt: "" };
const message = (cause: unknown) => (cause instanceof Error ? cause.message : String(cause));

const clock = (iso: string) => new Date(iso).toLocaleTimeString("pt-BR", { hour: "2-digit", minute: "2-digit" });
const nextLabel = (iso?: string | null) => {
  if (!iso) return "sem próxima";
  const date = new Date(iso);
  const today = new Date();
  const tomorrow = new Date(today.getTime() + 86400000);
  const day =
    date.toDateString() === today.toDateString()
      ? "hoje"
      : date.toDateString() === tomorrow.toDateString()
        ? "amanhã"
        : date.toLocaleDateString("pt-BR", { weekday: "short", day: "2-digit", month: "2-digit" });
  return `${day} ${clock(iso)}`;
};
const daysLabel = (days: number[]) =>
  days.length === 7 ? "todo dia" : days.join(",") === "0,1,2,3,4,5" ? "seg a sáb" : days.join(",") === "0,1,2,3,4" ? "seg a sex" : days.map((d) => DAY_SHORT[d]).join(", ");

function RoutineEditor(props: {
  client: CoreClient;
  agents: Agent[];
  routine: Routine | null;
  onClose: () => void;
  onToast: (m: string) => void;
}) {
  const { client, routine } = props;
  const [draft, setDraft] = useState<RoutineDraft>(routine ? { ...EMPTY, ...routine } : EMPTY);
  const [error, setError] = useState<string | null>(null);
  const [confirm, setConfirm] = useState(false);
  const set = <K extends keyof RoutineDraft>(key: K, value: RoutineDraft[K]) => setDraft((d) => ({ ...d, [key]: value }));
  const agent = props.agents.find((a) => a.id === draft.agent);

  const save = async () => {
    setError(null);
    try {
      const saved = await client.saveRoutine(draft, routine?.id);
      props.onToast(`Rotina "${saved.name}" salva; próxima: ${nextLabel(saved.next)}.`);
      props.onClose();
    } catch (cause) {
      setError(message(cause));
    }
  };

  return (
    <div className="routine-editor td-modal">
      <div className="routine-editor-head">
        <strong>{routine ? routine.name : "Nova rotina"}</strong>
        <button type="button" className="link-btn" onClick={props.onClose}>
          fechar
        </button>
      </div>
      <label>
        <span className="small">Nome</span>
        <input value={draft.name} onChange={(e) => set("name", e.target.value)} placeholder="Check-in de estudo" />
      </label>
      <label>
        <span className="small">Agente</span>
        <Select value={draft.agent} onChange={(choice) => set("agent", choice)}>
          <option value="">Nenhum (Claude ou Codex puro)</option>
          {props.agents.map((a) => (
            <option key={a.id} value={a.id}>
              {a.name} · {a.description}
            </option>
          ))}
        </Select>
      </label>
      {!agent && (
        <label>
          <span className="small">CLI</span>
          <Select value={draft.cli} onChange={(choice) => set("cli", choice as RoutineDraft["cli"])}>
            <option value="claude">Claude Code</option>
            <option value="codex">Codex</option>
          </Select>
        </label>
      )}
      <div>
        <span className="small">Dias</span>
        <div className="routine-days">
          {DAY_SHORT.map((label, day) => (
            <button
              key={label}
              type="button"
              className="filter-chip"
              aria-pressed={draft.days.includes(day)}
              onClick={() => set("days", draft.days.includes(day) ? draft.days.filter((d) => d !== day) : [...draft.days, day].sort())}
            >
              {label}
            </button>
          ))}
        </div>
      </div>
      <div className="routine-row">
        <label>
          <span className="small">Hora</span>
          <input type="time" value={draft.time} onChange={(e) => set("time", e.target.value)} />
        </label>
        <label title="Se o Mac estava dormindo na hora: roda se acordar até esse tempo depois; senão, pula">
          <span className="small">Recuperar até (min)</span>
          <input type="number" min={0} value={draft.catchup} onChange={(e) => set("catchup", Number(e.target.value))} />
        </label>
      </div>
      <label>
        <span className="small routine-hint">Pasta {agent?.folder ? `(vazio = a do agente: ${shortPath(agent.folder)})` : "(vazio = sua pasta pessoal)"}</span>
        <input value={draft.folder} onChange={(e) => set("folder", e.target.value)} spellCheck={false} />
      </label>
      <label>
        <span className="small">Pedido (a primeira mensagem para o agente)</span>
        <textarea rows={6} value={draft.prompt} onChange={(e) => set("prompt", e.target.value)} />
      </label>
      <label className="routine-check small">
        <input type="checkbox" checked={draft.notify} onChange={(e) => set("notify", e.target.checked)} />
        avisar no Slack quando abrir (toca no iPhone)
      </label>
      <label className="routine-check small">
        <input type="checkbox" checked={draft.active} onChange={(e) => set("active", e.target.checked)} />
        ativa
      </label>
      {error && <p className="conn-error small">{error}</p>}
      <div className="routine-actions">
        {routine &&
          (confirm ? (
            <span className="small">
              apagar?{" "}
              <button
                type="button"
                className="link-btn danger"
                onClick={() =>
                  void client
                    .deleteRoutine(routine.id)
                    .then(() => {
                      props.onToast(`Rotina "${routine.name}" foi para a lixeira.`);
                      props.onClose();
                    })
                    .catch((cause) => setError(message(cause)))
                }
              >
                sim
              </button>{" "}
              <button type="button" className="link-btn" onClick={() => setConfirm(false)}>
                não
              </button>
            </span>
          ) : (
            <button type="button" className="link-btn" onClick={() => setConfirm(true)}>
              apagar
            </button>
          ))}
        <button type="button" className="btn primary" disabled={!draft.name.trim() || !draft.prompt.trim() || !draft.days.length} onClick={() => void save()}>
          Salvar
        </button>
      </div>
    </div>
  );
}

/** v1.9.0: o que pede o Pedro na Entrada do Início, de onde vem e o que dá para fazer ali mesmo. */
type Kind = "aprovacao" | "pergunta" | "erro" | "entrega" | "rotina" | "precedente";
const KIND: Record<Kind, { label: string; color: string; rank: number }> = {
  aprovacao: { label: "aprovação", color: "var(--wait)", rank: 0 },
  pergunta: { label: "pergunta", color: "var(--wait)", rank: 1 },
  erro: { label: "erro", color: "var(--err)", rank: 2 },
  entrega: { label: "entrega", color: "var(--ok)", rank: 3 },
  rotina: { label: "rotina", color: "var(--warn)", rank: 4 },
  precedente: { label: "precedente", color: "var(--acct)", rank: 5 },
};
interface InboxItem {
  key: string;
  kind: Kind;
  agent: Agent | null;
  who: string;
  ts: number;
  title: string;
  snippet: string;
  session?: Session;
  approval?: Approval;
  suggestion?: Suggestion;
  routine?: Routine;
  run?: RoutineRun;
}
type Filter = "tudo" | "voce" | "entregas" | "brain";
const FILTERS: { key: Filter; label: string; kinds: Kind[] | null }[] = [
  { key: "tudo", label: "Tudo", kinds: null },
  { key: "voce", label: "Pedem você", kinds: ["aprovacao", "pergunta", "erro"] },
  { key: "entregas", label: "Entregas", kinds: ["entrega", "rotina"] },
  { key: "brain", label: "Do Brain", kinds: ["precedente"] },
];
const secs = (t: number) => (t > 1e12 ? t / 1000 : t);
const ago = (t: number) => {
  const min = Math.max(0, Math.round((Date.now() / 1000 - secs(t)) / 60));
  if (min < 1) return "agora";
  if (min < 60) return `${min} min`;
  const h = Math.round(min / 60);
  return h < 24 ? `${h} h` : `${Math.round(h / 24)} d`;
};
const flat = (text: string, size: number) => {
  const one = text.replace(/\s+/g, " ").replace(/[*_`#>]/g, "").trim();
  return one.length > size ? `${one.slice(0, size - 1).trimEnd()}…` : one;
};
const greeting = (date: Date) => {
  const h = date.getHours();
  return h >= 5 && h < 12 ? "Bom dia" : h >= 12 && h < 18 ? "Boa tarde" : "Boa noite";
};
/** "Aurora, Imu e Paladino" */
const names = (list: string[]) => (list.length <= 1 ? (list[0] ?? "") : `${list.slice(0, -1).join(", ")} e ${list[list.length - 1]}`);
const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`;
const STATE_COLOR: Record<string, string> = {
  waiting: "var(--wait)",
  working: "var(--run)",
  done: "var(--ok)",
  error: "var(--err)",
  idle: "var(--fnt)",
  sleeping: "var(--fnt)",
};

export function TodayView(props: Props) {
  const { client, tick } = props;
  const spend = useTodaySpend(client);
  const [today, setToday] = useState<TodayData | null>(null);
  const [routines, setRoutines] = useState<Routine[]>([]);
  const [projects, setProjects] = useState<BoardProject[]>([]);
  const [graph, setGraph] = useState<BrainGraphData | null>(null);
  const [suggestions, setSuggestions] = useState<Suggestion[]>([]);
  const [editing, setEditing] = useState<Routine | "nova" | null>(null);
  const [capture, setCapture] = useState("");
  const [sending, setSending] = useState(false);
  /** Os eventos já gravados (para o que cada agente disse por último). */
  const [history, setHistory] = useState<AgentEvent[]>([]);
  const [filter, setFilter] = useState<Filter>("tudo");
  const [picked, setPicked] = useState<string | null>(null);
  /** "Depois": some da Entrada até a tela abrir de novo. */
  const [later, setLater] = useState<Set<string>>(() => new Set());
  const [glance, setGlance] = useState<SessionGlance | null>(null);
  const [reply, setReply] = useState("");

  useEffect(() => {
    if (!client) return;
    let alive = true;
    const load = () => {
      void client.today().then((t) => alive && setToday(t)).catch(() => undefined);
      void client.routines().then((r) => alive && setRoutines(r.routines)).catch(() => undefined);
      void client.boardProjects().then((p) => alive && setProjects(p)).catch(() => undefined);
    };
    load();
    const timer = window.setInterval(load, 60000);
    return () => {
      alive = false;
      window.clearInterval(timer);
    };
  }, [client, tick, editing]);

  useEffect(() => {
    if (!client) return;
    let alive = true;
    void client.brainGraph().then((g) => alive && setGraph(g)).catch(() => undefined);
    void client
      .agentEvents(150)
      .then((answer) => alive && setHistory(answer.eventos))
      .catch(() => undefined);
    return () => {
      alive = false;
    };
  }, [client, tick]);

  useEffect(() => {
    if (!client) return;
    void client
      .suggestions()
      .then(setSuggestions)
      .catch(() => setSuggestions([]));
  }, [client, props.suggestionsTick]);

  const drag = useCardDrag((col, name) => void moveProject(name, (col === "none" ? "" : col) as Stage));
  const moveProject = async (name: string, stage: Stage) => {
    if (!client) return;
    const before = projects;
    if (before.find((p) => p.name === name)?.stage === stage) return;
    setProjects((all) => all.map((p) => (p.name === name ? { ...p, stage } : p)));
    try {
      const saved = await client.setStage(name, stage);
      setProjects((all) => all.map((p) => (p.name === name ? saved : p)));
    } catch (cause) {
      setProjects(before);
      props.onToast(message(cause));
    }
  };

  const events = useMemo(() => {
    const byId = new Map<number, AgentEvent>();
    for (const e of [...props.events, ...history]) if (!byId.has(e.id)) byId.set(e.id, e);
    return [...byId.values()].sort((a, b) => b.ts - a.ts);
  }, [props.events, history]);
  const desks = useMemo(() => props.agents.map((a) => deskOf(a, props.sessions, events, routines)), [props.agents, props.sessions, events, routines]);

  const items = useMemo(() => {
    const list: InboxItem[] = [];
    const byName = (who: string) => props.agents.find((a) => a.name === who || who.startsWith(`${a.name} `)) ?? null;
    const byId = (id: string | null | undefined) => (id ? (props.agents.find((a) => a.id === id) ?? null) : null);
    for (const approval of props.approvals) {
      const session = props.sessions.find((s) => s.id === approval.session);
      list.push({
        key: `ap-${approval.id}`,
        kind: "aprovacao",
        agent: byName(approval.who) ?? byId(session?.agent),
        who: approval.who,
        ts: approval.created,
        title: approval.summary || approval.tool,
        snippet: `quer agir em ${approval.account} · ${approval.tool}`,
        approval,
        session,
      });
    }
    for (const session of props.sessions) {
      if (session.kind !== "claude" && session.kind !== "codex") continue;
      const agent = byId(session.agent);
      const who = agent?.name ?? (session.kind === "claude" ? "Claude Code" : "Codex");
      const last = events.find((e) => e.session === session.id);
      const title = session.title || shortPath(session.cwd);
      if (session.status === "waiting") {
        const done = session.atencao === "terminou";
        list.push({
          key: `s-${session.id}`,
          kind: done ? "entrega" : "pergunta",
          agent,
          who,
          ts: session.status_desde ?? session.created_at,
          title,
          snippet: last?.preview ? flat(last.preview, 200) : done ? "Terminou e espera você revisar." : "Espera uma resposta sua.",
          session,
        });
      } else if (session.status === "exited" && session.exit_code) {
        list.push({ key: `s-${session.id}`, kind: "erro", agent, who, ts: session.status_desde ?? session.created_at, title, snippet: `Saiu com código ${session.exit_code}.`, session });
      }
    }
    for (const slot of today?.slots ?? []) {
      const run = slot.run;
      if (!run || (run.status !== "erro" && run.status !== "pulou")) continue;
      const agent = byId(slot.routine.agent) ?? byName(slot.routine.agent);
      list.push({
        key: `r-${run.id}`,
        kind: "rotina",
        agent,
        who: agent?.name ?? "Rotina",
        ts: run.ts,
        title: `${slot.routine.name} ${STATUS[run.status]?.label ?? run.status}`,
        snippet: run.detail || (run.status === "pulou" ? "O Mac estava dormindo na hora e passou do tempo de recuperar." : "A rotina não abriu."),
        routine: slot.routine,
        run,
      });
    }
    for (const suggestion of suggestions) {
      list.push({
        key: `sg-${suggestion.id}`,
        kind: "precedente",
        agent: null,
        who: `Brain · ${suggestion.source_project}`,
        ts: suggestion.created,
        title: suggestion.title,
        snippet: flat(suggestion.motivo || suggestion.resumo, 200),
        suggestion,
      });
    }
    return list.sort((a, b) => KIND[a.kind].rank - KIND[b.kind].rank || secs(b.ts) - secs(a.ts));
  }, [props.approvals, props.sessions, props.agents, events, today, suggestions]);

  const visible = items.filter((i) => !later.has(i.key));
  const shown = visible.filter((i) => {
    const kinds = FILTERS.find((f) => f.key === filter)!.kinds;
    return !kinds || kinds.includes(i.kind);
  });
  const current = shown.find((i) => i.key === picked) ?? shown[0] ?? null;
  const glanceId = current?.session && current.kind !== "aprovacao" ? current.session.id : null;

  useEffect(() => {
    setGlance(null);
    setReply("");
    if (!client || !glanceId) return;
    let alive = true;
    void client
      .sessionGlance(glanceId)
      .then((g) => alive && setGlance(g))
      .catch(() => undefined);
    return () => {
      alive = false;
    };
  }, [client, glanceId, tick]);

  // J e K andam pela Entrada (fora de campo de texto).
  useEffect(() => {
    const keys = (event: KeyboardEvent) => {
      if (event.metaKey || event.ctrlKey || event.altKey) return;
      if ((event.target as HTMLElement)?.closest?.("input, textarea, select, [contenteditable], [role='dialog']")) return;
      const key = event.key.toLowerCase();
      if (key !== "j" && key !== "k") return;
      const at = shown.findIndex((i) => i.key === current?.key);
      const next = shown[Math.min(shown.length - 1, Math.max(0, at + (key === "j" ? 1 : -1)))];
      if (next) {
        event.preventDefault();
        setPicked(next.key);
        document.getElementById(`td-item-${next.key}`)?.scrollIntoView({ block: "nearest" });
      }
    };
    window.addEventListener("keydown", keys);
    return () => window.removeEventListener("keydown", keys);
  }, [shown, current]);

  if (!client) return <div className="td" />;
  const agentOf = (id: string) => props.agents.find((a) => a.id === id);
  const now = today ? new Date(today.now) : new Date();
  const date = now.toLocaleDateString("pt-BR", { weekday: "short", day: "numeric", month: "long" });
  const time = now.toLocaleTimeString("pt-BR", { hour: "2-digit", minute: "2-digit" });
  const live = props.sessions.filter((s) => (s.kind === "claude" || s.kind === "codex") && s.status !== "exited");
  const openActions = projects.reduce((n, p) => n + p.tasks.pendente + p.tasks["em-andamento"] + p.tasks["em-teste"], 0);

  const working = desks.filter((d) => d.state === "working").length;
  const asking = visible.filter((i) => i.kind === "aprovacao" || i.kind === "pergunta" || i.kind === "erro").length;
  const deliveries = visible.filter((i) => i.kind === "entrega").length;
  const parts = [
    working ? plural(working, "trabalhando", "trabalhando") : "",
    asking ? `${plural(asking, "coisa esperando", "coisas esperando")} você` : "",
    deliveries ? plural(deliveries, "entrega para revisar", "entregas para revisar") : "",
  ].filter(Boolean);
  const summary = parts.length
    ? `${names(parts).replace(/^./, (c) => c.toUpperCase())}. ${plural(live.length, "conversa aberta", "conversas abertas")} e ${plural(openActions, "ação aberta", "ações abertas")} nos projetos.`
    : `Nada pede você agora. ${plural(openActions, "ação aberta", "ações abertas")} nos projetos.`;

  // A ágora: quem está em ação, de pé e falando; o resto descansa.
  const RANK: Record<string, number> = { waiting: 0, working: 1, error: 2, done: 3, idle: 4, sleeping: 5 };
  const sorted = [...desks].sort((a, b) => RANK[a.state] - RANK[b.state]);
  const active = sorted.filter((d) => d.state !== "idle" && d.state !== "sleeping");
  const stage = (active.length ? active : sorted).slice(0, 5);
  const resting = sorted.filter((d) => !stage.includes(d));
  const openDesk = (d: (typeof desks)[number]) => (d.session && d.session.status !== "exited" ? props.onOpenSession(d.session.id) : props.onView("agents"));

  const send = async () => {
    const text = capture.trim();
    if (!text || sending) return;
    setSending(true);
    try {
      const answer = await client.capture(text);
      setCapture("");
      props.onToast(answer.mensagem || "Mandado para o Hermes.");
    } catch (cause) {
      props.onToast(message(cause));
    } finally {
      setSending(false);
    }
  };

  const run = (routine: Routine) =>
    void client
      .runRoutine(routine.id)
      .then((r) => props.onToast(r.status === "erro" ? `Erro: ${r.detail}` : `${routine.name} abriu num terminal.`))
      .catch((cause) => props.onToast(message(cause)));

  const answer = async (item: InboxItem) => {
    const text = reply.trim();
    if (!text || !item.session) return;
    try {
      await client.sendToSession(item.session.id, text);
      setReply("");
      props.onToast(`Mandado para ${item.who}.`);
    } catch (cause) {
      props.onToast(message(cause));
    }
  };

  const postpone = (item: InboxItem) => {
    const at = shown.findIndex((i) => i.key === item.key);
    setLater((all) => new Set(all).add(item.key));
    setPicked(shown[at + 1]?.key ?? shown[at - 1]?.key ?? null);
  };

  // Colunas do mini-kanban: os estágios de sempre, mais "Ideia" e "Sem estágio" quando têm projeto.
  const stages: { key: Stage; label: string }[] = [
    { key: "", label: "Sem estágio" },
    { key: "ideia", label: "Ideia" },
    { key: "planejando", label: "Planejando" },
    { key: "construindo", label: "Construindo" },
    { key: "em-producao", label: "Em produção" },
    { key: "pausado", label: "Pausado" },
  ].filter((s) => (s.key !== "" && s.key !== "ideia") || projects.some((p) => p.stage === s.key)) as { key: Stage; label: string }[];
  const sessionsIn = (p: BoardProject) => {
    const dir = p.directory?.replace(/^~/, "") ?? "";
    return dir ? live.filter((s) => s.cwd.endsWith(dir) || s.cwd.includes(`${dir}/`) || (p.directory && s.cwd.startsWith(p.directory))) : [];
  };

  return (
    <div className="td">
      <div className="td-body">
        <section className="td-agora" aria-label="Agentes agora">
          <div className="td-hello">
            <span className="td-eyebrow">
              {date} · {time}
            </span>
            <h1 className="td-greet">{greeting(now)}, Pedro.</h1>
            <p className="td-summary">{summary}</p>
            {today?.study && !today.study.rest_day && (
              <span className="td-study" data-risk={today.study.risk ? "true" : undefined}>
                <Icon d={ICON.study} size={14} />
                {Math.round(today.study.today)} min de estudo hoje (piso {today.study.floor})
                {today.study.risk ? " · ontem ficou abaixo do piso: hoje não pode passar em branco" : ""}
              </span>
            )}
            <form
              className="td-capture"
              onSubmit={(event) => {
                event.preventDefault();
                void send();
              }}
            >
              <label className="td-capture-input">
                <span className="sr-only">Captura rápida para o Hermes</span>
                <input value={capture} onChange={(e) => setCapture(e.target.value)} placeholder="Mande para o Hermes: vira tarefa, lembrete ou nota" />
              </label>
              <span className="td-kbd mono" title="Atalho global da captura rápida">
                ⌥ espaço
              </span>
              <button type="submit" className="td-send" aria-label="Enviar para o Hermes" disabled={!capture.trim() || sending}>
                <Icon d={ICON.up} size={14} />
              </button>
            </form>
          </div>

          <div className="td-stage">
            {stage.map((d) => (
              <button key={d.agent.id} type="button" className="td-actor" title={d.message} aria-label={`${d.agent.name}, ${d.status}`} onClick={() => openDesk(d)}>
                <span className="td-say" data-state={d.state}>
                  <span className="pixel-bubble">{d.bubble}</span>
                  <span className="td-say-tail" aria-hidden="true">
                    <span />
                    <span />
                  </span>
                </span>
                <AgentSprite agent={d.agent} client={client} size={92} state={d.state} />
                <span className="td-actor-name">
                  <span className={d.state === "working" || d.state === "waiting" ? "td-dot pulse" : "td-dot"} style={{ background: STATE_COLOR[d.state] }} />
                  {d.agent.name}
                </span>
              </button>
            ))}
            {!desks.length && (
              <button type="button" className="td-empty-stage" onClick={() => props.onView("agents")}>
                Nenhum agente ainda. Crie o primeiro na Casa dos agentes.
              </button>
            )}
          </div>

          {resting.length > 0 && (
            <button type="button" className="td-resting" onClick={() => props.onView("agents")} title="Abrir a Casa dos agentes">
              <Icon d={ICON.moon} size={14} />
              {names(resting.slice(0, 4).map((d) => d.agent.name))}
              {resting.length > 4 ? ` e mais ${resting.length - 4}` : ""} {resting.length === 1 ? "descansa" : "descansam"}
            </button>
          )}
          <button type="button" className="td-home" onClick={() => props.onOpenNote("HOME")} title="Abrir a nota HOME do Brain">
            HOME
          </button>
          <span className="td-floor" aria-hidden="true" />
        </section>

        <div className="td-desk" data-empty={visible.length ? undefined : "true"}>
          <section className="td-inbox" aria-label="Entrada">
            <div className="td-inbox-head">
              <h2>Entrada</h2>
              {FILTERS.map((f) => {
                const n = f.kinds ? visible.filter((i) => f.kinds!.includes(i.kind)).length : visible.length;
                return (
                  <button key={f.key} type="button" className="td-filter" aria-pressed={filter === f.key} onClick={() => setFilter(f.key)}>
                    {f.label}
                    <span>{n}</span>
                  </button>
                );
              })}
            </div>
            <div className="td-inbox-list">
              {shown.map((item) => (
                <button
                  key={item.key}
                  id={`td-item-${item.key}`}
                  type="button"
                  className="td-item"
                  aria-pressed={current?.key === item.key}
                  onClick={() => setPicked(item.key)}
                  onDoubleClick={() => item.session && props.onOpenSession(item.session.id)}
                >
                  {item.agent ? (
                    <AgentAvatar agent={item.agent} client={client} size={42} radius={12} />
                  ) : (
                    <span className="td-item-icon">
                      <Icon d={item.kind === "precedente" ? ICON.brain : item.kind === "rotina" ? ICON.clock : ICON.term} size={19} />
                    </span>
                  )}
                  <span className="td-item-text">
                    <span className="td-item-top">
                      <span className="td-item-who">{item.who}</span>
                      <span className="td-chip" style={{ color: KIND[item.kind].color, background: `color-mix(in srgb, ${KIND[item.kind].color} 15%, transparent)` }}>
                        {KIND[item.kind].label}
                      </span>
                      <span className="grow" />
                      <span className="td-item-time">{ago(item.ts)}</span>
                    </span>
                    <span className="td-item-title">{item.title}</span>
                    <span className="td-item-snippet">{item.snippet}</span>
                  </span>
                </button>
              ))}
              {!shown.length && (
                <p className="td-inbox-empty">
                  {visible.length ? "Nada neste filtro." : "Nada esperando você. Pedidos de aprovação, perguntas dos agentes, entregas e precedentes do Brain aparecem aqui."}
                  {later.size > 0 && (
                    <button type="button" className="td-link" onClick={() => setLater(new Set())}>
                      mostrar os {later.size} deixados para depois
                    </button>
                  )}
                </p>
              )}
            </div>
          </section>

          <section className="td-open" aria-label="Item aberto">
            {current ? (
              <>
                <div className="td-open-figure">
                  {current.agent ? (
                    <AgentSprite agent={current.agent} client={client} size={132} state={current.kind === "pergunta" || current.kind === "aprovacao" ? "waiting" : current.kind === "erro" ? "error" : current.kind === "entrega" ? "done" : "idle"} />
                  ) : (
                    <span className="td-open-icon">
                      <Icon d={current.kind === "precedente" ? ICON.brain : ICON.clock} size={44} />
                    </span>
                  )}
                  <span className="td-open-shadow" aria-hidden="true" />
                </div>
                <div className="td-open-body">
                  <span className="td-eyebrow">
                    {current.who} · {KIND[current.kind].label} · há {ago(current.ts)}
                  </span>
                  <h2 className="td-open-title">{current.title}</h2>

                  {current.approval && (
                    <>
                      <p className="td-open-text">
                        <strong>{current.approval.who}</strong> quer agir em <strong>{current.approval.account}</strong>: {current.approval.summary}
                      </p>
                      <span className="td-open-code mono">{current.approval.tool}</span>
                      <div className="td-open-actions">
                        <button type="button" className="td-primary" onClick={() => props.onDecide(current.approval!.id, true)}>
                          Aprovar
                        </button>
                        <button type="button" className="td-secondary" onClick={() => props.onDecide(current.approval!.id, false)}>
                          Recusar
                        </button>
                        {current.session && (
                          <button type="button" className="td-ghost" onClick={() => props.onOpenSession(current.session!.id)}>
                            Ver a conversa
                          </button>
                        )}
                      </div>
                    </>
                  )}

                  {current.suggestion && (
                    <div className="td-open-suggestion">
                      <SuggestionCard client={client} item={current.suggestion} showTarget compact onOpenNote={props.onOpenNote} onDone={props.onToast} onError={props.onToast} />
                    </div>
                  )}

                  {current.run && current.routine && (
                    <>
                      <p className="td-open-text">{current.snippet}</p>
                      <div className="td-open-actions">
                        <button type="button" className="td-primary" onClick={() => run(current.routine!)}>
                          Rodar agora
                        </button>
                        <button type="button" className="td-secondary" onClick={() => setEditing(current.routine!)}>
                          Editar a rotina
                        </button>
                        <button type="button" className="td-ghost" onClick={() => postpone(current)}>
                          Depois
                        </button>
                      </div>
                    </>
                  )}

                  {current.session && !current.approval && (
                    <>
                      {glance && (glance.ultimas.length > 0 || glance.linhas.length > 0) ? (
                        <div className="td-open-talk">
                          {glance.ultimas.length > 0
                            ? glance.ultimas.slice(-3).map((m, i) => (
                                <p key={i} data-role={m.role}>
                                  <span className="td-eyebrow">{m.role === "voce" ? "você" : current.who}</span>
                                  {flat(m.text, 420)}
                                </p>
                              ))
                            : <pre className="mono">{glance.linhas.slice(-10).join("\n")}</pre>}
                        </div>
                      ) : (
                        <p className="td-open-text">{current.snippet}</p>
                      )}
                      <div className="td-open-actions">
                        <button type="button" className="td-primary" onClick={() => props.onOpenSession(current.session!.id)}>
                          {current.kind === "entrega" ? "Revisar a entrega" : current.kind === "erro" ? "Ver o terminal" : "Abrir a conversa"}
                        </button>
                        <button type="button" className="td-ghost" onClick={() => postpone(current)}>
                          Depois
                        </button>
                        <span className="grow" />
                        <span className="td-keys mono">J K navega · dois cliques abrem</span>
                      </div>
                      {current.session.status !== "exited" && (
                        <form
                          className="td-reply"
                          onSubmit={(event) => {
                            event.preventDefault();
                            void answer(current);
                          }}
                        >
                          <input value={reply} onChange={(e) => setReply(e.target.value)} aria-label={`Responder a ${current.who}`} placeholder={`Responder a ${current.who}…`} />
                          <button type="submit" aria-label="Enviar a resposta" disabled={!reply.trim()}>
                            <Icon d={ICON.up} size={14} />
                          </button>
                        </form>
                      )}
                    </>
                  )}
                </div>
              </>
            ) : (
              <div className="td-open-empty">
                <span className="td-eyebrow">tudo em dia</span>
                <p>Quando um agente pedir você, o pedido abre aqui com a resposta à mão.</p>
              </div>
            )}
          </section>
        </div>

        <span className="td-section-label">Panorama</span>

        <section className="td-projects" aria-label="Kanban de projetos">
          <div className="td-section-head">
            <button type="button" className="td-section-link" onClick={() => props.onOpenKanban()}>
              Projetos
              <Icon d={ICON.chevron} size={14} />
            </button>
            <span className="td-hint">arraste para mudar o estágio no Brain</span>
          </div>
          <div className="td-cols" style={{ gridTemplateColumns: `repeat(${stages.length}, minmax(170px, 1fr))` }}>
            {stages.map((stage) => {
              const list = projects.filter((p) => p.stage === stage.key).sort((a, b) => (b.updated || "").localeCompare(a.updated || ""));
              const key = stage.key || "none";
              return (
                <div key={key} className="td-col" data-col={key} data-over={drag.drag?.col === key ? "true" : undefined}>
                  <div className="td-col-head">
                    <span>{stage.label}</span>
                    <span className="td-count">{list.length}</span>
                  </div>
                  {list.slice(0, 6).map((p) => {
                    const here = sessionsIn(p);
                    const withAgent = here.map((s) => agentOf(s.agent ?? "")).filter(Boolean) as Agent[];
                    const open = p.tasks.pendente + p.tasks["em-andamento"] + p.tasks["em-teste"];
                    return (
                      <article
                        key={p.name}
                        className="td-card"
                        data-dragging={drag.drag?.id === p.name ? "true" : undefined}
                        data-live={here.length ? "true" : undefined}
                        onPointerDown={(event) => drag.start(event, p.name, p.name)}
                        onDragStart={(event) => event.preventDefault()}
                        onClick={() => !drag.consumeClick() && props.onOpenKanban(p.name)}
                      >
                        <span className="td-card-name">{p.name}</span>
                        <span className="td-card-meta">
                          {open} {open === 1 ? "ação" : "ações"}
                          {p.next[0] ? ` · ${p.next[0].replace(/\[\[([^\]|]+)\|?([^\]]*)\]\]/g, (_, a, b) => b || a).replace(/[*_`]/g, "").slice(0, 40)}` : ""}
                        </span>
                        <span className="td-card-row">
                          {p.area && <span className="td-tag">#{p.area.toLowerCase().replace(/\s+/g, "-")}</span>}
                          {withAgent.slice(0, 3).map((a) => (
                            <AgentAvatar key={a.id} agent={a} client={client} size={20} radius={6} />
                          ))}
                          {here.length > 0 && (
                            <span className="td-clis mono">
                              {here[0].kind}
                              {here.length > 1 ? ` +${here.length - 1}` : ""}
                            </span>
                          )}
                        </span>
                      </article>
                    );
                  })}
                  {list.length > 6 && (
                    <button type="button" className="td-more" onClick={() => props.onOpenKanban()}>
                      +{list.length - 6} no kanban
                    </button>
                  )}
                </div>
              );
            })}
          </div>
        </section>

        <div className="td-bottom">
          <section className="td-box td-graph" aria-label="Brain">
            <div className="td-box-head">
              <button type="button" className="td-section-link" onClick={() => props.onView("brain")}>
                Brain
                <Icon d={ICON.chevron} size={14} />
              </button>
              <span className="td-hint">
                {projects.length} projetos · {graph?.nodes.length ?? "…"} notas
              </span>
            </div>
            <ProjectGraph data={graph} satellites={3} className="td-graph-svg" onProject={(name) => props.onOpenNote(name)} onNote={(path) => props.onOpenNote(path.split("/").pop()!.replace(/\.md$/, ""))} />
            <button type="button" className="td-link" onClick={() => setFilter("brain")}>
              <Icon d={ICON.spark} size={13} />{" "}
              {suggestions.length ? `${plural(suggestions.length, "precedente sugerido", "precedentes sugeridos")} na Entrada` : "Nenhum precedente esperando você"}
            </button>
          </section>

          <section className="td-box" aria-label="Rotinas">
            <div className="td-box-head">
              <span className="td-box-title">Rotinas</span>
              <button type="button" className="td-link" onClick={() => setEditing("nova")}>
                + nova
              </button>
            </div>
            {(today?.slots ?? []).map(({ routine, slot, run: done }) => {
              const due = new Date(slot) <= now;
              const ok = !!done && ["rodou", "recuperada", "manual"].includes(done.status);
              return (
                <div key={routine.id} className="td-routine" data-done={ok ? "true" : undefined}>
                  <input type="checkbox" checked={ok} readOnly aria-label={ok ? "rodou" : "ainda não rodou"} />
                  <span className="mono td-routine-time">{clock(slot)}</span>
                  <button type="button" className="td-routine-name" onClick={() => setEditing(routine)} title={done?.detail || undefined}>
                    {routine.name}
                    {agentOf(routine.agent) && <span className="td-hint"> · {agentOf(routine.agent)!.name}</span>}
                    {done && !ok && <span className="td-routine-flag"> · {STATUS[done.status]?.label ?? done.status}</span>}
                  </button>
                  {done?.session && props.sessions.some((s) => s.id === done.session) ? (
                    <button type="button" className="td-link" onClick={() => props.onOpenSession(done.session)}>
                      abrir
                    </button>
                  ) : (
                    !ok && (
                      <button type="button" className="td-link" onClick={() => run(routine)}>
                        {due ? "rodar" : "agora"}
                      </button>
                    )
                  )}
                </div>
              );
            })}
            {routines
              .filter((r) => !(today?.slots ?? []).some((s) => s.routine.id === r.id))
              .slice(0, 4)
              .map((routine) => (
                <div key={routine.id} className="td-routine" data-later="true">
                  <input type="checkbox" checked={false} readOnly disabled aria-label="não é hoje" />
                  <span className="mono td-routine-time">{daysLabel(routine.days).slice(0, 3)}</span>
                  <button type="button" className="td-routine-name" onClick={() => setEditing(routine)}>
                    {routine.name}
                    <span className="td-hint"> · {routine.active ? nextLabel(routine.next) : "pausada"}</span>
                  </button>
                </div>
              ))}
            {!routines.length && <span className="td-hint">Nenhuma rotina. "+ nova" agenda um agente.</span>}
          </section>

          <section className="td-box" aria-label="Uso dos planos">
            <div className="td-box-head">
              <button type="button" className="td-section-link" onClick={props.onOpenAccounts}>
                Uso dos planos
                <Icon d={ICON.chevron} size={14} />
              </button>
            </div>
            {(["claude", "codex"] as const).flatMap((provider) =>
              props.accounts[provider].accounts.map((account) => {
                const limits = props.usage[provider][account.id];
                return (["five_hour", "seven_day"] as const).map((win) => (
                  <QuotaRow key={`${provider}-${account.id}-${win}`} provider={provider} label={win === "five_hour" ? "5h" : "7d"} name={props.accounts[provider].accounts.length > 1 ? account.name : ""} window={limits?.[win]} />
                ));
              }),
            )}
            {(spend.claude || spend.codex) && (
              <span className="td-hint td-spend">
                Hoje: {spend.claude ? `${money(spend.claude.custo)} se fosse pela API · ${tokens(spend.claude.tokens)} tokens do Claude` : ""}
                {spend.codex ? `${spend.claude ? " · " : ""}${tokens(spend.codex.tokens)} do Codex` : ""}
              </span>
            )}
          </section>

          <section className="td-box" aria-label="Conectores">
            <div className="td-box-head">
              <button type="button" className="td-section-link" onClick={() => props.onView("connectors")}>
                Conectores
                <Icon d={ICON.chevron} size={14} />
              </button>
            </div>
            {props.connectors.slice(0, 5).map((c) => (
              <div key={c.id} className="td-conn">
                <BrandIcon brand={brandFor(c.kind, [c.name, c.meta.servidor, c.meta.url, c.meta.comando])} size={22} />
                <span className="td-conn-name">{c.name}</span>
                <span className="td-conn-on">conectado</span>
              </div>
            ))}
            {props.connectors.length === 0 &&
              ["Slack", "ClickUp", "GitHub"].map((name) => (
                <div key={name} className="td-conn">
                  <BrandIcon brand={brandFor(name.toLowerCase())} size={22} />
                  <span className="td-conn-name">{name}</span>
                  <button type="button" className="td-link" onClick={() => props.onView("connectors")}>
                    conectar
                  </button>
                </div>
              ))}
          </section>
        </div>
      </div>

      {editing && (
        <Modal label={editing === "nova" ? "Nova rotina" : editing.name} className="td-modal-box" onClose={() => setEditing(null)}>
          <RoutineEditor
            key={editing === "nova" ? "nova" : editing.id}
            client={client}
            agents={props.agents}
            routine={editing === "nova" ? null : editing}
            onClose={() => setEditing(null)}
            onToast={props.onToast}
          />
        </Modal>
      )}
    </div>
  );
}

function QuotaRow({ provider, label, name, window }: { provider: "claude" | "codex"; label: string; name: string; window?: RateWindow }) {
  const used = window?.used_pct ?? null;
  const hot = used != null && used >= 80;
  const reset = window ? resetIn(window.resets_at) : "";
  return (
    <div className="td-quota" title={name ? `${provider} · ${name}` : provider}>
      <KindIcon kind={provider} />
      <span>{label}</span>
      <span className="td-bar">
        <span style={{ width: `${Math.min(100, used ?? 0)}%`, background: hot ? "var(--warn)" : provider === "claude" ? "var(--acc)" : "var(--wait)" }} />
      </span>
      <span className="mono td-quota-text" style={hot ? { color: "var(--warn)" } : undefined}>
        {used == null ? "—" : `${pct(used)}${reset ? ` · ${reset}` : ""}`}
      </span>
    </div>
  );
}
