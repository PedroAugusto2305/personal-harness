import { useEffect, useMemo, useRef, useState, type CSSProperties, type ReactNode } from "react";
import type { CoreClient } from "../lib/core";
import { renderInline, renderNote } from "../lib/obsidian";
import { openContextMenu, type MenuEntry } from "../lib/contextMenu";
import { ICON, Icon } from "../icons";
import type { Agent, AutoItem, AutoSettings, BoardProject, BoardTask, TaskAttachment, TaskEvent, TaskPatch, TaskPriority, TaskState } from "../types";
import { AgentAvatar, AgentSprite, type SpriteState } from "./AgentSprite";
import { KindIcon } from "./KindIcon";
import { LabelChip, labelHue } from "./KanbanParts";
import { MODELS, RunSettingsPanel, runSummary, saveRunSettings, useRunSettings } from "./KanbanRun";
import { KB } from "./kanbanIcons";
import "./taskmodal.css";

/**
 * O cartão aberto do kanban (v1.1, no jeito do ClickUp; v1.9.0, no protótipo aprovado). À
 * esquerda o que mora na nota (título, status, prioridade, datas, rótulos, descrição, checklist),
 * a faixa do agente que está na tarefa e os anexos; à direita a atividade e os comentários.
 */

export const STATE_INFO: Record<TaskState, { label: string; color: string }> = {
  pendente: { label: "Pendente", color: "var(--fnt)" },
  "em-andamento": { label: "Em andamento", color: "var(--run)" },
  "em-teste": { label: "Em teste", color: "var(--ok)" },
  concluida: { label: "Concluído", color: "var(--wait)" },
};
const ORDER: TaskState[] = ["pendente", "em-andamento", "em-teste", "concluida"];

export const PRIORITIES: [TaskPriority, string][] = [
  ["urgente", "Urgente"],
  ["alta", "Alta"],
  ["media", "Média"],
  ["", "Normal"],
  ["baixa", "Baixa"],
  ["minima", "Mínima"],
];
export const priorityLabel = (p: TaskPriority | undefined) => PRIORITIES.find(([key]) => key === (p ?? ""))?.[1] ?? "Normal";

const AUTO_STATUS: Record<AutoItem["status"], string> = {
  fila: "na fila do Auto",
  rodando: "rodando sozinha",
  feito: "pronta para revisar",
  erro: "não rodou",
  cancelado: "saiu da fila",
};

const EFFORT: Record<AutoSettings["esforco"], string> = { "": "", low: "baixo", medium: "médio", high: "alto", xhigh: "máximo" };

const SPRITE_STATE: Record<AutoItem["status"], SpriteState> = {
  fila: "idle",
  rodando: "working",
  feito: "done",
  erro: "error",
  cancelado: "idle",
};

const two = (n: number) => String(n).padStart(2, "0");
const MONTHS_SHORT = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"];
export const dayMonth = (iso: string) => (iso ? `${iso.slice(8, 10)}/${iso.slice(5, 7)}` : "");
const when = (ts: number) => {
  const d = new Date(ts * 1000);
  return `${two(d.getDate())}/${two(d.getMonth() + 1)} às ${two(d.getHours())}:${two(d.getMinutes())}`;
};
/** "há 9 min", "21:40" (hoje) ou "1 dez · 23:50": o tempo da atividade, como no protótipo. */
const ago = (ts: number) => {
  const d = new Date(ts * 1000);
  const min = Math.round((Date.now() - d.getTime()) / 60000);
  if (min < 1) return "agora";
  if (min < 60) return `há ${min} min`;
  const now = new Date();
  const hm = `${two(d.getHours())}:${two(d.getMinutes())}`;
  if (d.toDateString() === now.toDateString()) return hm;
  return `${d.getDate()} ${MONTHS_SHORT[d.getMonth()]}${d.getFullYear() !== now.getFullYear() ? ` ${d.getFullYear()}` : ""} · ${hm}`;
};
const since = (ts: number) => {
  const min = Math.max(1, Math.round((Date.now() / 1000 - ts) / 60));
  return min < 60 ? `há ${min} min` : `há ${Math.floor(min / 60)} h${min % 60 ? ` ${min % 60}` : ""}`;
};
const fullDate = (ts: number) => {
  const d = new Date(ts * 1000);
  return `${two(d.getDate())}/${two(d.getMonth() + 1)}/${d.getFullYear()}`;
};
const sizeText = (n: number) => (n < 1024 ? `${n} B` : n < 1024 * 1024 ? `${Math.round(n / 1024)} KB` : `${(n / 1024 / 1024).toFixed(1)} MB`);
const isImage = (name: string) => /\.(png|jpe?g|gif|webp|svg|bmp)$/i.test(name);
const kindOf = (name: string) => (isImage(name) ? "imagem" : /\.(md|txt|pdf|docx?|rtf)$/i.test(name) ? "docs" : (name.split(".").pop() ?? "arquivo").toLowerCase());
const person = (quem: string) => (quem === "Pedro" ? "Você" : quem === "Auto" ? "Coluna Auto" : quem);
const home = (path: string) => path.replace(/^\/Users\/[^/]+/, "~");
const base = (path: string) => path.replace(/\/+$/, "").split("/").pop() || path;
const today = () => {
  const d = new Date();
  return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}`;
};
const message = (cause: unknown) => (cause instanceof Error ? cause.message : String(cause));

/** "Claude · Opus · alto": a CLI, o modelo e a força de um jeito de rodar. */
function modelText(settings: AutoSettings, agents: Agent[]): string {
  const agent = agents.find((a) => a.id === settings.agente);
  const cli = settings.cli === "codex" ? "Codex" : "Claude";
  const model = settings.modelo ? (MODELS[settings.cli]?.find(([value]) => value === settings.modelo)?.[1] ?? settings.modelo) : agent?.model || "modelo padrão";
  return [cli, model, EFFORT[settings.esforco] ?? ""].filter(Boolean).join(" · ");
}

/** Linha da atividade em palavras ("alterou a prioridade de Normal para Urgente"). */
function sentence(event: TaskEvent, agents: Agent[]): ReactNode {
  const d = event.dados as Record<string, string & string[] & boolean>;
  const b = (text: string) => <b>{text}</b>;
  switch (event.tipo) {
    case "criou":
      return <>criou esta tarefa em {b(STATE_INFO[d.estado as TaskState]?.label ?? "Pendente")}</>;
    case "moveu":
      return (
        <>
          moveu de {b(STATE_INFO[d.de as TaskState]?.label ?? d.de)} para {b(STATE_INFO[d.para as TaskState]?.label ?? d.para)}
        </>
      );
    case "rotulos": {
      const before: string[] = d.antes ?? [];
      const after: string[] = d.depois ?? [];
      const added = after.filter((l) => !before.includes(l));
      const removed = before.filter((l) => !after.includes(l));
      if (added.length && !removed.length) return <>pôs {added.length > 1 ? "as etiquetas" : "a etiqueta"} {b(added.map((l) => `#${l}`).join(" "))}</>;
      if (removed.length && !added.length) return <>tirou {removed.length > 1 ? "as etiquetas" : "a etiqueta"} {b(removed.map((l) => `#${l}`).join(" "))}</>;
      return <>trocou as etiquetas para {b(after.map((l) => `#${l}`).join(" ") || "nenhuma")}</>;
    }
    case "subtarefa": {
      const text = String(d.texto ?? "");
      if (d.acao === "criou") return <>pôs {b(text)} no checklist</>;
      if (d.acao === "marcou") return <>concluiu {b(`“${text}”`)}</>;
      if (d.acao === "desmarcou") return <>desmarcou {b(text)}</>;
      if (d.acao === "apagou") return <>tirou {b(text)} do checklist</>;
      return <>renomeou um item do checklist para {b(text)}</>;
    }
    case "titulo":
      return <>mudou o título para {b(String(d.para ?? ""))}</>;
    case "descricao":
      return !d.antes ? <>escreveu a descrição</> : !d.depois ? <>apagou a descrição</> : <>editou a descrição</>;
    case "prioridade":
      return (
        <>
          alterou a prioridade de {b(priorityLabel(d.de as TaskPriority))} para {b(priorityLabel(d.para as TaskPriority))}
        </>
      );
    case "data": {
      const field = d.campo === "inicio" ? "de início" : "de entrega";
      return d.para ? <>definiu a data {field} para {b(dayMonth(String(d.para)))}</> : <>tirou a data {field}</>;
    }
    case "anexo":
      return d.acao === "anexou" ? <>anexou {b(String(d.nome ?? ""))}</> : <>tirou o anexo {b(String(d.nome ?? ""))}</>;
    case "auto": {
      const status = d.status as unknown as AutoItem["status"];
      if (status === "fila") {
        const settings = { cli: d.cli, agente: d.agente, modelo: d.modelo, esforco: d.esforco, permissao: "auto", onde: d.onde } as unknown as AutoSettings;
        return <>pôs na fila ({runSummary(settings, agents)})</>;
      }
      if (status === "rodando") return <>começou a rodar sozinha</>;
      if (status === "feito") return <>terminou o turno; a tarefa foi para {b("Em teste")}</>;
      if (status === "erro") return <>não rodou: {String(d.erro || "erro")}</>;
      return <>tirou da fila</>;
    }
    case "comentario":
      return <>comentou</>;
    default:
      return event.texto;
  }
}

