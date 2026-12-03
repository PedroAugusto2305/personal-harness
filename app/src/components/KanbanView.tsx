import { useCallback, useEffect, useMemo, useState, type CSSProperties, type PointerEvent as ReactPointerEvent, type ReactNode } from "react";
import { useCardDrag } from "../lib/cardDrag";
import { ICON, Icon } from "../icons";
import type { CoreClient } from "../lib/core";
import { renderInline } from "../lib/obsidian";
import { openContextMenu, type MenuEntry } from "../lib/contextMenu";
import type {
  Agent,
  AutoItem,
  AutoQueueView,
  AutoSettings,
  BoardProject,
  BoardTask,
  ClickupTask,
  ConnectorAccount,
  GithubIssue,
  GithubPr,
  KanbanTask,
  Lote,
  LoteNovo,
  LoteTarefaEstado,
  Stage,
  TaskState,
} from "../types";
import { AgentAvatar } from "./AgentSprite";
import { AgentsBoard } from "./AgentsBoard";
import { KindIcon } from "./KindIcon";
import { ClickupColumn, LabelChip, labelHue, ProjectChip } from "./KanbanParts";
import { LOTE_MAX, LOTE_MIN, LoteDialog, LotePanel, loteActive, TASK_LABEL } from "./KanbanLote";
import { RunSettingsPanel, runSummary, saveRunSettings, useRunSettings } from "./KanbanRun";
import { KB } from "./kanbanIcons";
import { dayMonth, priorityLabel, TaskModal } from "./TaskModal";
import "./kanban.css";
import { Select } from "../ui/Select";
import { Modal } from "../ui/Modal";

export interface KanbanRequest {
  id: number;
  project?: string;
  /** v0.9.8: abrir direto no painel de agentes. */
  agents?: boolean;
  /** v0.9.9: abrir nas tarefas (de todos os projetos, sem `project`). */
  tasks?: boolean;
}

interface Props {
  client: CoreClient | null;
  tick: number;
  request: KanbanRequest | null;
  onOpenNote: (title: string) => void;
  onOpenProject: (project: BoardProject) => void;
  /** v1.1: com `settings`, o agente, o modelo e o lugar escolhidos no cartão aberto. */
  onRunTask: (project: BoardProject, task: KanbanTask, settings?: AutoSettings) => void;
  /** v0.9.6: issues e PRs do GitHub do projeto, na coluna GitHub das tarefas. */
  onRunIssue: (project: BoardProject, issue: GithubIssue) => void;
  onOpenUrl: (url: string) => void;
  onError: (message: string) => void;
  /** v0.9.8: painel de agentes e o ClickUp do projeto. */
  onOpenSession: (id: string) => void;
  clickupAccounts: ConnectorAccount[];
  /** v0.9.9: a coluna Auto e os terminais. */
  auto: AutoQueueView | null;
  onAuto: (view: AutoQueueView) => void;
  /** v1.9.0: os lotes da coluna Auto. */
  lotes: Lote[] | null;
  onLotes: (lotes: Lote[]) => void;
  agents: Agent[];
  onTerminals: () => void;
}

const STAGES: { key: Stage; label: string; color: string }[] = [
  { key: "", label: "Sem estágio", color: "var(--line2)" },
  { key: "ideia", label: "Ideia", color: "var(--fnt)" },
  { key: "planejando", label: "Planejando", color: "var(--wait)" },
  { key: "construindo", label: "Construindo", color: "var(--run)" },
  { key: "em-producao", label: "Em produção", color: "var(--acc)" },
  { key: "pausado", label: "Pausado", color: "var(--line2)" },
];

/** v1.9.0: as colunas das tarefas no protótipo aprovado, cada uma com o ícone e a cor dela. */
const COLS: Record<TaskState | "auto", { label: string; icon: string; color: string }> = {
  pendente: { label: "Pendente", icon: KB.hourglass, color: "var(--fnt)" },
  auto: { label: "Auto", icon: KB.lightning, color: "var(--acc)" },
  "em-andamento": { label: "Em andamento", icon: KB.notch, color: "var(--run)" },
  "em-teste": { label: "Em teste", icon: KB.eye, color: "var(--ok)" },
  concluida: { label: "Concluído", icon: KB.done, color: "var(--wait)" },
};

/** Cor dos segmentos das subtarefas feitas, pela coluna do cartão. */
const SEG: Record<TaskState, string> = {
  pendente: "var(--acc)",
  "em-andamento": "var(--run)",
  "em-teste": "var(--ok)",
  concluida: "color-mix(in srgb, var(--fnt) 60%, var(--line))",
};