interface Props {
  client: CoreClient;
  task: BoardTask;
  project: BoardProject | null;
  tick: number;
  run: AutoItem | null;
  agents: Agent[];
  /** Rótulos já usados no projeto (sugestões ao acrescentar). */
  knownLabels: string[];
  onClose: () => void;
  /** Recarrega o quadro; com `id`, o cartão aberto passa a ser esse (o título mudou). */
  onRefresh: (id?: string) => Promise<void>;
  onMove: (state: TaskState) => Promise<void>;
  onQueue: (settings: AutoSettings) => Promise<void>;
  onRunNow: (settings: AutoSettings) => void;
  onOpenNote: (title: string) => void;
  onOpenUrl: (url: string) => void;
  onOpenSession: (id: string) => void;
  onError: (message: string) => void;
  /** v1.1.4: pede para excluir a tarefa (o quadro confirma antes). */
  onDelete: () => void;
}

export function TaskModal(props: Props) {
  const { client, task, project, run, agents } = props;
  const text = task.texto ?? task.text;
  const labels = task.rotulos ?? [];
  const subs = task.subtarefas ?? [];
  const done = task.state === "concluida";
  const canRun = !!project?.directory;
  const live = !!run && (run.status === "fila" || run.status === "rodando");
  const shownRun = run && run.status !== "cancelado" ? run : null;

  const [title, setTitle] = useState<string | null>(null);
  const [desc, setDesc] = useState<string | null>(null);
  const [labelDraft, setLabelDraft] = useState<string | null>(null);
  const [subDraft, setSubDraft] = useState<string | null>(null);
  const [subEdit, setSubEdit] = useState<{ index: number; text: string } | null>(null);
  const [activity, setActivity] = useState<{ eventos: TaskEvent[]; anexos: TaskAttachment[] } | null>(null);
  const [expanded, setExpanded] = useState(false);
  const [tab, setTab] = useState<"atividade" | "comentarios">("atividade");
  const [comment, setComment] = useState("");
  const [sending, setSending] = useState(false);
  const [uploading, setUploading] = useState(0);
  const [dragOver, setDragOver] = useState(false);
  const [runOpen, setRunOpen] = useState(false);
  const runSettings = useRunSettings(agents);
  const dialog = useRef<HTMLDivElement>(null);
  const fileInput = useRef<HTMLInputElement>(null);
  const feedEnd = useRef<HTMLDivElement>(null);

  const id = task.id;
  const projeto = task.projeto;

  const loadActivity = async () => {
    try {
      setActivity(await client.taskActivity(projeto, id));
    } catch {
      // a tarefa mudou de id por fora (Obsidian): o quadro recarrega e o cartão fecha
    }
  };

  useEffect(() => {
    void loadActivity();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [projeto, id, props.tick]);

  useEffect(() => {
    dialog.current?.focus();
  }, []);

  // Esc fecha, a menos que esteja escrevendo (aí o campo desiste da edição primeiro). Na janela
  // inteira: depois de salvar um campo, o foco volta para o body, fora do modal.
  const closeRef = useRef(props.onClose);
  closeRef.current = props.onClose;
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.key !== "Escape" || event.defaultPrevented) return;
      const el = document.activeElement;
      if (el && (el.tagName === "INPUT" || el.tagName === "TEXTAREA" || el.tagName === "SELECT")) return;
      closeRef.current();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  // A atividade nova aparece embaixo, perto da caixa de comentário.
  useEffect(() => {
    feedEnd.current?.scrollIntoView({ block: "end" });
  }, [activity?.eventos.length, tab]);

  // Arquivos soltos do Finder (a janela da MÊTIS entrega os caminhos, não os bytes).
  useEffect(() => {
    const onPaths = (event: Event) => {
      const paths = (event as CustomEvent<string[]>).detail ?? [];
      void attachPaths(paths);
    };
    window.addEventListener("metis:anexar-tarefa", onPaths);
    return () => window.removeEventListener("metis:anexar-tarefa", onPaths);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [projeto, id]);

  const act = async (run: () => Promise<unknown>) => {
    try {
      await run();
      await props.onRefresh();
      await loadActivity();
    } catch (cause) {
      props.onError(message(cause));
    }
  };

  const edit = async (patch: TaskPatch) => {
    try {
      const saved = await client.editTask(projeto, id, patch);
      await props.onRefresh(saved.id !== id ? saved.id : undefined);
      if (saved.id === id) await loadActivity();
    } catch (cause) {
      props.onError(message(cause));
    }
  };

  const saveTitle = async () => {
    if (title === null) return;
    const next = title.trim();
    setTitle(null);
    if (next && next !== text) await edit({ titulo: next });
  };

  const saveDesc = async () => {
    if (desc === null) return;
    const next = desc;
    setDesc(null);
    if (next.trim() !== (task.descricao ?? "").trim()) await edit({ descricao: next });
  };

  const addLabels = async () => {
    if (labelDraft === null) return;
    const typed = labelDraft
      .split(/[,\s]+/)
      .map((l) => l.replace(/^#/, "").trim().toLowerCase())
      .filter(Boolean);
    setLabelDraft(null);
    if (!typed.length) return;
    await act(() => client.setTaskLabels(projeto, id, [...new Set([...labels, ...typed])]));
  };

  const attachFiles = async (files: File[]) => {
    if (!files.length) return;
    setUploading((n) => n + files.length);
    try {
      for (const file of files) await client.attachToTask(projeto, id, file, file.name || "anexo");
      await props.onRefresh();
      await loadActivity();
    } catch (cause) {
      props.onError(message(cause));
    } finally {
      setUploading((n) => Math.max(0, n - files.length));
    }
  };

  const attachPaths = async (paths: string[]) => {
    if (!paths.length) return;
    setUploading((n) => n + paths.length);
    try {
      for (const path of paths) await client.attachPathToTask(projeto, id, path);
      await props.onRefresh();
      await loadActivity();
    } catch (cause) {
      props.onError(message(cause));
    } finally {
      setUploading((n) => Math.max(0, n - paths.length));
    }
  };

  const sendComment = async () => {
    const body = comment.trim();
    if (!body || sending) return;
    setSending(true);
    try {
      await client.commentTask(projeto, id, body);
      setComment("");
      await loadActivity();
      await props.onRefresh();
    } catch (cause) {
      props.onError(message(cause));
    } finally {
      setSending(false);
    }
  };

  const runNow = () => {
    saveRunSettings(runSettings.settings);
    props.onRunNow(runSettings.settings);
  };
  const queueIt = () => {
    saveRunSettings(runSettings.settings);
    void props.onQueue(runSettings.settings).then(loadActivity);
  };

  // [[links]] e endereços na descrição, no título e nos comentários.
  const onLinkCapture = (event: React.MouseEvent) => {
    const link = (event.target as HTMLElement).closest("a");
    if (!link) return;
    event.preventDefault();
    event.stopPropagation();
    if (link.classList.contains("wikilink") && link.dataset.note) props.onOpenNote(link.dataset.note);
    else if (link.getAttribute("href")?.startsWith("http")) props.onOpenUrl(link.getAttribute("href")!);
  };

  const events = activity?.eventos ?? [];
  const comments = events.filter((e) => e.tipo === "comentario");
  const created = events.find((e) => e.tipo === "criou");
  const hiddenCount = useMemo(() => {
    if (expanded || events.length <= 8) return 0;
    return events.filter((e, i) => e.tipo !== "comentario" && i > 0 && i < events.length - 6).length;
  }, [events, expanded]);
  const visible = (e: TaskEvent, i: number) => expanded || events.length <= 8 || e.tipo === "comentario" || i === 0 || i >= events.length - 6;

  const nextState = ORDER[Math.min(ORDER.indexOf(task.state) + 1, ORDER.length - 1)];
  const overdue = !!task.entrega && !done && task.entrega < today();

  // Quem aparece na faixa e nas propriedades: o do Auto, se a tarefa está nele; senão o escolhido.
  const runAgent = shownRun?.agente ? (agents.find((a) => a.id === shownRun.agente) ?? null) : null;
  const shownAgent = shownRun ? runAgent : runSettings.agent;
  const shownCli = shownRun ? shownRun.cli : runSettings.cli;
  const whoName = shownAgent?.name ?? (shownRun?.agente || (shownCli === "codex" ? "Codex" : "Claude Code"));
  const subsDone = subs.filter((s) => s.feita).length;
  const files = activity?.anexos ?? [];

  const headMenu = (): MenuEntry[] => [
    { label: "Abrir a nota do projeto no Brain", run: () => props.onOpenNote(projeto) },
    "-",
    {
      label: "Excluir a tarefa…",
      danger: true,
      disabled: run?.status === "rodando",
      run: props.onDelete,
    },
  ];

  const band = (() => {
    const sprite = shownAgent ? (
      <AgentSprite agent={shownAgent} client={client} size={55} state={shownRun ? SPRITE_STATE[shownRun.status] : undefined} />
    ) : (
      <span className="tm-band-cli kb2-glyph" data-cli={shownCli}>
        <KindIcon kind={shownCli} size={26} />
      </span>
    );
    const runButtons = !done && (
      <>
        <button type="button" className="tm-btn" disabled={!canRun || live} title={!canRun ? "O projeto não tem diretorio: na nota" : live ? "Já está no Auto" : "Executar agora: abre o agente com o pedido na barra, para você revisar e mandar"} onClick={runNow}>
          <Icon d={ICON.play} size={13} /> Executar agora
        </button>
        <button
          type="button"
          className="tm-btn primary"
          disabled={!canRun || live}
          title={!canRun ? "O projeto não tem diretorio: na nota" : live ? "Já está no Auto" : "Rodar sozinha: entra na fila do Auto e vai para Em teste quando o agente terminar"}
          onClick={queueIt}
        >
          <Icon d={KB.lightning} size={13} /> Rodar sozinha
        </button>
      </>
    );
    if (shownRun) {
      const headline =
        shownRun.status === "rodando"
          ? `${whoName} está nesta tarefa`
          : shownRun.status === "fila"
            ? `${whoName} vai rodar esta tarefa`
            : shownRun.status === "feito"
              ? `${whoName} terminou esta tarefa`
              : `${whoName} não conseguiu rodar`;
      return (
        <section className="tm-band" data-status={shownRun.status} aria-label="Agente na tarefa">
          <span className="tm-band-sprite">{sprite}</span>
          <div className="tm-band-text">
            <div className="tm-band-line">
              <strong>{headline}</strong>
              <span className="tm-band-chip">
                <span className="tm-band-dot" />
                {shownRun.status === "rodando" && shownRun.inicio ? since(shownRun.inicio) : AUTO_STATUS[shownRun.status]}
              </span>
            </div>
            <div className="tm-band-sub mono" title={shownRun.erro || shownRun.pasta || undefined}>
              {shownRun.status === "erro" && shownRun.erro ? `${shownRun.erro} · ` : ""}
              {runSummary(shownRun as AutoSettings, agents)}
              {shownRun.pasta ? ` · ${base(shownRun.pasta)}` : ""}
            </div>
          </div>
          {shownRun.sessao && (
            <button type="button" className={`tm-btn${live ? " primary" : ""}`} onClick={() => props.onOpenSession(shownRun.sessao)}>
              <Icon d={ICON.terminal} size={13} /> Ver o terminal
            </button>
          )}
          {!live && runButtons}
        </section>
      );
    }
    return (
      <section className="tm-band" data-status="livre" aria-label="Agente">
        <span className="tm-band-sprite">{sprite}</span>
        <div className="tm-band-text">
          <div className="tm-band-line">
            <strong>{done ? "Ninguém nesta tarefa" : "Quem roda:"}</strong>
            {!done && (
              <button type="button" className="tm-band-pick" onClick={() => setRunOpen((v) => !v)} aria-expanded={runOpen} title="Escolher agente, modelo e onde roda">
                {runSummary(runSettings.settings, agents)}
                <Icon d={runOpen ? ICON.caretUp : ICON.caretDown} size={11} />
              </button>
            )}
          </div>
          <div className="tm-band-sub">{done ? "A tarefa está concluída." : "Executar agora leva o pedido para a barra; Rodar sozinha entra na fila do Auto."}</div>
        </div>
        {runButtons}
      </section>
    );
  })();

  return (
    <div className="tm-back" role="presentation" onMouseDown={(e) => e.target === e.currentTarget && props.onClose()}>
      <div
        ref={dialog}
        className="tm"
        role="dialog"
        aria-modal="true"
        aria-label={`Tarefa: ${text}`}
        tabIndex={-1}
        data-drop="tarefa"
        data-over={dragOver ? "true" : undefined}
        onPaste={(event) => {
          const pasted = Array.from(event.clipboardData.files);
          if (!pasted.length) return;
          event.preventDefault();
          void attachFiles(pasted);
        }}
        onDragOver={(event) => {
          if (!event.dataTransfer.types.includes("Files")) return;
          event.preventDefault();
          event.stopPropagation();
          setDragOver(true);
        }}
        onDragLeave={(event) => {
          if (!event.currentTarget.contains(event.relatedTarget as Node)) setDragOver(false);
        }}
        onDrop={(event) => {
          if (!event.dataTransfer.files.length) return;
          event.preventDefault();
          event.stopPropagation();
          setDragOver(false);
          void attachFiles(Array.from(event.dataTransfer.files));
        }}
        onClickCapture={onLinkCapture}
      >
        <header className="tm-head">
          <nav className="tm-crumbs" aria-label="Onde a tarefa está">
            <span className="tm-crumb-dot" style={{ "--hue": labelHue(projeto) } as CSSProperties} />
            <span className="tm-crumb">{projeto}</span>
            <Icon d={ICON.chevron} size={12} />
            <span className="tm-crumb">Kanban</span>
            <span className="mono tm-num" title={`id ${id}`}>
              #{task.n} · {id.split("-")[0]}
            </span>
          </nav>
          <span className="grow" />
          <span className="tm-created mono">
            {created ? `criada em ${fullDate(created.ts)} por ${created.quem === "Pedro" ? "você" : person(created.quem)}` : task.criada ? `criada em ${task.criada.split("-").reverse().join("/")}` : ""}
          </span>
          <button type="button" className="tm-tool" onClick={() => props.onOpenNote(projeto)} title="Abrir a nota do projeto no Brain" aria-label="Abrir a nota do projeto no Brain">
            <Icon d={ICON.brain} size={17} />
          </button>
          <button type="button" className="tm-tool" onClick={(event) => menuAt(event.currentTarget, headMenu)} title="Mais: nota, pasta, excluir" aria-label="Mais ações da tarefa">
            <Icon d={ICON.more} size={17} />
          </button>
          <button type="button" className="tm-tool" onClick={props.onClose} title="Fechar (Esc)" aria-label="Fechar">
            <Icon d={ICON.close} size={17} />
          </button>
        </header>

        <div className="tm-body">
          <main className="tm-main">
            {title === null ? (
              <h2 className="tm-title" data-cancelled={task.cancelled ? "true" : undefined} tabIndex={0} title="Clique para editar" onClick={() => setTitle(text)} onKeyDown={(e) => e.key === "Enter" && setTitle(text)}>
                <span dangerouslySetInnerHTML={{ __html: renderInline(text) }} />
              </h2>
            ) : (
              <textarea
                className="tm-title-input"
                autoFocus
                rows={1}
                value={title}
                aria-label="Título da tarefa"
                onChange={(e) => setTitle(e.target.value)}
                onFocus={(e) => e.currentTarget.select()}
                onBlur={() => void saveTitle()}
                onKeyDown={(e) => {
                  if (e.key === "Enter") {
                    e.preventDefault();
                    void saveTitle();
                  } else if (e.key === "Escape") {
                    e.stopPropagation();
                    setTitle(null);
                  }
                }}
              />
            )}

            {band}
            {runOpen && (
              <div className="tm-agent-panel">
                <RunSettingsPanel
                  settings={runSettings.settings}
                  onChange={(next) => {
                    runSettings.setSettings(next);
                    saveRunSettings(next);
                  }}
                  agents={agents}
                  client={client}
                />
                <p className="tm-muted">O pedido leva o título, a descrição, o checklist, as datas e os caminhos dos anexos. O jeito escolhido fica guardado para as próximas.</p>
              </div>
            )}

            <div className="tm-props">
              <Prop icon={KB.notchLine} name="Status">
                <label className="tm-pill" style={{ "--st": STATE_INFO[task.state].color } as CSSProperties}>
                  <span className="tm-state-dot" />
                  <span>{STATE_INFO[task.state].label}</span>
                  <select value={task.state} onChange={(e) => void props.onMove(e.target.value as TaskState)} aria-label="Status">
                    {ORDER.map((s) => (
                      <option key={s} value={s}>
                        {STATE_INFO[s].label}
                      </option>
                    ))}
                  </select>
                </label>
                {!done && (
                  <button type="button" className="tm-square" onClick={() => void props.onMove(nextState)} title={`Passar para ${STATE_INFO[nextState].label}`} aria-label={`Passar para ${STATE_INFO[nextState].label}`}>
                    <Icon d={ICON.chevron} size={13} />
                  </button>
                )}
                <button
                  type="button"
                  className="tm-square"
                  data-on={done ? "true" : undefined}
                  onClick={() => void props.onMove(done ? "pendente" : "concluida")}
                  title={done ? "Reabrir (volta para Pendente)" : "Concluir"}
                  aria-label={done ? "Reabrir" : "Concluir"}
                >
                  <Icon d={ICON.check} size={13} />
                </button>
              </Prop>

              <Prop icon={ICON.robot} name="Agente">
                <button type="button" className="tm-value" onClick={() => setRunOpen((v) => !v)} aria-expanded={runOpen} title="Escolher agente, modelo e onde roda">
                  {shownAgent ? (
                    <AgentAvatar agent={shownAgent} client={client} size={22} radius={6} />
                  ) : (
                    <span className="kb2-glyph" data-cli={shownCli}>
                      <KindIcon kind={shownCli} size={15} />
                    </span>
                  )}
                  <span className="tm-value-text">{whoName}</span>
                </button>
              </Prop>

              <Prop icon={ICON.flag} name="Prioridade">
                <label className="tm-pill tm-prio" data-prio={task.prioridade || "normal"}>
                  <span>{priorityLabel(task.prioridade)}</span>
                  <select value={task.prioridade ?? ""} onChange={(e) => void edit({ prioridade: e.target.value as TaskPriority })} aria-label="Prioridade">
                    {PRIORITIES.filter(([key]) => key !== "minima" || task.prioridade === "minima").map(([key, label]) => (
                      <option key={key || "normal"} value={key}>
                        {label}
                      </option>
                    ))}
                  </select>
                </label>
              </Prop>

              <Prop icon={ICON.cpu} name="Modelo">
                <button type="button" className="tm-value" onClick={() => setRunOpen((v) => !v)} aria-expanded={runOpen} title="Escolher modelo e força">
                  <span className="tm-value-text">{modelText(shownRun ? (shownRun as AutoSettings) : runSettings.settings, agents)}</span>
                </button>
              </Prop>

              <Prop icon={ICON.calendar} name="Datas">
                <span className="tm-dates">
                  <DateField label="Início" value={task.inicio ?? ""} onChange={(value) => void edit({ inicio: value })} />
                  <Icon d={ICON.arrowRight} size={12} />
                  <DateField label="Entrega" value={task.entrega ?? ""} late={overdue} onChange={(value) => void edit({ entrega: value })} />
                </span>
              </Prop>

              <Prop icon={shownRun?.pasta ? ICON.branch : ICON.folder} name={shownRun?.pasta && shownRun.onde === "worktree" ? "Worktree" : "Pasta"}>
                {shownRun?.pasta ? (
                  <span className="tm-path tm-path-acc" title={shownRun.pasta}>
                    {base(shownRun.pasta)}
                  </span>
                ) : project?.directory ? (
                  <span className="tm-path mono" title={project.directory}>
                    {home(project.directory)}
                  </span>
                ) : (
                  <span className="tm-muted">sem diretorio: na nota</span>
                )}
              </Prop>

              <Prop icon={ICON.tag} name="Rótulos">
                <span className="tm-labels">
                  {labels.map((label) => (
                    <span key={label} className="tm-label">
                      <LabelChip label={label} />
                      <button type="button" className="tm-x" onClick={() => void act(() => client.setTaskLabels(projeto, id, labels.filter((l) => l !== label)))} aria-label={`Tirar #${label}`} title="Tirar">
                        <Icon d={ICON.close} size={10} />
                      </button>
                    </span>
                  ))}
                  {labelDraft === null ? (
                    <button type="button" className="tm-ghost" onClick={() => setLabelDraft("")}>
                      {labels.length ? "+" : "Adicionar"}
                    </button>
                  ) : (
                    <form
                      className="tm-inline"
                      onSubmit={(e) => {
                        e.preventDefault();
                        void addLabels();
                      }}
                    >
                      <input
                        autoFocus
                        list="tm-known-labels"
                        value={labelDraft}
                        onChange={(e) => setLabelDraft(e.target.value)}
                        onBlur={() => void addLabels()}
                        onKeyDown={(e) => {
                          if (e.key === "Escape") {
                            e.stopPropagation();
                            setLabelDraft(null);
                          }
                        }}
                        placeholder="rótulo e Enter"
                        aria-label="Novo rótulo"
                      />
                      <datalist id="tm-known-labels">
                        {props.knownLabels
                          .filter((l) => !labels.includes(l))
                          .map((l) => (
                            <option key={l} value={l} />
                          ))}
                      </datalist>
                    </form>
                  )}
                </span>
              </Prop>

              <Prop icon={KB.lightning} name="Coluna Auto">
                <span className="tm-muted-value">{run ? AUTO_STATUS[run.status] : "fora da fila"}</span>
              </Prop>
            </div>

            <section className="tm-section">
              <span className="tm-label-caps mono">Descrição</span>
              {desc !== null ? (
                <textarea
                  className="tm-desc-input"
                  autoFocus
                  value={desc}
                  rows={Math.min(18, Math.max(4, desc.split("\n").length + 1))}
                  onChange={(e) => setDesc(e.target.value)}
                  onBlur={() => void saveDesc()}
                  onKeyDown={(e) => {
                    if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) {
                      e.preventDefault();
                      void saveDesc();
                    } else if (e.key === "Escape") {
                      e.stopPropagation();
                      setDesc(null);
                    }
                  }}
                  placeholder="Markdown: listas, `código`, [[nota do Brain]]… ⌘Enter salva, Esc desiste."
                  aria-label="Descrição"
                />
              ) : task.descricao ? (
                <div className="tm-desc note-body" tabIndex={0} title="Clique para editar" onClick={(e) => !(e.target as HTMLElement).closest("a") && setDesc(task.descricao ?? "")} onKeyDown={(e) => e.key === "Enter" && setDesc(task.descricao ?? "")}>
                  <div dangerouslySetInnerHTML={{ __html: renderNote(task.descricao) }} />
                </div>
              ) : (
                <button type="button" className="tm-empty" onClick={() => setDesc("")}>
                  Adicione uma descrição
                </button>
              )}
            </section>

            <section className="tm-section">
              <div className="tm-section-head">
                <span className="tm-label-caps mono">Subtarefas</span>
                {subs.length > 0 && (
                  <>
                    <span className="tm-segs" aria-hidden="true">
                      {subs.length > 16 ? (
                        <span className="tm-segs-bar" style={{ width: `${(100 * subsDone) / subs.length}%` }} />
                      ) : (
                        subs.map((s) => <span key={`${s.indice}-${s.texto}`} data-on={s.feita ? "true" : undefined} />)
                      )}
                    </span>
                    <span className="tm-count mono">
                      {task.subtasks_done}/{task.subtasks_total}
                    </span>
                  </>
                )}
              </div>
              {subs.length > 0 && (
                <ul className="tm-checklist">
                  {subs.map((item) => (
                    <li key={`${item.indice}-${item.texto}`} data-done={item.feita ? "true" : undefined}>
                      <button
                        type="button"
                        role="checkbox"
                        aria-checked={item.feita}
                        className="tm-check"
                        onClick={() => void act(() => client.setSubtask(projeto, id, item.indice, !item.feita))}
                        aria-label={item.texto}
                        title={item.feita ? "Desmarcar" : "Marcar como feito"}
                      >
                        <Icon d={item.feita ? KB.done : KB.open} size={18} />
                      </button>
                      {subEdit?.index === item.indice ? (
                        <form
                          className="tm-inline grow"
                          onSubmit={(e) => {
                            e.preventDefault();
                            const next = subEdit.text.trim();
                            setSubEdit(null);
                            if (next && next !== item.texto) void act(() => client.editSubtask(projeto, id, item.indice, next));
                          }}
                        >
                          <input
                            autoFocus
                            value={subEdit.text}
                            onChange={(e) => setSubEdit({ index: item.indice, text: e.target.value })}
                            onBlur={(e) => e.currentTarget.form?.requestSubmit()}
                            onKeyDown={(e) => {
                              if (e.key === "Escape") {
                                e.stopPropagation();
                                setSubEdit(null);
                              }
                            }}
                            aria-label="Texto do item"
                          />
                        </form>
                      ) : (
                        <span className="tm-check-text" onClick={() => setSubEdit({ index: item.indice, text: item.texto })} title="Clique para editar" dangerouslySetInnerHTML={{ __html: renderInline(item.texto) }} />
                      )}
                      <button type="button" className="tm-x tm-row-x" onClick={() => void act(() => client.removeSubtask(projeto, id, item.indice))} aria-label={`Tirar ${item.texto}`} title="Tirar do checklist">
                        <Icon d={ICON.close} size={11} />
                      </button>
                    </li>
                  ))}
                </ul>
              )}
              {subDraft === null ? (
                <button type="button" className="tm-add-sub" onClick={() => setSubDraft("")}>
                  <Icon d={ICON.plus} size={16} /> Adicionar subtarefa
                </button>
              ) : (
                <form
                  className="tm-add-item"
                  onSubmit={(e) => {
                    e.preventDefault();
                    const value = subDraft.trim();
                    if (!value) return;
                    setSubDraft("");
                    void act(() => client.addSubtask(projeto, id, value));
                  }}
                >
                  <input
                    autoFocus
                    value={subDraft}
                    onChange={(e) => setSubDraft(e.target.value)}
                    onBlur={() => !subDraft.trim() && setSubDraft(null)}
                    onKeyDown={(e) => {
                      if (e.key === "Escape") {
                        e.stopPropagation();
                        setSubDraft(null);
                      }
                    }}
                    placeholder="Adicionar item e Enter"
                    aria-label="Novo item do checklist"
                  />
                </form>
              )}
            </section>

            <section className="tm-section">
              <div className="tm-section-head">
                <span className="tm-label-caps mono">
                  Anexos{files.length ? ` · ${files.length}` : ""}
                  {uploading > 0 ? ` · anexando ${uploading}…` : ""}
                </span>
                <input
                  ref={fileInput}
                  type="file"
                  multiple
                  hidden
                  onChange={(e) => {
                    const chosen = Array.from(e.target.files ?? []);
                    e.target.value = "";
                    void attachFiles(chosen);
                  }}
                />
              </div>
              <ul className="tm-files">
                {files.map((file) => (
                  <li key={file.id} className="tm-file">
                    <button type="button" className="tm-file-thumb" onClick={() => void client.openAttachment(file.id).catch((c) => props.onError(message(c)))} title="Abrir no app padrão do Mac">
                      {isImage(file.nome) ? <img src={client.attachmentUrl(file.id)} alt="" loading="lazy" /> : <Icon d={KB.fileText} size={20} />}
                    </button>
                    <div className="tm-file-meta">
                      <span className="tm-file-name" title={file.caminho}>
                        {file.nome}
                      </span>
                      <span className="mono tm-file-sub" title={when(file.ts)}>
                        {kindOf(file.nome)} · {sizeText(file.tamanho)}
                      </span>
                    </div>
                    <span className="tm-file-tools">
                      <button type="button" className="tm-x" onClick={() => void client.open({ reveal: file.caminho }).catch((c) => props.onError(message(c)))} title="Mostrar no Finder" aria-label="Mostrar no Finder">
                        <Icon d={ICON.folder} size={13} />
                      </button>
                      <button type="button" className="tm-x" onClick={() => void act(() => client.detachFromTask(projeto, id, file.id))} title="Tirar o anexo" aria-label={`Tirar ${file.nome}`}>
                        <Icon d={ICON.trash} size={13} />
                      </button>
                    </span>
                  </li>
                ))}
                <li>
                  <button type="button" className="tm-drop" onClick={() => fileInput.current?.click()} title="Arraste para cá, cole um print (⌘V) ou clique para escolher um arquivo, até 50 MB">
                    {uploading ? "Anexando…" : "Solte um arquivo aqui"}
                  </button>
                </li>
              </ul>
            </section>
          </main>

          <aside className="tm-side" aria-label="Atividade">
            <div className="tm-tabs" role="tablist" aria-label="Atividade e comentários">
              <button type="button" role="tab" aria-selected={tab === "atividade"} onClick={() => setTab("atividade")}>
                Atividade
              </button>
              <button type="button" role="tab" aria-selected={tab === "comentarios"} onClick={() => setTab("comentarios")}>
                Comentários
                {comments.length > 0 && <span className="mono tm-tab-count">{comments.length}</span>}
              </button>
            </div>
            <ol className="tm-feed">
              {activity === null && <li className="tm-muted">Carregando…</li>}
              {activity !== null && tab === "atividade" && events.length === 0 && (
                <li className="tm-muted tm-feed-empty">Nada registrado ainda. O que mudar daqui em diante (pela MÊTIS ou por um agente) aparece aqui.</li>
              )}
              {activity !== null && tab === "comentarios" && comments.length === 0 && <li className="tm-muted tm-feed-empty">Nenhum comentário ainda.</li>}
              {tab === "atividade"
                ? events.map((event, i) =>
                    !visible(event, i) ? null : (
                      <FeedItem key={event.id} event={event} agents={agents} client={client} onDelete={() => void act(() => client.uncommentTask(projeto, id, event.id))}>
                        {i === 0 && hiddenCount > 0 && (
                          <button type="button" className="tm-more" onClick={() => setExpanded(true)}>
                            <Icon d={ICON.chevron} size={11} /> Mostrar mais {hiddenCount} {hiddenCount === 1 ? "alteração" : "alterações"}
                          </button>
                        )}
                      </FeedItem>
                    ),
                  )
                : comments.map((event) => <FeedItem key={event.id} event={event} agents={agents} client={client} onDelete={() => void act(() => client.uncommentTask(projeto, id, event.id))} />)}
              <div ref={feedEnd} />
            </ol>
            <form
              className="tm-comment"
              onSubmit={(e) => {
                e.preventDefault();
                void sendComment();
              }}
            >
              <div className="tm-cmp">
                <textarea
                  value={comment}
                  onChange={(e) => setComment(e.target.value)}
                  onKeyDown={(e) => {
                    if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) {
                      e.preventDefault();
                      void sendComment();
                    } else if (e.key === "Escape" && !comment) {
                      e.currentTarget.blur();
                    }
                  }}
                  rows={1}
                  placeholder="Comentar… (Markdown, ⌘Enter envia)"
                  aria-label="Comentário"
                />
                <button type="submit" className="tm-send" disabled={!comment.trim() || sending} aria-label="Enviar comentário" title="Comentar (⌘Enter)">
                  <Icon d={KB.arrowUp} size={15} />
                </button>
              </div>
            </form>
          </aside>
        </div>
      </div>
    </div>
  );
}

/** O menu "…" do cabeçalho, embaixo do botão. */
function menuAt(button: HTMLElement, entries: () => MenuEntry[]) {
  const box = button.getBoundingClientRect();
  openContextMenu(new MouseEvent("contextmenu", { clientX: box.left, clientY: box.bottom + 4 }), entries);
}

/** Uma propriedade: o nome com o ícone à esquerda e o valor à direita. */
function Prop({ icon, name, children }: { icon: string; name: string; children: ReactNode }) {
  return (
    <div className="tm-prop">
      <span className="tm-prop-name">
        <Icon d={icon} size={16} />
        {name}
      </span>
      <div className="tm-prop-value">{children}</div>
    </div>
  );
}

/** Quem fez: o busto do agente, as iniciais de quem é gente, o raio da coluna Auto. */
function FeedAvatar({ quem, agents, client }: { quem: string; agents: Agent[]; client: CoreClient }) {
  if (quem === "Auto") {
    return (
      <span className="tm-av tm-av-sys">
        <Icon d={KB.lightning} size={15} />
      </span>
    );
  }
  const agent = agents.find((a) => a.name === quem || a.id === quem);
  if (agent) return <AgentAvatar agent={agent} client={client} size={26} radius={8} />;
  return <span className="tm-av tm-av-me">{quem.slice(0, 2).toUpperCase()}</span>;
}

function FeedItem({ event, agents, client, onDelete, children }: { event: TaskEvent; agents: Agent[]; client: CoreClient; onDelete: () => void; children?: ReactNode }) {
  const isComment = event.tipo === "comentario";
  return (
    <li className="tm-ev" data-kind={event.tipo}>
      <FeedAvatar quem={event.quem} agents={agents} client={client} />
      <div className="tm-ev-body">
        <div className="tm-ev-line">
          <b>{person(event.quem)}</b> <span>{sentence(event, agents)}</span>
        </div>
        {isComment && <div className="tm-ev-quote note-body" dangerouslySetInnerHTML={{ __html: renderNote(event.texto) }} />}
        <div className="tm-ev-when mono" title={when(event.ts)}>
          {ago(event.ts)}
          {isComment && event.quem === "Pedro" && (
            <button type="button" className="tm-ev-del" onClick={onDelete} aria-label="Apagar o comentário" title="Apagar">
              apagar
            </button>
          )}
        </div>
        {children}
      </div>
    </li>
  );
}

/**
 * v1.1.3: o calendário é nosso, não o do `<input type="date">`. O do WebKit, aberto pelo
 * `showPicker()` num campo escondido que nunca recebe o foco, não fechava ao clicar fora na
 * janela da MÊTIS (ao que tudo indica, ele só fecha quando o campo perde o foco). Aqui ele fecha ao escolher o dia, ao clicar
 * fora e no Esc (sem fechar o cartão junto), e sai em português e nas cores do tema.
 */
function DateField({ label, value, late, onChange }: { label: string; value: string; late?: boolean; onChange: (value: string) => void }) {
  const [open, setOpen] = useState(false);
  const box = useRef<HTMLSpanElement>(null);

  useEffect(() => {
    if (!open) return;
    const onDown = (event: PointerEvent) => {
      if (!box.current?.contains(event.target as Node)) setOpen(false);
    };
    // Na captura, antes do Esc do cartão, que desiste quando o evento chega com defaultPrevented.
    const onKey = (event: KeyboardEvent) => {
      if (event.key !== "Escape") return;
      event.preventDefault();
      setOpen(false);
    };
    document.addEventListener("pointerdown", onDown, true);
    window.addEventListener("keydown", onKey, true);
    return () => {
      document.removeEventListener("pointerdown", onDown, true);
      window.removeEventListener("keydown", onKey, true);
    };
  }, [open]);

  return (
    <span ref={box} className="tm-date" data-set={value ? "true" : undefined} data-late={late ? "true" : undefined}>
      <button
        type="button"
        className="tm-date-btn"
        aria-haspopup="dialog"
        aria-expanded={open}
        onClick={() => setOpen((was) => !was)}
        title={value ? `${label}: ${value.split("-").reverse().join("/")}` : `Escolher a data de ${label.toLowerCase()}`}
      >
        {value ? dayLabelShort(value) : label}
      </button>
      {open && (
        <Calendar
          label={label}
          value={value}
          onPick={(iso) => {
            setOpen(false);
            if (iso !== value) onChange(iso);
          }}
        />
      )}
      {value && (
        <button type="button" className="tm-x tm-date-x" onClick={() => onChange("")} aria-label={`Tirar a data de ${label.toLowerCase()}`} title="Tirar">
          <Icon d={ICON.close} size={10} />
        </button>
      )}
    </span>
  );
}

/** "2 dez" de uma data AAAA-MM-DD (com o ano, se não for o deste ano). */
const dayLabelShort = (iso: string) => {
  const [y, m, d] = iso.split("-").map(Number);
  if (!y || !m || !d) return dayMonth(iso);
  return `${d} ${MONTHS_SHORT[m - 1]}${y !== new Date().getFullYear() ? ` ${y}` : ""}`;
};

const MONTHS = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"];
const WEEKDAYS = ["D", "S", "T", "Q", "Q", "S", "S"];
const isoDay = (d: Date) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;

/** O mês da data (ou de hoje) em seis semanas fixas, de domingo a sábado, para a altura não pular. */
function Calendar({ label, value, onPick }: { label: string; value: string; onPick: (iso: string) => void }) {
  const today = isoDay(new Date());
  const [month, setMonth] = useState(() => {
    const [y, m] = (/^\d{4}-\d{2}-\d{2}$/.test(value) ? value : today).split("-").map(Number);
    return new Date(y, m - 1, 1);
  });
  const start = new Date(month.getFullYear(), month.getMonth(), 1 - month.getDay());
  const days = Array.from({ length: 42 }, (_, i) => new Date(start.getFullYear(), start.getMonth(), start.getDate() + i));
  const shift = (n: number) => setMonth((m) => new Date(m.getFullYear(), m.getMonth() + n, 1));
  return (
    <div className="tm-cal" role="dialog" aria-label={`Data de ${label.toLowerCase()}`}>
      <div className="tm-cal-head">
        <span className="tm-cal-title">
          {MONTHS[month.getMonth()]} de {month.getFullYear()}
        </span>
        <button type="button" className="tm-x" onClick={() => shift(-1)} aria-label="Mês anterior" title="Mês anterior">
          <Icon d={ICON.collapse} size={12} />
        </button>
        <button type="button" className="tm-x" onClick={() => shift(1)} aria-label="Próximo mês" title="Próximo mês">
          <Icon d={ICON.chevron} size={12} />
        </button>
      </div>
      <div className="tm-cal-grid">
        {WEEKDAYS.map((name, i) => (
          <span key={i} className="tm-cal-wd">
            {name}
          </span>
        ))}
        {days.map((day) => {
          const iso = isoDay(day);
          return (
            <button
              key={iso}
              type="button"
              className="tm-cal-day"
              data-out={day.getMonth() !== month.getMonth() ? "true" : undefined}
              data-today={iso === today ? "true" : undefined}
              aria-pressed={iso === value}
              aria-label={`${day.getDate()} de ${MONTHS[day.getMonth()]} de ${day.getFullYear()}`}
              onClick={() => onPick(iso)}
            >
              {day.getDate()}
            </button>
          );
        })}
      </div>
      <div className="tm-cal-foot">
        <button type="button" className="tm-ghost" onClick={() => onPick(today)}>
          Hoje
        </button>
      </div>
    </div>
  );
}