const DONE_SHOWN = 15;
const ALL = "__todos__";
/** Quantos projetos aparecem como pílula; o resto fica em "Outros projetos". */
const PILLS = 6;
const message = (cause: unknown) => (cause instanceof Error ? cause.message : String(cause));
const plain = (text: string) => text.replace(/\[\[([^\]|]+)\|?([^\]]*)\]\]/g, (_, a, b) => b || a).replace(/[*_`]/g, "");
const hueOf = (name: string) => ({ "--hue": labelHue(name) }) as CSSProperties;

/** "12 min", "2 h 10": quanto tempo desde `ts` (segundos). */
const since = (ts: number) => {
  const min = Math.max(1, Math.round((Date.now() / 1000 - ts) / 60));
  if (min < 60) return `${min} min`;
  const h = Math.floor(min / 60);
  return min % 60 ? `${h} h ${min % 60}` : `${h} h`;
};

/** "hoje", "ontem" ou dd/mm de uma data AAAA-MM-DD. */
const dayLabel = (iso: string) => {
  if (!iso) return "";
  const d = new Date();
  const day = (offset: number) => {
    const x = new Date(d.getFullYear(), d.getMonth(), d.getDate() - offset);
    return `${x.getFullYear()}-${String(x.getMonth() + 1).padStart(2, "0")}-${String(x.getDate()).padStart(2, "0")}`;
  };
  if (iso === day(0)) return "hoje";
  if (iso === day(1)) return "ontem";
  return dayMonth(iso);
};

/** O menu de um botão "…": o mesmo do clique direito, aberto embaixo do botão. */
function menuFrom(button: HTMLElement, entries: () => MenuEntry[]) {
  const box = button.getBoundingClientRect();
  openContextMenu(new MouseEvent("contextmenu", { clientX: box.left, clientY: box.bottom + 4 }), entries);
}

// --- pedaços ----------------------------------------------------------------------------

function Column(props: {
  colKey: string;
  over: boolean;
  label: string;
  color: string;
  icon?: string;
  count: number;
  highlight?: boolean;
  head?: ReactNode;
  /** Linha logo abaixo do cabeçalho. */
  sub?: ReactNode;
  empty?: ReactNode;
  /** Mostra os filhos mesmo com contagem zero (avisos do Auto). */
  always?: boolean;
  children?: ReactNode;
  footer?: ReactNode;
  onCollapse?: () => void;
}) {
  const hasCards = props.count > 0 || !!props.always;
  return (
    <section
      className="kb2-col"
      data-col={props.colKey}
      data-over={props.over ? "true" : undefined}
      data-highlight={props.highlight ? "true" : undefined}
      aria-label={props.label}
      style={{ "--col": props.color } as CSSProperties}
    >
      <header className="kb2-col-head">
        {props.icon ? (
          <span className="kb2-col-icon">
            <Icon d={props.icon} size={17} />
          </span>
        ) : (
          <span className="kb2-col-bar" />
        )}
        <span className="kb2-col-title">{props.label}</span>
        <span className="kb2-col-count mono">{props.count}</span>
        <span className="grow" />
        {props.head}
        {props.onCollapse && (
          <button type="button" className="kb2-icon" onClick={props.onCollapse} aria-label={`Recolher ${props.label}`} title="Recolher">
            <Icon d={ICON.collapse} size={14} />
          </button>
        )}
      </header>
      {props.sub}
      <div className="kb2-cards">{hasCards ? props.children : props.empty}</div>
      {props.footer}
    </section>
  );
}

function CollapsedColumn({ label, color, icon, count, colKey, over, onOpen }: { label: string; color: string; icon?: string; count: number; colKey: string; over: boolean; onOpen: () => void }) {
  return (
    <button
      type="button"
      className="kb2-col-collapsed"
      data-col={colKey}
      data-over={over ? "true" : undefined}
      style={{ "--col": color } as CSSProperties}
      onClick={onOpen}
      aria-label={`${label}: ${count}. Abrir`}
      title={`Abrir ${label}`}
    >
      {icon ? (
        <span className="kb2-col-icon">
          <Icon d={icon} size={16} />
        </span>
      ) : (
        <span className="kb2-col-bar horizontal" />
      )}
      <span className="kb2-vertical">{label}</span>
      <span className="kb2-col-count mono">{count}</span>
    </button>
  );
}

function EmptyState({ icon, text }: { icon: string; text: string }) {
  return (
    <div className="kb2-empty">
      <Icon d={icon} size={22} />
      <span>{text}</span>
    </div>
  );
}

/** O projeto no alto do cartão: ponto na cor estável do projeto e o nome. */
function ProjectDot({ name }: { name: string }) {
  return (
    <span className="kb2-proj" style={hueOf(name)} title={name}>
      <span className="kb2-dot" />
      <span className="kb2-proj-name">{name}</span>
    </span>
  );
}

/** As subtarefas em segmentos (como no protótipo); muitas viram uma barra contínua. */
function Segments({ done, total }: { done: number; total: number }) {
  if (total > 12) {
    return (
      <span className="kb2-segs" data-bar="true">
        <span style={{ width: `${(100 * done) / Math.max(1, total)}%` }} />
      </span>
    );
  }
  return (
    <span className="kb2-segs">
      {Array.from({ length: total }, (_, i) => (
        <span key={i} data-on={i < done ? "true" : undefined} />
      ))}
    </span>
  );
}

/** Quem está na tarefa: o busto do agente, a CLI ou "sem agente". */
function Who({ run, agents, client }: { run: AutoItem | null; agents: Agent[]; client: CoreClient | null }) {
  const agent = run?.agente ? (agents.find((a) => a.id === run.agente) ?? null) : null;
  if (run && run.status !== "cancelado") {
    if (agent) {
      return (
        <span className="kb2-who">
          <AgentAvatar agent={agent} client={client} size={26} radius={8} />
          <span className="kb2-who-name">{agent.name}</span>
        </span>
      );
    }
    return (
      <span className="kb2-who">
        <span className="kb2-who-cli" data-cli={run.cli}>
          <KindIcon kind={run.cli} size={14} />
        </span>
        <span className="kb2-who-name">{run.agente || (run.cli === "codex" ? "Codex" : "Claude Code")}</span>
      </span>
    );
  }
  return (
    <span className="kb2-who" data-none="true">
      <span className="kb2-who-empty" />
      <span className="kb2-who-name">sem agente</span>
    </span>
  );
}

const LIVE_TEXT: Record<AutoItem["status"], string> = {
  fila: "na fila do Auto",
  rodando: "rodando sozinha",
  feito: "terminou: pronta para revisar",
  erro: "não rodou",
  cancelado: "saiu da fila",
};

/** A linha do que o agente está fazendo (o estado do Auto); com terminal, abre o terminal. */
function LiveLine({ run, onOpenSession }: { run: AutoItem; onOpenSession: (id: string) => void }) {
  const text = `${LIVE_TEXT[run.status]}${run.status === "rodando" && run.onde === "worktree" ? " numa worktree" : ""}${run.status === "erro" && run.erro ? `: ${run.erro}` : ""}`;
  const body = (
    <>
      <span className="kb2-live-dot" />
      <span className="kb2-live-text">{text}</span>
    </>
  );
  return run.sessao ? (
    <button type="button" className="kb2-live" data-status={run.status} onClick={() => onOpenSession(run.sessao)} title="Ver o terminal">
      {body}
    </button>
  ) : (
    <div className="kb2-live" data-status={run.status} title={run.erro || undefined}>
      {body}
    </div>
  );
}

/** v1.9.0: a tarefa de um lote mostra o estado dela no lote (na fila, rodando, integrada, com conflito…). */
const LOTE_LIVE: Record<LoteTarefaEstado, AutoItem["status"]> = {
  "na-fila": "fila",
  rodando: "rodando",
  pronta: "rodando",
  integrando: "rodando",
  integrada: "feito",
  conflito: "erro",
  falhou: "erro",
  "sem-mudanca": "fila",
  cancelada: "fila",
};

function LoteLine({ run, estado, onOpenSession }: { run: AutoItem; estado: LoteTarefaEstado; onOpenSession: (id: string) => void }) {
  const body = (
    <>
      <span className="kb2-live-dot" />
      <span className="kb2-live-text">lote · {TASK_LABEL[estado]}</span>
    </>
  );
  return run.sessao ? (
    <button type="button" className="kb2-live" data-status={LOTE_LIVE[estado]} onClick={() => onOpenSession(run.sessao)} title={run.erro || "Ver o terminal"}>
      {body}
    </button>
  ) : (
    <div className="kb2-live" data-status={LOTE_LIVE[estado]} title={run.erro || undefined}>
      {body}
    </div>
  );
}

/** Colunas para onde o menu de contexto do cartão move (a Auto vai pelo "Rodar sozinha"). */
const MOVE_TO: [TaskState, string][] = [
  ["pendente", "Pendente"],
  ["em-andamento", "Em andamento"],
  ["em-teste", "Em teste"],
  ["concluida", "Concluído"],
];

function TaskCard(props: {
  task: BoardTask;
  run: AutoItem | null;
  agents: Agent[];
  client: CoreClient | null;
  dragging: boolean;
  canRun: boolean;
  onPointerDown: (event: ReactPointerEvent<HTMLElement>) => void;
  /** Devolve true quando o clique só encerrou um arrasto. */
  onClick: () => boolean;
  /** v1.1: abre o cartão inteiro (modal). */
  onOpen: () => void;
  onAuto: () => void;
  onRun: () => void;
  onNote: () => void;
  onOpenSession: (id: string) => void;
  onLabels: (labels: string[]) => Promise<void>;
  onAddSubtask: (text: string) => Promise<void>;
  onToggleSubtask: (index: number, done: boolean) => Promise<void>;
  onLabelClick: (label: string) => void;
  /** v1.1.4: pede para excluir (a tela confirma antes). */
  onDelete: () => void;
  /** v1.8.0: menu de contexto, mover para outra coluna. */
  onMove: (state: TaskState) => void;
  /** v1.9.0: a tarefa no lote (estado) e a escolha dos cartões do lote. */
  lote: LoteTarefaEstado | null;
  pick: { on: boolean; checked: boolean; disabled: string } | null;
  onPick: () => void;
}) {
  const { task, run, pick } = props;
  const running = run?.status === "rodando";
  const [open, setOpen] = useState(false);
  const [editingLabels, setEditingLabels] = useState<string | null>(null);
  const [subtask, setSubtask] = useState("");
  const labels = task.rotulos ?? [];
  const text = task.texto ?? task.text;
  const done = task.state === "concluida";
  // A linha do agente: o que está na fila, rodando ou deu erro. O que já terminou e foi para Em teste
  // ou Concluído não precisa dela (o terminal continua no menu e no cartão aberto).
  const live = run && (run.status === "fila" || run.status === "rodando" || run.status === "erro" || (run.status === "feito" && task.state !== "em-teste" && !done)) ? run : null;
  const time = running && run.inicio ? since(run.inicio) : done ? dayLabel(task.done_on) : "";

  const saveLabels = async () => {
    if (editingLabels === null) return;
    const next = editingLabels
      .split(/[,\s]+/)
      .map((l) => l.replace(/^#/, "").trim().toLowerCase())
      .filter(Boolean);
    setEditingLabels(null);
    await props.onLabels([...new Set(next)]);
  };

  // O mesmo menu no clique direito e no "…" do cartão.
  const menu = (): MenuEntry[] => [
    { label: "Abrir o cartão", hint: "⏎", run: props.onOpen },
    !done && { label: "Executar agora", disabled: !props.canRun, run: props.onRun },
    !done && { label: "Rodar sozinha (Auto)…", disabled: !props.canRun, run: props.onAuto },
    run?.sessao && { label: "Ver o terminal", run: () => props.onOpenSession(run.sessao) },
    "-",
    { label: "Rótulos…", run: () => setEditingLabels(labels.join(" ")) },
    { label: open ? "Esconder as subtarefas" : task.subtasks_total ? "Ver as subtarefas" : "Adicionar subtarefa", run: () => setOpen((v) => !v) },
    "-",
    ...MOVE_TO.filter(([state]) => state !== task.state).map(([state, label]): MenuEntry => ({ label: `Mover para ${label}`, disabled: running, run: () => props.onMove(state) })),
    "-",
    { label: "Abrir a nota do projeto", run: props.onNote },
    "-",
    { label: "Excluir…", hint: "⌫", danger: true, disabled: running, run: props.onDelete },
  ];

  return (
    <article
      className="kb2-card"
      data-state={task.state}
      data-done={done ? "true" : undefined}
      data-cancelled={task.cancelled ? "true" : undefined}
      data-dragging={props.dragging ? "true" : undefined}
      data-open={open ? "true" : undefined}
      data-ask={live?.status === "erro" ? "true" : undefined}
      data-picking={pick?.on ? "true" : undefined}
      data-picked={pick?.checked ? "true" : undefined}
      data-unpickable={pick?.on && pick.disabled && !pick.checked ? "true" : undefined}
      style={{ "--seg": SEG[task.state] } as CSSProperties}
      onPointerDown={pick?.on ? undefined : props.onPointerDown}
      onDragStart={(event) => event.preventDefault()}
      onClick={(event) => {
        if (!pick?.on && props.onClick()) return; // o clique só encerrou um arrasto
        // Botões, links, rótulos, caixas e campos do próprio cartão fazem a coisa deles.
        if ((event.target as HTMLElement).closest("button, a, input, textarea, select, label, form")) return;
        // v1.9.0: escolhendo o lote, o clique marca o cartão.
        if (pick?.on) {
          if (!pick.disabled || pick.checked) props.onPick();
          return;
        }
        props.onOpen();
      }}
      onContextMenu={(event) => openContextMenu(event, menu)}
      onKeyDown={(event) => {
        if (event.target !== event.currentTarget) return;
        if (event.key === "Enter") props.onOpen();
        else if ((event.key === "Backspace" || event.key === "Delete") && !running && !event.metaKey && !event.ctrlKey && !event.altKey) {
          event.preventDefault();
          props.onDelete();
        }
      }}
      tabIndex={0}
      aria-label={`${plain(text)}. Enter abre o cartão, ⌫ exclui`}
    >
      <div className="kb2-card-top">
        {pick?.on && (
          <input
            type="checkbox"
            className="kb2-pick"
            checked={pick.checked}
            disabled={!!pick.disabled && !pick.checked}
            onChange={props.onPick}
            title={pick.disabled && !pick.checked ? pick.disabled : "Entra no lote"}
            aria-label="Entra no lote"
          />
        )}
        <ProjectDot name={task.projeto} />
        <span className="grow" />
        {task.prioridade && (
          <span className="kb2-prio" data-prio={task.prioridade} title={`Prioridade ${priorityLabel(task.prioridade).toLowerCase()}`}>
            <Icon d={KB.flag} size={13} />
            {priorityLabel(task.prioridade).toLowerCase()}
          </span>
        )}
        <span className="kb2-num mono" title={`id ${task.id}`}>
          #{task.n}
        </span>
        <span className="kb2-tools">
          {!done && (
            <>
              <button type="button" className="kb2-icon" onClick={props.onAuto} disabled={!props.canRun} title={props.canRun ? "Rodar sozinha (coluna Auto)" : "O projeto não tem diretorio: na nota"} aria-label="Rodar sozinha">
                <Icon d={ICON.bolt} size={14} />
              </button>
              <button type="button" className="kb2-icon" onClick={props.onRun} disabled={!props.canRun} title={props.canRun ? "Executar agora com o Claude (o pedido vai para a barra)" : "O projeto não tem diretorio: na nota"} aria-label="Executar agora">
                <Icon d={ICON.play} size={13} />
              </button>
            </>
          )}
          <button type="button" className="kb2-icon" onClick={(event) => menuFrom(event.currentTarget, menu)} title="Mais: rótulos, subtarefas, mover, nota, excluir" aria-label="Mais ações">
            <Icon d={ICON.more} size={15} />
          </button>
        </span>
      </div>
      <div className="kb2-title" dangerouslySetInnerHTML={{ __html: renderInline(text) }} />
      {!!(task.entrega || task.descricao || task.anexos || task.comentarios) && (
        <div className="kb2-meta mono">
          {task.entrega && (
            <span className="kb2-due" data-late={!done && task.entrega < new Date().toISOString().slice(0, 10) ? "true" : undefined} title={`Entrega ${task.entrega.split("-").reverse().join("/")}`}>
              <Icon d={ICON.calendar} size={12} />
              {dayMonth(task.entrega)}
            </span>
          )}
          {task.descricao && (
            <span className="kb2-meta-icon" title="Tem descrição">
              <Icon d={ICON.lines} size={12} />
            </span>
          )}
          {!!task.anexos && (
            <span className="kb2-meta-icon" title={`${task.anexos} anexo(s)`}>
              <Icon d={ICON.clip} size={12} />
              {task.anexos}
            </span>
          )}
          {!!task.comentarios && (
            <span className="kb2-meta-icon" title={`${task.comentarios} comentário(s)`}>
              <Icon d={ICON.chat} size={12} />
              {task.comentarios}
            </span>
          )}
        </div>
      )}
      {labels.length > 0 && editingLabels === null && (
        <div className="kb2-tags">
          {labels.map((label) => (
            <LabelChip key={label} label={label} onClick={() => props.onLabelClick(label)} />
          ))}
        </div>
      )}
      {editingLabels !== null && (
        <form
          className="kb2-inline"
          onSubmit={(event) => {
            event.preventDefault();
            void saveLabels();
          }}
        >
          <input
            autoFocus
            value={editingLabels}
            onChange={(event) => setEditingLabels(event.target.value)}
            onKeyDown={(event) => event.key === "Escape" && setEditingLabels(null)}
            onBlur={() => void saveLabels()}
            placeholder="rótulos separados por espaço (ex.: bug front)"
            aria-label="Rótulos"
          />
        </form>
      )}
      {run?.lote && props.lote ? (
        <LoteLine run={run} estado={props.lote} onOpenSession={props.onOpenSession} />
      ) : (
        live && <LiveLine run={live} onOpenSession={props.onOpenSession} />
      )}
      {task.subtasks_total > 0 && (
        <button type="button" className="kb2-progress" onClick={() => setOpen((v) => !v)} aria-expanded={open} title={open ? "Esconder as subtarefas" : "Ver as subtarefas"}>
          <Segments done={task.subtasks_done} total={task.subtasks_total} />
          <span className="kb2-progress-count mono">
            {task.subtasks_done}/{task.subtasks_total}
          </span>
        </button>
      )}
      {open && (
        <ul className="kb2-subtasks">
          {(task.subtarefas ?? []).map((item) => (
            <li key={item.indice}>
              <label>
                <input type="checkbox" checked={item.feita} onChange={(event) => void props.onToggleSubtask(item.indice, event.target.checked)} />
                <span dangerouslySetInnerHTML={{ __html: renderInline(item.texto) }} />
              </label>
            </li>
          ))}
          <li>
            <form
              className="kb2-inline"
              onSubmit={(event) => {
                event.preventDefault();
                const value = subtask.trim();
                if (!value) return;
                setSubtask("");
                void props.onAddSubtask(value);
              }}
            >
              <input autoFocus={task.subtasks_total === 0} value={subtask} onChange={(event) => setSubtask(event.target.value)} placeholder="+ subtarefa" aria-label="Nova subtarefa" />
            </form>
          </li>
        </ul>
      )}
      <div className="kb2-card-foot">
        <Who run={run} agents={props.agents} client={props.client} />
        <span className="grow" />
        {task.state === "em-teste" && (
          <button type="button" className="kb2-review" onClick={props.onOpen} title="Abrir o cartão para revisar">
            Revisar
          </button>
        )}
        {time && <span className="kb2-time mono">{time}</span>}
      </div>
    </article>
  );
}

/** O cartão na fila do Auto: quem vai rodar, com o que, e tirar da fila. */
function QueuedCard(props: {
  task: BoardTask;
  item: AutoItem;
  agents: Agent[];
  client: CoreClient | null;
  onOpen: () => void;
  onCancel: () => void;
  onOpenSession: (id: string) => void;
}) {
  const { task, item } = props;
  const menu = (): MenuEntry[] => [
    { label: "Abrir o cartão", hint: "⏎", run: props.onOpen },
    item.sessao && { label: "Ver o terminal", run: () => props.onOpenSession(item.sessao) },
    "-",
    { label: "Tirar da fila", run: props.onCancel },
  ];
  const summary = runSummary(item as AutoSettings, props.agents);
  return (
    <article
      className="kb2-card kb2-queued"
      data-state="auto"
      style={{ "--seg": "var(--acc)" } as CSSProperties}
      tabIndex={0}
      onClick={(event) => !(event.target as HTMLElement).closest("button, a") && props.onOpen()}
      onKeyDown={(event) => event.key === "Enter" && event.target === event.currentTarget && props.onOpen()}
      onContextMenu={(event) => openContextMenu(event, menu)}
      aria-label={`${plain(task.texto ?? task.text)}. Na fila do Auto. Enter abre o cartão`}
    >
      <div className="kb2-card-top">
        <ProjectDot name={task.projeto} />
        <span className="grow" />
        {task.prioridade && (
          <span className="kb2-prio" data-prio={task.prioridade} title={`Prioridade ${priorityLabel(task.prioridade).toLowerCase()}`}>
            <Icon d={KB.flag} size={13} />
            {priorityLabel(task.prioridade).toLowerCase()}
          </span>
        )}
        <span className="kb2-num mono" title={`id ${task.id}`}>
          #{task.n}
        </span>
      </div>
      <div className="kb2-title" dangerouslySetInnerHTML={{ __html: renderInline(task.texto ?? task.text) }} />
      <div className="kb2-live" data-status="fila" title={summary}>
        <span className="kb2-live-dot" />
        <span className="kb2-live-text">na fila · {summary}</span>
      </div>
      {task.subtasks_total > 0 && (
        <div className="kb2-progress" aria-label={`${task.subtasks_done} de ${task.subtasks_total} subtarefas`}>
          <Segments done={task.subtasks_done} total={task.subtasks_total} />
          <span className="kb2-progress-count mono">
            {task.subtasks_done}/{task.subtasks_total}
          </span>
        </div>
      )}
      <div className="kb2-card-foot">
        <Who run={item} agents={props.agents} client={props.client} />
        <span className="grow" />
        <button type="button" className="kb2-icon" title="Tirar da fila" aria-label="Tirar da fila" onClick={props.onCancel}>
          <Icon d={ICON.close} size={13} />
        </button>
      </div>
    </article>
  );
}

const listPt = (items: string[]) => (items.length <= 1 ? items.join("") : `${items.slice(0, -1).join(", ")} e ${items[items.length - 1]}`);

/** v1.1.4: a confirmação de excluir, com o que vai junto (nada disso volta). */
function DeleteDialog(props: { task: BoardTask; busy: boolean; onCancel: () => void; onConfirm: () => void }) {
  const { task } = props;
  const cancel = props.onCancel;
  // Esc fecha só a confirmação: na captura, antes do Esc do cartão aberto (que desiste com defaultPrevented).
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.key !== "Escape") return;
      event.preventDefault();
      event.stopPropagation();
      cancel();
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, [cancel]);
  const subs = task.subtasks_total;
  const comments = task.comentarios ?? 0;
  const files = task.anexos ?? 0;
  const inNote = [task.descricao ? "a descrição" : "", subs ? `o checklist (${subs} ${subs === 1 ? "item" : "itens"})` : ""].filter(Boolean);
  const inCore = [
    "a atividade",
    comments ? (comments === 1 ? "o comentário" : `os ${comments} comentários`) : "",
    files ? (files === 1 ? "o anexo" : `os ${files} anexos`) : "",
  ].filter(Boolean);
  const core = listPt(inCore);
  return (
    <Modal label="Excluir a tarefa" role="alertdialog" className="kb2-modal kb2-modal-danger" dismissable={!props.busy} escape={false} onClose={() => !props.busy && cancel()}>
      <form
        className="kb2-modal-form"
        onSubmit={(event) => {
          event.preventDefault();
          if (!props.busy) props.onConfirm();
        }}
      >
        <div className="kb2-modal-title">
          <Icon d={ICON.trash} size={16} />
          Excluir a tarefa?
        </div>
        <div className="kb2-modal-task">
          <ProjectChip name={task.projeto} />
          <span className="mono kb2-num">#{task.n}</span>
          <span className="kb2-modal-task-text">{plain(task.texto ?? task.text)}</span>
        </div>
        <p className="kb2-modal-sub">
          Ela sai das Próximas ações da nota <b>{task.projeto}</b> no Brain{inNote.length ? `, junto com ${listPt(inNote)}` : ""}.{" "}
          {core.charAt(0).toUpperCase() + core.slice(1)} {inCore.length > 1 ? "somem" : "some"} da MÊTIS{files ? " (os arquivos guardados por ela também)" : ""}.{" "}
          <b>Não dá para desfazer.</b>
        </p>
        <div className="kb2-modal-actions">
          <button type="button" className="kb2-btn" onClick={cancel} disabled={props.busy}>
            Cancelar
          </button>
          <button type="submit" className="kb2-btn danger" autoFocus disabled={props.busy}>
            <Icon d={ICON.trash} size={13} /> {props.busy ? "Excluindo…" : "Excluir"}
          </button>
        </div>
      </form>
    </Modal>
  );
}

function AutoDialog(props: {
  task: BoardTask;
  agents: Agent[];
  client: CoreClient | null;
  onCancel: () => void;
  onQueue: (settings: AutoSettings) => void;
}) {
  const run = useRunSettings(props.agents);
  const [open, setOpen] = useState(true);
  return (
    <Modal label="Rodar sozinha" className="kb2-modal" escape={false} onClose={props.onCancel}>
      <form
        className="kb2-modal-form"
        onSubmit={(event) => {
          event.preventDefault();
          saveRunSettings(run.settings);
          props.onQueue(run.settings);
        }}
        onKeyDown={(event) => event.key === "Escape" && props.onCancel()}
      >
        <div className="kb2-modal-title">
          <Icon d={KB.lightning} size={16} />
          Rodar sozinha
        </div>
        <p className="kb2-modal-sub">Escolha como esta tarefa roda. O jeito escolhido fica guardado para as próximas.</p>
        <div className="kb2-modal-task">
          <ProjectChip name={props.task.projeto} />
          <span className="mono kb2-num">#{props.task.n}</span>
          <span className="kb2-modal-task-text">{plain(props.task.texto ?? props.task.text)}</span>
        </div>
        <div className="kb2-modal-box">
          <button type="button" className="kb2-modal-toggle" aria-expanded={open} onClick={() => setOpen((v) => !v)}>
            <Icon d={open ? ICON.caretDown : ICON.chevron} size={12} /> Agente e lugar
          </button>
          {open && <RunSettingsPanel settings={run.settings} onChange={run.setSettings} agents={props.agents} client={props.client} />}
        </div>
        <div className="kb2-modal-actions">
          <button type="button" className="kb2-btn" onClick={props.onCancel}>
            Cancelar
          </button>
          <button type="submit" className="kb2-btn primary" autoFocus>
            Pôr na fila
          </button>
        </div>
      </form>
    </Modal>
  );
}

// --- a tela -----------------------------------------------------------------------------

export function KanbanView(props: Props) {
  const { client, tick, request, onOpenNote, onOpenProject, onRunTask, onRunIssue, onOpenUrl, onError, onOpenSession, clickupAccounts, auto, onAuto, lotes, onLotes, agents } =
    props;
  const [projects, setProjects] = useState<BoardProject[]>([]);
  const [tasks, setTasks] = useState<BoardTask[]>([]);
  const [mode, setMode] = useState<"projects" | "tasks" | "agents">("tasks");
  const [current, setCurrent] = useState<string>(ALL);
  const [query, setQuery] = useState("");
  const [searching, setSearching] = useState(false);
  const [labelFilter, setLabelFilter] = useState<string[]>([]);
  // v1.9.0: as cinco colunas abertas, como no protótipo (o Concluído mostra as 15 mais novas).
  const [collapsed, setCollapsed] = useState<Record<string, boolean>>({});
  const [allDone, setAllDone] = useState(false);
  const [composer, setComposer] = useState<{ text: string; project: string } | null>(null);
  const [dialog, setDialog] = useState<BoardTask | null>(null);
  /** v1.1: o cartão aberto (projeto e id; o id muda quando o título muda). */
  const [opened, setOpened] = useState<{ projeto: string; id: string } | null>(null);
  /** v1.1.4: a tarefa esperando a confirmação de excluir. */
  const [deleting, setDeleting] = useState<BoardTask | null>(null);
  const [deleteBusy, setDeleteBusy] = useState(false);
  const [loaded, setLoaded] = useState(false);
  const [reload, setReload] = useState(0);
  const [github, setGithub] = useState<{ issues: GithubIssue[]; prs: GithubPr[] } | null>(null);
  /** v1.9.0: escolhendo os cartões do lote (chaves projeto::id, na ordem da escolha). */
  const [picking, setPicking] = useState(false);
  const [picked, setPicked] = useState<string[]>([]);
  const [loteDialog, setLoteDialog] = useState(false);
  const [loteBusy, setLoteBusy] = useState(false);

  const project = current === ALL ? null : (projects.find((p) => p.name === current) ?? null);
  const projectOf = (name: string) => projects.find((p) => p.name === name) ?? null;

  useEffect(() => {
    if (!client) return;
    let alive = true;
    Promise.all([client.boardProjects(), client.allTasks()])
      .then(([list, all]) => {
        if (!alive) return;
        setProjects(list);
        setTasks(all);
        setLoaded(true);
      })
      .catch((cause) => onError(message(cause)));
    return () => {
      alive = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [client, tick, reload]);

  useEffect(() => {
    if (!client || auto) return;
    void client.autoQueue().then(onAuto).catch(() => undefined);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [client]);

  useEffect(() => {
    if (!client || lotes) return;
    void client
      .lotes()
      .then((view) => onLotes(view.lotes))
      .catch(() => undefined);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [client]);

  useEffect(() => {
    setGithub(null);
    if (!client || mode !== "tasks" || !project?.directory) return;
    let alive = true;
    client
      .githubItems(project.directory)
      .then((items) => alive && setGithub(items.issues.length || items.prs.length ? items : null))
      .catch(() => undefined);
    return () => {
      alive = false;
    };
  }, [client, mode, project?.directory, tick]);

  useEffect(() => {
    if (!request) return;
    if (request.agents) setMode("agents");
    else if (request.project) {
      setCurrent(request.project);
      setMode("tasks");
    } else if (request.tasks) {
      setCurrent(ALL);
      setMode("tasks");
    } else setMode("projects");
  }, [request?.id]); // eslint-disable-line react-hooks/exhaustive-deps

  const refresh = () => setReload((n) => n + 1);

  const cardDrag = useCardDrag((col, id) => {
    if (mode === "projects") {
      void moveProject(id, (col === "none" ? "" : col) as Stage);
      return;
    }
    const task = tasks.find((t) => `${t.projeto}::${t.id}` === id);
    if (!task) return;
    if (col === "auto") {
      if (projectOf(task.projeto)?.directory) setDialog(task);
      else onError(`${task.projeto} não tem diretorio: na nota; a coluna Auto precisa da pasta do código.`);
    } else if (["pendente", "em-andamento", "em-teste", "concluida"].includes(col)) void moveTask(task, col as TaskState);
  });

  const moveProject = async (name: string, stage: Stage) => {
    const before = projects;
    if (before.find((p) => p.name === name)?.stage === stage || !client) return;
    setProjects((all) => all.map((p) => (p.name === name ? { ...p, stage } : p)));
    try {
      const saved = await client.setStage(name, stage);
      setProjects((all) => all.map((p) => (p.name === name ? saved : p)));
    } catch (cause) {
      setProjects(before);
      onError(message(cause));
    }
  };

  const moveTask = async (task: BoardTask, state: TaskState) => {
    if (!client || task.state === state) return;
    const before = tasks;
    setTasks((all) => all.map((t) => (t.projeto === task.projeto && t.id === task.id ? { ...t, state } : t)));
    try {
      await client.moveTask(task.projeto, task.id, state);
      setTasks(await client.allTasks());
    } catch (cause) {
      setTasks(before);
      onError(message(cause));
    }
  };

  const change = async (run: () => Promise<unknown>) => {
    if (!client) return;
    try {
      await run();
      setTasks(await client.allTasks());
    } catch (cause) {
      onError(message(cause));
    }
  };

  const queue = async (task: BoardTask, settings: AutoSettings) => {
    if (!client) return;
    setDialog(null);
    try {
      await client.autoEnqueue(task.projeto, task.id, settings);
      onAuto(await client.autoQueue());
    } catch (cause) {
      onError(message(cause));
    }
  };

  const closeDelete = useCallback(() => setDeleting(null), []);

  const stopPicking = () => {
    setPicking(false);
    setPicked([]);
    setLoteDialog(false);
  };

  const startLote = async (body: LoteNovo) => {
    if (!client || loteBusy) return;
    setLoteBusy(true);
    try {
      await client.loteCreate(body);
      stopPicking();
      const [view, queue] = await Promise.all([client.lotes(), client.autoQueue()]);
      onLotes(view.lotes);
      onAuto(queue);
    } catch (cause) {
      onError(message(cause));
    } finally {
      setLoteBusy(false);
    }
  };

  const loteAction = async (lote: Lote, acao: "retomar" | "levar" | "encerrar") => {
    if (!client) return;
    try {
      await client.loteAction(lote.id, acao);
      onLotes((await client.lotes()).lotes);
    } catch (cause) {
      onError(message(cause));
    }
  };

  const removeTask = async (task: BoardTask) => {
    if (!client || deleteBusy) return;
    setDeleteBusy(true);
    try {
      const saved = await client.deleteTask(task.projeto, task.id);
      setDeleting(null);
      // O cartão aberto fecha se era ele; uma repetida aberta segue o id que herdou.
      setOpened((cur) => (!cur || cur.projeto !== task.projeto ? cur : cur.id === task.id ? null : saved.ids[cur.id] ? { ...cur, id: saved.ids[cur.id] } : cur));
      setTasks((all) => all.filter((t) => !(t.projeto === task.projeto && t.id === task.id)));
      refresh(); // as contas dos projetos e os números dos cartões
    } catch (cause) {
      onError(message(cause));
    } finally {
      setDeleteBusy(false);
    }
  };

  const addTask = async () => {
    if (!client || !composer) return;
    const text = composer.text.trim();
    const target = composer.project;
    if (!text || !target) return;
    try {
      await client.addTask(target, text);
      setComposer(null);
      setTasks(await client.allTasks());
    } catch (cause) {
      onError(message(cause));
    }
  };

  const newTask = () => {
    setMode("tasks");
    setCollapsed((cur) => ({ ...cur, pendente: false }));
    setComposer({ text: "", project: project?.name ?? projects[0]?.name ?? "" });
  };

  const unqueue = (item: AutoItem) => {
    if (!client) return;
    void client
      .autoCancel(item.id)
      .then(() => client.autoQueue().then(onAuto))
      .catch((cause) => onError(message(cause)));
  };

  // Auto: o item mais novo de cada tarefa.
  const runOf = useMemo(() => {
    const map = new Map<string, AutoItem>();
    for (const item of auto?.itens ?? []) {
      const key = `${item.projeto}::${item.tarefa}`;
      const prev = map.get(key);
      if (!prev || item.criado > prev.criado) map.set(key, item);
    }
    return map;
  }, [auto]);

  const scoped = useMemo(() => {
    const q = query.trim().toLowerCase();
    return tasks.filter((t) => {
      if (current !== ALL && t.projeto !== current) return false;
      if (labelFilter.length && !labelFilter.every((l) => (t.rotulos ?? []).includes(l))) return false;
      if (q && !`${t.texto ?? t.text} ${t.projeto} ${(t.rotulos ?? []).join(" ")}`.toLowerCase().includes(q)) return false;
      return true;
    });
  }, [tasks, current, labelFilter, query]);

  const queued = (t: BoardTask) => runOf.get(`${t.projeto}::${t.id}`)?.status === "fila";
  const byState = (state: TaskState) => scoped.filter((t) => t.state === state && !(state === "pendente" && queued(t)));
  // As do lote aparecem no painel do lote, não como cartões soltos da fila (nem como erro solto).
  const autoCards = scoped.filter((t) => queued(t) && !runOf.get(`${t.projeto}::${t.id}`)?.lote);
  const autoErrors = (auto?.itens ?? []).filter((i) => i.status === "erro" && !i.lote && (current === ALL || i.projeto === current)).slice(-3);

  // v1.9.0: os lotes deste recorte (os ativos e os dois últimos terminados) e o estado de cada tarefa neles.
  const shownLotes = useMemo(() => {
    const mine = (lotes ?? []).filter((l) => current === ALL || l.projeto === current);
    const done = mine.filter((l) => !loteActive(l)).sort((a, b) => (b.fim || b.criado) - (a.fim || a.criado));
    return [...mine.filter(loteActive), ...done.slice(0, 2)];
  }, [lotes, current]);
  const loteOf = useMemo(() => {
    const map = new Map<string, LoteTarefaEstado>();
    for (const lote of lotes ?? []) for (const t of lote.tarefas) if (t.item) map.set(t.item, t.estado);
    return map;
  }, [lotes]);
  const pickedTasks = picked.map((key) => tasks.find((t) => `${t.projeto}::${t.id}` === key)).filter((t): t is BoardTask => !!t);
  const pickedProject = pickedTasks[0]?.projeto ?? null;
  /** Por que o cartão não entra no lote ("" se entra). */
  const unpickable = (task: BoardTask): string => {
    const run = runOf.get(`${task.projeto}::${task.id}`);
    if (task.state === "concluida") return "Já está concluída";
    if (run && (run.status === "fila" || run.status === "rodando")) return "Já está na fila do Auto";
    if (!projectOf(task.projeto)?.directory) return "O projeto não tem diretorio: na nota";
    if (pickedProject && task.projeto !== pickedProject) return `O lote é de um projeto só (${pickedProject})`;
    if ((lotes ?? []).some((l) => l.projeto === task.projeto && loteActive(l))) return `${task.projeto} já tem um lote em andamento`;
    if (picked.length >= LOTE_MAX) return `No máximo ${LOTE_MAX} tarefas por lote`;
    return "";
  };
  const togglePick = (key: string) => setPicked((cur) => (cur.includes(key) ? cur.filter((k) => k !== key) : [...cur, key]));

  const labels = useMemo(() => {
    const counts = new Map<string, number>();
    for (const t of tasks) if (current === ALL || t.projeto === current) for (const label of t.rotulos ?? []) counts.set(label, (counts.get(label) ?? 0) + 1);
    return [...counts.entries()].sort((a, b) => b[1] - a[1]).map(([label]) => label);
  }, [tasks, current]);

  // As pílulas: os projetos com mais tarefas abertas (e o escolhido); o resto vai para "Outros projetos".
  const pills = useMemo(() => {
    const ranked = projects.filter((p) => openOf(p) > 0).sort((a, b) => openOf(b) - openOf(a));
    const shown = ranked.slice(0, PILLS);
    const chosen = projects.find((p) => p.name === current);
    if (chosen && !shown.includes(chosen)) shown.push(chosen);
    return shown;
  }, [projects, current]);
  const hiddenProjects = projects.filter((p) => !pills.includes(p));

  const openedTask = opened ? (tasks.find((t) => t.projeto === opened.projeto && t.id === opened.id) ?? null) : null;
  const knownLabels = useMemo(() => {
    const set = new Set<string>();
    for (const t of tasks) if (!opened || t.projeto === opened.projeto) for (const label of t.rotulos ?? []) set.add(label);
    return [...set].sort();
  }, [tasks, opened]);

  const toggleLabel = (label: string) => setLabelFilter((cur) => (cur.includes(label) ? cur.filter((l) => l !== label) : [...cur, label]));
  const pickProject = (name: string) => {
    setCurrent(name);
    setLabelFilter([]);
  };

  // [[links]] dentro dos cartões abrem a nota no Brain, sem disparar o clique do cartão.
  const onLinkCapture = (event: React.MouseEvent) => {
    const link = (event.target as HTMLElement).closest("a");
    if (!link) return;
    event.preventDefault();
    event.stopPropagation();
    if (link.classList.contains("wikilink") && link.dataset.note) onOpenNote(link.dataset.note);
    else if (link.getAttribute("href")?.startsWith("http")) onOpenUrl(link.getAttribute("href")!);
  };

  const card = (task: BoardTask) => {
    const key = `${task.projeto}::${task.id}`;
    const p = projectOf(task.projeto);
    return (
      <TaskCard
        key={key}
        task={task}
        run={runOf.get(key) ?? null}
        agents={agents}
        client={client}
        dragging={cardDrag.drag?.id === key}
        canRun={!!p?.directory}
        onPointerDown={(event) => cardDrag.start(event, key, plain(task.texto ?? task.text).slice(0, 70))}
        onClick={cardDrag.consumeClick}
        onOpen={() => setOpened({ projeto: task.projeto, id: task.id })}
        onAuto={() => setDialog(task)}
        onRun={() => p && onRunTask(p, task)}
        onNote={() => onOpenNote(task.projeto)}
        onOpenSession={onOpenSession}
        onLabels={(next) => change(() => client!.setTaskLabels(task.projeto, task.id, next))}
        onAddSubtask={(text) => change(() => client!.addSubtask(task.projeto, task.id, text))}
        onToggleSubtask={(index, value) => change(() => client!.setSubtask(task.projeto, task.id, index, value))}
        onLabelClick={toggleLabel}
        onDelete={() => setDeleting(task)}
        onMove={(state) => void moveTask(task, state)}
        lote={(() => {
          const item = runOf.get(key);
          return item?.lote ? (loteOf.get(item.id) ?? null) : null;
        })()}
        pick={picking ? { on: true, checked: picked.includes(key), disabled: unpickable(task) } : null}
        onPick={() => togglePick(key)}
      />
    );
  };

  const clickupTask = (task: ClickupTask): KanbanTask => ({
    id: `clickup-${task.id}`,
    text: `${task.nome} (tarefa do ClickUp: ${task.url})`,
    state: "pendente",
    line: 0,
    subtasks_done: 0,
    subtasks_total: 0,
    cancelled: false,
    done_on: "",
  });

  const open = projects.reduce((n, p) => n + openOf(p), 0);
  const done = byState("concluida");
  const doneShown = allDone ? [...done].reverse() : done.slice(-DONE_SHOWN).reverse();
  const toggle = (key: string) => setCollapsed((cur) => ({ ...cur, [key]: !cur[key] }));
  const over = (key: string) => cardDrag.drag?.col === key;

  const col = (key: TaskState, list: BoardTask[], empty: ReactNode, extra?: { footer?: ReactNode; head?: ReactNode }) => {
    const meta = COLS[key];
    return collapsed[key] ? (
      <CollapsedColumn key={key} colKey={key} label={meta.label} color={meta.color} icon={meta.icon} count={list.length} over={over(key)} onOpen={() => toggle(key)} />
    ) : (
      <Column key={key} colKey={key} over={over(key)} label={meta.label} color={meta.color} icon={meta.icon} count={list.length} empty={empty} footer={extra?.footer} head={extra?.head} onCollapse={() => toggle(key)}>
        {(key === "concluida" ? doneShown : list).map(card)}
      </Column>
    );
  };

  const moreMenu = (): MenuEntry[] => [
    { label: "Atualizar", run: refresh },
    { label: "Terminais", run: props.onTerminals },
    "-",
    mode === "tasks" && project && { label: `Abrir a nota de ${project.name} no Brain`, run: () => onOpenNote(project.name) },
    mode === "tasks" && project?.directory && { label: "Abrir o repositório", hint: project.directory.replace(/^\/Users\/[^/]+/, "~"), run: () => onOpenProject(project) },
  ];

  return (
    <div className="kb2">
      <header className="kb2-head">
        <h1 className="screen-title">Kanban</h1>
        {mode === "tasks" && (
          <div className="kb2-pills" role="radiogroup" aria-label="Projeto">
            <button type="button" role="radio" className="kb2-pill" aria-checked={current === ALL} onClick={() => pickProject(ALL)}>
              <span className="kb2-dot" data-all="true" />
              Todos
            </button>
            {pills.map((p) => (
              <button key={p.name} type="button" role="radio" className="kb2-pill" aria-checked={current === p.name} onClick={() => pickProject(p.name)} style={hueOf(p.name)} title={`${p.name}: ${openOf(p)} abertas`}>
                <span className="kb2-dot" />
                {p.name}
              </button>
            ))}
            {hiddenProjects.length > 0 && (
              <Select value="" onChange={(choice) => choice && pickProject(choice)} aria-label="Outros projetos" placeholder="Outros projetos" className="kb2-more-projects">
                {hiddenProjects.map((p) => (
                  <option key={p.name} value={p.name}>
                    {p.name}
                  </option>
                ))}
              </Select>
            )}
          </div>
        )}
        <span className="grow" />
        {mode === "tasks" && (
          <span className="kb2-autosum" title={`A coluna Auto roda ${auto?.limite ?? 1} por vez`}>
            <span className="kb2-autosum-icon" data-on={auto?.rodando ? "true" : undefined}>
              <Icon d={KB.lightning} size={16} />
            </span>
            Auto
            <b>{auto?.rodando ?? 0} rodando</b>· {auto?.na_fila ?? 0} na fila
          </span>
        )}
        {mode === "tasks" &&
          (searching || query ? (
            <label className="kb2-search">
              <Icon d={ICON.search} size={15} />
              <input
                autoFocus
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                onBlur={() => !query && setSearching(false)}
                onKeyDown={(e) => {
                  if (e.key === "Escape") {
                    e.preventDefault();
                    setQuery("");
                    setSearching(false);
                  }
                }}
                placeholder="Buscar tarefa…"
                aria-label="Buscar tarefa"
              />
              {query && (
                <button
                  type="button"
                  className="kb2-icon"
                  onClick={() => {
                    setQuery("");
                    setSearching(false);
                  }}
                  aria-label="Limpar a busca"
                  title="Limpar"
                >
                  <Icon d={ICON.close} size={12} />
                </button>
              )}
            </label>
          ) : (
            <button type="button" className="kb2-square" onClick={() => setSearching(true)} aria-label="Buscar tarefa" title="Buscar tarefa">
              <Icon d={ICON.search} size={16} />
            </button>
          ))}
        <div className="kb2-modes" role="tablist" aria-label="Quadro">
          <button type="button" role="tab" aria-selected={mode === "tasks"} onClick={() => setMode("tasks")}>
            Tarefas
          </button>
          <button type="button" role="tab" aria-selected={mode === "projects"} onClick={() => setMode("projects")}>
            Projetos
          </button>
          <button type="button" role="tab" aria-selected={mode === "agents"} onClick={() => setMode("agents")}>
            Agentes
          </button>
        </div>
        <button type="button" className="kb2-square" onClick={(event) => menuFrom(event.currentTarget, moreMenu)} aria-label="Mais: atualizar, terminais, nota e repositório" title="Atualizar, terminais, nota e repositório">
          <Icon d={ICON.more} size={18} />
        </button>
        {mode === "tasks" && (
          <button type="button" className="kb2-btn primary kb2-new" onClick={newTask}>
            <Icon d={KB.plusBold} size={15} /> Nova tarefa
          </button>
        )}
      </header>

      {mode === "tasks" && labels.length > 0 && (
        <div className="kb2-filter" aria-label="Filtrar por rótulo">
          <span className="kb2-filter-name mono">rótulos</span>
          {labels.slice(0, 14).map((label) => (
            <LabelChip key={label} label={label} active={labelFilter.includes(label)} onClick={() => toggleLabel(label)} />
          ))}
          {labelFilter.length > 0 && (
            <button type="button" className="kb2-link" onClick={() => setLabelFilter([])}>
              limpar
            </button>
          )}
        </div>
      )}

      {mode === "tasks" && picking && (
        <div className="kb2-pickbar" role="status">
          <Icon d={ICON.flow} size={14} />
          <span>
            <b>Rodar em lote:</b> marque de {LOTE_MIN} a {LOTE_MAX} cartões de um projeto só. Cada um roda na sua worktree e um orquestrador integra tudo no main.
          </span>
          <span className="grow" />
          <span className="mono small">
            {picked.length} {picked.length === 1 ? "escolhida" : "escolhidas"}
            {pickedProject ? ` · ${pickedProject}` : ""}
          </span>
          <button type="button" className="kb2-btn" onClick={stopPicking}>
            Cancelar
          </button>
          <button type="button" className="kb2-btn primary" disabled={pickedTasks.length < LOTE_MIN} onClick={() => setLoteDialog(true)}>
            Rodar em lote…
          </button>
        </div>
      )}

      {mode === "agents" && client ? (
        <AgentsBoard client={client} onOpenSession={onOpenSession} onError={onError} />
      ) : mode === "projects" ? (
        <div className="kb2-board" onClickCapture={onLinkCapture}>
          {STAGES.filter((s) => s.key !== "" || projects.some((p) => !p.stage)).map((stage) => {
            const list = projects.filter((p) => p.stage === stage.key).sort((a, b) => (b.updated || "").localeCompare(a.updated || ""));
            const key = stage.key || "none";
            return (
              <Column
                key={key}
                colKey={key}
                over={over(key)}
                label={stage.label}
                color={stage.color}
                count={list.length}
                empty={<EmptyState icon={ICON.inbox} text={stage.key ? "Arraste um projeto para cá: o estágio vai para a nota (estagio:)." : ""} />}
              >
                {list.map((p) => (
                  <article
                    key={p.name}
                    className="kb2-card"
                    data-dragging={cardDrag.drag?.id === p.name ? "true" : undefined}
                    onPointerDown={(event) => cardDrag.start(event, p.name, p.name)}
                    onDragStart={(event) => event.preventDefault()}
                    onClick={() => {
                      if (cardDrag.consumeClick()) return;
                      setCurrent(p.name);
                      setMode("tasks");
                    }}
                  >
                    <div className="kb2-card-top">
                      <ProjectDot name={p.area || p.name} />
                      <span className="grow" />
                      {p.deadline && <span className="kb2-num mono">prazo {p.deadline}</span>}
                    </div>
                    <div className="kb2-title">{p.name}</div>
                    {p.next[0] && <div className="kb2-desc" dangerouslySetInnerHTML={{ __html: renderInline(p.next[0]) }} />}
                    <div className="kb2-card-foot">
                      <span className="kb2-time mono">
                        {openOf(p)} abertas
                        {p.tasks["em-andamento"] ? ` · ${p.tasks["em-andamento"]} andando` : ""}
                        {p.proposals ? ` · ${p.proposals} em aberto` : ""}
                      </span>
                      <span className="grow" />
                      <button type="button" className="kb2-icon" title="Abrir a nota" aria-label="Abrir a nota" onClick={() => onOpenNote(p.name)}>
                        <Icon d={ICON.note} size={14} />
                      </button>
                      {p.directory && (
                        <button type="button" className="kb2-icon" title={`Abrir o repositório (${p.directory})`} aria-label="Abrir o repositório" onClick={() => onOpenProject(p)}>
                          <Icon d={ICON.folder} size={14} />
                        </button>
                      )}
                    </div>
                  </article>
                ))}
              </Column>
            );
          })}
          {loaded && !projects.length && <p className="kb2-note">Nenhum projeto em 01-PROJETOS do Brain. Cada pasta com a nota do projeto vira um cartão.</p>}
        </div>
      ) : (
        <div className="kb2-board" onClickCapture={onLinkCapture}>
          {col("pendente", byState("pendente"), <EmptyState icon={ICON.inbox} text="Nada pendente. O + escreve uma tarefa nas Próximas ações do projeto." />, {
            head: (
              <button type="button" className="kb2-icon" onClick={newTask} aria-label="Nova tarefa nesta coluna" title="Nova tarefa">
                <Icon d={KB.plusBold} size={14} />
              </button>
            ),
            footer: composer ? (
              <form
                className="kb2-composer"
                onSubmit={(event) => {
                  event.preventDefault();
                  void addTask();
                }}
              >
                <textarea
                  autoFocus
                  rows={3}
                  value={composer.text}
                  onChange={(e) => setComposer({ ...composer, text: e.target.value })}
                  onKeyDown={(e) => {
                    if (e.key === "Escape") setComposer(null);
                    if (e.key === "Enter" && !e.shiftKey) {
                      e.preventDefault();
                      void addTask();
                    }
                  }}
                  placeholder="O que precisa ser feito? (#rótulo vira rótulo)"
                  aria-label="Nova tarefa"
                />
                <div className="kb2-composer-row">
                  <Select value={composer.project} onChange={(choice) => setComposer({ ...composer, project: choice })} aria-label="Projeto da tarefa">
                    {projects.map((p) => (
                      <option key={p.name} value={p.name}>
                        {p.name}
                      </option>
                    ))}
                  </Select>
                  <button type="button" className="kb2-btn" onClick={() => setComposer(null)}>
                    Cancelar
                  </button>
                  <button type="submit" className="kb2-btn primary" disabled={!composer.text.trim()}>
                    Adicionar
                  </button>
                </div>
              </form>
            ) : null,
          })}

          <Column
            colKey="auto"
            over={over("auto")}
            highlight
            label={COLS.auto.label}
            color={COLS.auto.color}
            icon={COLS.auto.icon}
            count={autoCards.length}
            head={
              <>
                <button
                  type="button"
                  className="kb2-icon"
                  data-on={picking ? "true" : undefined}
                  onClick={() => (picking ? stopPicking() : setPicking(true))}
                  title={picking ? "Desistir do lote" : "Rodar em lote: escolha os cartões e um orquestrador integra tudo no main"}
                  aria-label="Rodar em lote"
                  aria-pressed={picking}
                >
                  <Icon d={ICON.flow} size={14} />
                </button>
                <Select
                  className="kb2-limit mono"
                  value={auto?.limite ?? 1}
                  aria-label="Quantas rodam ao mesmo tempo"
                  title="Quantas tarefas da fila rodam ao mesmo tempo"
                  onChange={(choice) => client && void client.autoLimit(Number(choice)).then(onAuto).catch((cause) => onError(message(cause)))}
                >
                  {[1, 2, 3, 4].map((n) => (
                    <option key={n} value={n}>
                      {n} por vez
                    </option>
                  ))}
                </Select>
              </>
            }
            always={autoErrors.length > 0 || shownLotes.length > 0}
            empty={<EmptyState icon={KB.lightning} text="Arraste uma tarefa para cá ou use o raio dela. Ela começa sozinha, numa worktree, e vai para Em teste quando o agente terminar." />}
          >
            {shownLotes.map((lote) => (
              <LotePanel
                key={lote.id}
                lote={lote}
                numberOf={(tarefa) => tasks.find((t) => t.projeto === lote.projeto && t.id === tarefa)?.n ?? null}
                onOpenSession={onOpenSession}
                onAction={(acao) => void loteAction(lote, acao)}
                onOpenTask={(tarefa) => setOpened({ projeto: lote.projeto, id: tarefa })}
              />
            ))}
            {autoCards.map((task) => {
              const item = runOf.get(`${task.projeto}::${task.id}`)!;
              return (
                <QueuedCard
                  key={item.id}
                  task={task}
                  item={item}
                  agents={agents}
                  client={client}
                  onOpen={() => setOpened({ projeto: task.projeto, id: task.id })}
                  onCancel={() => unqueue(item)}
                  onOpenSession={onOpenSession}
                />
              );
            })}
            {autoErrors.map((item) => (
              <div key={item.id} className="kb2-auto-error">
                <b>Não rodou:</b> {plain(item.texto).slice(0, 80)}
                <span className="small">{item.erro}</span>
                {item.sessao && (
                  <button type="button" className="kb2-link" onClick={() => onOpenSession(item.sessao)}>
                    ver terminal
                  </button>
                )}
              </div>
            ))}
            {autoErrors.length > 0 && (
              <button type="button" className="kb2-link" onClick={() => client && void client.autoClear().then(() => client.autoQueue().then(onAuto))}>
                limpar os avisos
              </button>
            )}
          </Column>

          {col("em-andamento", byState("em-andamento"), <EmptyState icon={ICON.inbox} text="Nenhuma tarefa em andamento." />)}
          {col("em-teste", byState("em-teste"), <EmptyState icon={ICON.inbox} text="O trabalho pronto espera aqui a sua revisão." />)}
          {col("concluida", done, <EmptyState icon={ICON.check} text="Nada concluído ainda." />, {
            footer:
              done.length > DONE_SHOWN ? (
                <button type="button" className="kb2-add" onClick={() => setAllDone((v) => !v)}>
                  {allDone ? "só as recentes" : `ver todas (${done.length})`}
                </button>
              ) : null,
          })}

          {client && project && clickupAccounts.length > 0 && (
            <ClickupColumn
              client={client}
              project={project}
              accounts={clickupAccounts}
              tick={tick}
              onOpenUrl={onOpenUrl}
              onRun={(task) => onRunTask(project, clickupTask(task))}
              onBring={(task) => void change(() => client.addTask(project.name, `${task.nome} ([ClickUp](${task.url}))`))}
              onError={onError}
            />
          )}
          {github && project && (
            <Column colKey="github" over={false} label="GitHub" color="var(--fnt)" icon={ICON.branch} count={github.issues.length + github.prs.length}>
              {github.issues.map((issue) => (
                <article key={`i-${issue.numero}`} className="kb2-card">
                  <div className="kb2-card-top">
                    <ProjectDot name={project.name} />
                    <span className="grow" />
                    <span className="kb2-num mono">issue #{issue.numero}</span>
                  </div>
                  <div className="kb2-title">{issue.titulo}</div>
                  {issue.rotulos.length > 0 && (
                    <div className="kb2-tags">
                      {issue.rotulos.slice(0, 4).map((label) => (
                        <LabelChip key={label} label={label} />
                      ))}
                    </div>
                  )}
                  <div className="kb2-card-foot">
                    <button type="button" className="kb2-link" onClick={() => onOpenUrl(issue.url)}>
                      abrir
                    </button>
                    <span className="grow" />
                    <button type="button" className="kb2-icon" title="Executar com agente" aria-label="Executar com agente" onClick={() => onRunIssue(project, issue)}>
                      <Icon d={ICON.play} size={13} />
                    </button>
                  </div>
                </article>
              ))}
              {github.prs.map((pr) => (
                <article key={`p-${pr.numero}`} className="kb2-card">
                  <div className="kb2-card-top">
                    <ProjectDot name={project.name} />
                    <span className="grow" />
                    <span className="kb2-num mono">PR #{pr.numero}</span>
                  </div>
                  <div className="kb2-title">{pr.titulo}</div>
                  <div className="kb2-card-foot">
                    <span className="kb2-time mono">
                      {pr.cabeca}
                      {pr.rascunho ? " · rascunho" : ""}
                      {pr.checks.falhou ? ` · ✗${pr.checks.falhou}` : pr.checks.pendente ? ` · ⏳${pr.checks.pendente}` : pr.checks.ok ? ` · ✓${pr.checks.ok}` : ""}
                    </span>
                    <span className="grow" />
                    <button type="button" className="kb2-link" onClick={() => onOpenUrl(pr.url)}>
                      abrir
                    </button>
                  </div>
                </article>
              ))}
            </Column>
          )}
        </div>
      )}

      <footer className="kb2-foot mono">
        {mode === "projects"
          ? `${projects.length} projetos · ${open} ações abertas`
          : mode === "tasks"
            ? `${scoped.filter((t) => t.state !== "concluida").length} abertas · ${done.length} concluídas${current === ALL ? ` · ${projects.length} projetos` : ""}`
            : "os Claude e Codex abertos, pelo estado"}
      </footer>

      {cardDrag.drag && (
        <div className="kb2-ghost" style={{ left: cardDrag.drag.x + 12, top: cardDrag.drag.y + 8 }} aria-hidden="true">
          {cardDrag.drag.label}
        </div>
      )}
      {loteDialog && pickedTasks.length >= LOTE_MIN && (
        <LoteDialog tasks={pickedTasks} agents={agents} client={client} busy={loteBusy} onCancel={() => setLoteDialog(false)} onStart={(body) => void startLote(body)} />
      )}
      {dialog && <AutoDialog task={dialog} agents={agents} client={client} onCancel={() => setDialog(null)} onQueue={(settings) => void queue(dialog, settings)} />}
      {client && openedTask && (
        <TaskModal
          client={client}
          task={openedTask}
          project={projectOf(openedTask.projeto)}
          tick={tick}
          run={runOf.get(`${openedTask.projeto}::${openedTask.id}`) ?? null}
          agents={agents}
          knownLabels={knownLabels}
          onClose={() => setOpened(null)}
          onRefresh={async (id) => {
            if (id) setOpened({ projeto: openedTask.projeto, id });
            setTasks(await client.allTasks());
          }}
          onMove={(state) => moveTask(openedTask, state)}
          onQueue={(settings) => queue(openedTask, settings)}
          onRunNow={(settings) => {
            const p = projectOf(openedTask.projeto);
            if (p) onRunTask(p, openedTask, settings);
          }}
          onOpenNote={onOpenNote}
          onOpenUrl={onOpenUrl}
          onOpenSession={onOpenSession}
          onError={onError}
          onDelete={() => setDeleting(openedTask)}
        />
      )}
      {deleting && <DeleteDialog task={deleting} busy={deleteBusy} onCancel={closeDelete} onConfirm={() => void removeTask(deleting)} />}
    </div>
  );
}

/** Tarefas abertas de um projeto (pendente, em andamento e em teste). */
function openOf(p: BoardProject): number {
  return p.tasks.pendente + p.tasks["em-andamento"] + p.tasks["em-teste"];
}
