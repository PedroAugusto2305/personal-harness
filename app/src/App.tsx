import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type CSSProperties, type DragEvent, type PointerEvent as ReactPointerEvent } from "react";
import { KindIcon } from "./components/KindIcon";
import { toDraft } from "./lib/agentDraft";
import { ICON, Icon } from "./icons";
import { AgentSprite, spriteState } from "./components/AgentSprite";
import type { BrainRequest } from "./components/BrainView";
import { BrowserView, type WebInfo } from "./components/BrowserView";
import { CoreVersionBanner } from "./components/Chrome";
import { UpdateCover } from "./components/UpdateCover";
import { blockersText } from "./lib/aplicar";
import { AppSidebar } from "./components/AppSidebar";
import { Confirm } from "./components/Confirm";
import { ApprovalCard } from "./components/ApprovalCard";
import { usePomodoro } from "./lib/pomodoro";
import { docTitle, type DocTab } from "./lib/docs";
import { Dock, moveDraft, type DockHandle } from "./components/Dock";
import "./components/terminals.css";
import "./components/chat.css";
import { warmMonaco } from "./lib/monaco";
import type { NewWorkspaceRequest } from "./components/ProjectDialogs";
import type { InspectorTab } from "./components/Inspector";
import type { KanbanRequest } from "./components/KanbanView";
import type { ProjetosRequest } from "./components/ProjetosView";
import type { PaletteItem } from "./components/Palette";
import type { SettingsSection } from "./components/Settings";
import type { LinkTarget } from "./components/SettingsLook";
import { Sidebar, type Selected } from "./components/Sidebar";
import { StatusBar } from "./components/StatusBar";
import { Tabs, type TabItem } from "./components/Tabs";
import { TerminalView, type Slot } from "./components/TerminalView";
import { MiniMap } from "./components/MiniMap";
import { ContextMenuHost } from "./components/ContextMenu";
import { TooltipHost } from "./ui/Tooltips";
import { setMenuActions, type MenuEntry } from "./lib/contextMenu";
import { artifactTitle, loadRecent, parseArtifactUrl, pushRecent, renameRecent, saveRecent, storedTitle, type RecentArtifact } from "./lib/artifacts";
import { useArtifacts } from "./lib/useArtifacts";

/** Como abrir um artefato: na worktree de `root`, ao lado da aba `beside`, sem trocar de tela (`quiet`). */
interface ArtifactOpen {
  root?: string;
  beside?: string;
  quiet?: boolean;
}
import { ARTIFACT_RELOAD, ArtifactView } from "./components/ArtifactView";
import { agentAction, agentJs, browser, describePick, normalizeUrl, onBrowserEvent, openExternal, STUDY_WEB_LABEL, type BrowserState, type DesignPick, type ForwardedKey } from "./lib/browser";
import { applyAppearance, applyTheme, BUILTIN_THEMES, customOf, loadAppearance, nextZoom, saveAppearance, setCustomThemes, themeKey, themeLabel, type Appearance } from "./lib/appearance";
import { appExecutable, appIdentity, CoreError, inTauri, onNativeNoticeClick, restartingCore, takePendingNotice, type CoreClient, type NewSessionOptions } from "./lib/core";
import { KIND_LABEL, STATUS_COLOR, fold, movedKeys, movedPath, shortPath } from "./lib/format";
import { tipoOf } from "./lib/agentType";
import type { Notice } from "./lib/inbox";
import { quotePaths, submit, terminals } from "./lib/terminals";
import { bindings, comboOf, hintFor, recorder } from "./lib/keymap";
import { dirtyDocs } from "./lib/editors";
import { markFirstScreen, markViewReady, markViewStart } from "./lib/perf";

/** Ações da janela que cedem a vez ao editor em foco (os atalhos de edição são dele). */
// v1.0.0: ⌘⇧K (comandos salvos) também: no Monaco e no CodeMirror ela apaga a linha. O ⌘K da
// paleta fica com a MÊTIS, mesmo dentro do editor (os atalhos de duas teclas do Monaco com ⌘K
// não chegam a ele; o principal deles, comentar, também está em ⌘/).
const EDITOR_KEYS = new Set(["dividir.direita", "dividir.baixo", "buscar", "barra", "comandos", "foco.esquerda", "foco.direita", "foco.cima", "foco.baixo", "web.recarregar", "web.voltar", "web.avancar"]);
import {
  dropZone,
  findLeaf,
  leafWithTab,
  leaves,
  measure,
  neighbor,
  parseLayout,
  prune,
  removeLeaf,
  replaceTab,
  setRatio,
  setTab,
  single,
  splitLeaf,
  visibleTabs,
  type Direction,
  type Layout,
  type PaneNode,
  type Rect,
  type Side,
} from "./lib/layout";
import type {
  Agent,
  BoardProject,
  DiffMode,
  GithubIssue,
  HistoryItem,
  KanbanTask,
  AutoSettings,
  Project,
  ReviewNote,
  SavedCommand,
  Session,
  SessionKind,
  TerminalTheme,
  ThemeName,
  View,
  Worktree,
  AppTheme,
  BrowserCommand,
  BrowserProfile,
} from "./types";
import { useHarness } from "./useHarness";
import { placeOf, useWorktrees, worktreeLabel, type Place } from "./useWorktrees";
import { lazyView, preloadInIdle } from "./ui/lazyView";

// Telas carregadas sob demanda (v1.9.0, docs/INTERFACE.md): fora do pacote inicial, baixadas na
// primeira vez que aparecem ou antes, com a janela ociosa depois de abrir (preloadInIdle).
const KanbanView = lazyView(() => import("./components/KanbanView").then((m) => m.KanbanView), { tela: "kanban" });
const TodayView = lazyView(() => import("./components/TodayView").then((m) => m.TodayView), { tela: "today" });
const BrainView = lazyView(() => import("./components/BrainView").then((m) => m.BrainView), { tela: "brain" });
const Settings = lazyView(() => import("./components/Settings").then((m) => m.Settings), { tela: "settings" });
const Agents = lazyView(() => import("./components/Agents").then((m) => m.Agents), { tela: "agents" });
const StudyView = lazyView(() => import("./components/StudyView").then((m) => m.StudyView), { tela: "study" });
const ConnectorsView = lazyView(() => import("./components/ConnectorsView").then((m) => m.ConnectorsView), { tela: "connectors" });
const AutomationsView = lazyView(() => import("./components/AutomationsView").then((m) => m.AutomationsView), { tela: "automations" });
const ArtifactsView = lazyView(() => import("./components/ArtifactsView").then((m) => m.ArtifactsView), { tela: "artifacts" });
const BoardsView = lazyView(() => import("./components/BoardsView").then((m) => m.BoardsView), { tela: "boards" });
const ProjetosView = lazyView(() => import("./components/ProjetosView").then((m) => m.ProjetosView), { tela: "projects" });
// Partes da tela de terminais que só aparecem quando pedidas: carregam sem o "Abrindo…".
const DocView = lazyView(() => import("./components/DocView").then((m) => m.DocView), { fallback: null });
const Inspector = lazyView(() => import("./components/Inspector").then((m) => m.Inspector), { fallback: null });
const Palette = lazyView(() => import("./components/Palette").then((m) => m.Palette), { fallback: null });
const HistoryPanel = lazyView(() => import("./components/HistoryPanel").then((m) => m.HistoryPanel), { fallback: null });
const AddProjectDialog = lazyView(() => import("./components/ProjectDialogs").then((m) => m.AddProjectDialog), { fallback: null });
const NewWorkspaceDialog = lazyView(() => import("./components/ProjectDialogs").then((m) => m.NewWorkspaceDialog), { fallback: null });

/** Ordem do carregamento antecipado: o mais usado primeiro. */
const PRELOAD = [Palette, DocView, Inspector, KanbanView, TodayView, BrainView, Settings, Agents, StudyView, ConnectorsView, AutomationsView, BoardsView, ProjetosView, HistoryPanel, AddProjectDialog, NewWorkspaceDialog].map((view) => view.preload);

function stored<T>(key: string, fallback: T): T {
  try {
    const raw = localStorage.getItem(key);
    if (raw == null) return fallback;
    return typeof fallback === "string" ? (raw as T) : (JSON.parse(raw) as T);
  } catch {
    return fallback;
  }
}

function remember(key: string, value: unknown) {
  try {
    localStorage.setItem(key, typeof value === "string" ? value : JSON.stringify(value));
  } catch {
    // armazenamento indisponível: só não lembra
  }
}

type PaletteMode = "all" | "files" | "jump" | "commands" | null;

/** Layouts salvos, um por worktree ("" = fora dos projetos); o que não confere é descartado. */
function storedLayouts(): Record<string, Layout> {
  const raw = stored<Record<string, unknown>>("harness.layouts", {});
  const out: Record<string, Layout> = {};
  for (const [place, value] of Object.entries(raw && typeof raw === "object" ? raw : {})) {
    const layout = parseLayout(value);
    if (layout) out[place] = layout;
  }
  return out;
}

/** Posição de um painel em porcentagem, com 1px de folga nas bordas de dentro (vira a divisória). */
function boxStyle(r: Rect): CSSProperties {
  const pct = (n: number) => `${(n * 100).toFixed(4)}%`;
  const inner = (edge: number) => (edge < 0.9999 ? " - 1px" : "");
  return {
    left: pct(r.x),
    top: pct(r.y),
    width: `calc(${pct(r.w)}${inner(r.x + r.w)})`,
    height: `calc(${pct(r.h)}${inner(r.y + r.h)})`,
  };
}

/** Arrasto de uma aba para um painel: onde está o ponteiro e o que soltar ali faria. */
interface TabDrag {
  key: string;
  x: number;
  y: number;
  target: { leaf: string; zone: Side | "center" } | null;
}

interface PendingDelete {
  project: Project;
  worktree: Worktree;
  force: boolean;
  reason: string | null;
  busyTerminals: string[];
}

/** O que está debaixo do ponto: um terminal (id), a barra de entrada ("dock") ou nada. */
function dropTargetAt(x: number, y: number): string | null {
  const el = document.elementFromPoint(x, y);
  return el?.closest<HTMLElement>("[data-drop]")?.dataset.drop ?? null;
}

const errorText = (cause: unknown) => (cause instanceof Error ? cause.message : String(cause));


/** F2: a MÊTIS nativa está aberta e é a dona do navegador dos agentes (GET /navegador/dono). */
async function nativeOwnsBrowser(client: { browserOwner: () => Promise<{ dono: string }> } | null | undefined): Promise<boolean> {
  if (!client) return false;
  try {
    return (await client.browserOwner()).dono === "nativa";
  } catch {
    return false; // núcleo de antes da F2: a MÊTIS atual atende, como sempre
  }
}

export default function App() {
  const harness = useHarness();
  const [pomodoroToast, setPomodoroToast] = useState<string | null>(null);
  const pomodoro = usePomodoro(harness.client, setPomodoroToast);
  const wt = useWorktrees(harness.client, harness.projects, harness.worktreesTick);
  // v1.9.0: a MÊTIS abre no Início (o protótipo aprovado); os terminais seguem montados por baixo.
  const [view, setView] = useState<View>("today");
  /** v1.9.0: pedido de abrir o formulário de agente novo (o + da Equipe na barra lateral). */
  const [agentsRequest, setAgentsRequest] = useState<{ id: number; novo?: boolean } | null>(null);
  // Régua de desempenho (lib/perf.ts): a troca de tela começa a contar no render que a vê.
  const measuredView = useRef<View>(view);
  if (measuredView.current !== view) {
    measuredView.current = view;
    markViewStart(view);
  }
  useEffect(() => markFirstScreen(), []);
  // As telas sob demanda avisam a régua quando montam (ui/lazyView.tsx); a de terminais, aqui.
  useEffect(() => {
    if (view === "term") markViewReady(view);
  }, [view]);
  // Com a janela aberta e ociosa, baixa o código das outras telas (a troca fica instantânea).
  useEffect(() => preloadInIdle(PRELOAD), []);
  const [section, setSection] = useState<SettingsSection>("contas");
  const [folder, setFolder] = useState<string>(() => stored("harness.folder", "~"));
  const [selected, setSelected] = useState<Selected | null>(() => stored<Selected | null>("harness.selected", null));
  /** v0.9.9: os diálogos de projeto. `back`: veio do Novo workspace e volta para ele. */
  const [projectDialog, setProjectDialog] = useState<{ kind: "add"; back?: boolean } | { kind: "workspace"; project: string | null } | null>(null);
  const [theme, setTheme] = useState<ThemeName>(() => {
    // O tema do núcleo em uso fica guardado aqui também: a tela abre já com ele, antes da lista chegar.
    const saved = stored<AppTheme | null>("harness.themeCustom", null);
    if (saved) setCustomThemes([saved]);
    return stored<ThemeName>("harness.theme", "dracula");
  });
  /** v0.9.8: temas feitos por prompt ou importados (~/.harness/temas). */
  const [appThemes, setAppThemes] = useState<AppTheme[]>([]);
  const [appearance, setAppearance] = useState<Appearance>(loadAppearance);
  /** Perfis do navegador e o perfil das abas novas. */
  const [profiles, setProfiles] = useState<BrowserProfile[]>([{ id: "padrao", nome: "Padrão", identificador: null }]);
  const [defaultProfile, setDefaultProfile] = useState<string>(() => stored("harness.web.perfil", "padrao"));
  /** v0.9.8: o perfil da MÊTIS em uso (só aparece na barra quando não é o principal). */
  const [profileName, setProfileName] = useState<string | null>(null);
  /** ⌘ + clique num link do terminal: na MÊTIS ou no navegador do Mac (⇧ troca). */
  /** Nome da worktree na tela: o apelido da barra lateral (v0.9.8) ou o branch. */
  const wtName = (worktree: Parameters<typeof worktreeLabel>[0]) => harness.sidebar.nomes[worktree.path] || worktreeLabel(worktree);
  /** v0.9.8: "Claude a 86%" quando a conta do terminal passou de 80% na janela de 5 h e a outra CLI tem folga. */
  const quotaHint = (session: Session): string | null => {
    if (session.kind !== "claude" && session.kind !== "codex") return null;
    const used = (provider: "claude" | "codex", account?: string | null) =>
      harness.usage[provider]?.[account || harness.accounts[provider].active]?.five_hour?.used_pct ?? null;
    const mine = used(session.kind, session.account);
    if (mine == null || mine < 80) return null;
    const other = session.kind === "claude" ? "codex" : "claude";
    const theirs = used(other);
    if (theirs != null && theirs >= 80) return null;
    return `${session.kind === "claude" ? "Claude" : "Codex"} a ${Math.round(mine)}%`;
  };
  const [linkTarget, setLinkTarget] = useState<LinkTarget>(() => stored<LinkTarget>("harness.web.links", "metis"));
  const [language, setLanguage] = useState<string>(() => stored("harness.voice.language", "pt"));
  /** v0.9.3: a divisão da tela de cada worktree ("" = fora dos projetos), salva entre aberturas. */
  const [layouts, setLayouts] = useState<Record<string, Layout>>(storedLayouts);
  /** O terminal flutuante tem o foco (por cima da divisão). */
  const [floatFocused, setFloatFocused] = useState(false);
  /** Abas na ordem em que tiveram o foco, mais recente primeiro (⌘J). */
  const [recents, setRecents] = useState<string[]>(() => stored<string[]>("harness.recents", []));
  const [tabDrag, setTabDrag] = useState<TabDrag | null>(null);
  const [resizing, setResizing] = useState(false);
  /** ⌘F: qual terminal abre a busca, e um contador para abrir de novo. */
  const [searchSignal, setSearchSignal] = useState<{ id: string; n: number } | null>(null);
  /** v1.2.0: ⌘⇧T alterna conversa e terminal no painel de agente em foco. */
  const [viewSignal, setViewSignal] = useState<{ id: string; n: number } | null>(null);
  /** Tema do terminal (v0.9.3, importado do Ghostty); null = as cores do tema da MÊTIS. */
  const [termTheme, setTermTheme] = useState<TerminalTheme | null>(() => stored<TerminalTheme | null>("harness.termTheme", null));
  const [floatOpen, setFloatOpen] = useState(false);
  const [palette, setPalette] = useState<PaletteMode>(null);
  const [paletteFiles, setPaletteFiles] = useState<string[]>([]);
  const [drop, setDrop] = useState<string | null>(null);
  const [docs, setDocs] = useState<DocTab[]>([]);
  const docsRef = useRef(docs);
  docsRef.current = docs;
  const [inspectorOpen, setInspectorOpen] = useState<boolean>(() => stored("harness.inspector.open", true));
  const [inspectorTab, setInspectorTab] = useState<InspectorTab>(() => stored<InspectorTab>("harness.inspector.tab", "changes"));
  const [notes, setNotes] = useState<Record<string, ReviewNote[]>>(() => stored("harness.notes", {}));
  const [gitTick, setGitTick] = useState(0);
  const [pendingDelete, setPendingDelete] = useState<PendingDelete | null>(null);
  const [deleting, setDeleting] = useState(false);
  const [toast, setToast] = useState<string | null>(null);
  const [webInfo, setWebInfo] = useState<Record<string, WebInfo>>({});
  /** Para onde a barra de entrada manda quando o foco está numa aba que não é terminal. */
  const [dockOverride, setDockOverride] = useState<string | null>(null);
  /** Pedidos para as telas do Brain e do kanban (abrir nota, buscar, abrir tarefas de um projeto). */
  const [brainRequest, setBrainRequest] = useState<BrainRequest | null>(null);
  const [kanbanRequest, setKanbanRequest] = useState<KanbanRequest | null>(null);
  const [projetosRequest, setProjetosRequest] = useState<ProjetosRequest | null>(null);
  const [boardNames, setBoardNames] = useState<string[]>([]);
  const [urlFocusTick, setUrlFocusTick] = useState(0);
  /** v0.9.2: o menu do sino e o painel "Retomar uma conversa". */
  const [bellOpen, setBellOpen] = useState(false);
  const [historyOpen, setHistoryOpen] = useState(false);
  /**
   * v0.9.9: cada terminal de agente tem a sua barra dentro do painel (mockup). Quem pede
   * "escreva na barra" fala com este repassador, que acha a barra do terminal certo (o em
   * foco, ou o pedido por dockOverride); terminal sem barra (shell) recebe a colagem direto.
   */
  const docks = useRef(new Map<string, DockHandle>());
  const dock = useMemo(() => {
    const target = () => live.current.dockTargetId;
    const handle = () => docks.current.get(target() ?? "") ?? null;
    const fallback = (text: string) => {
      const id = target();
      const term = id ? terminals.get(id) : undefined;
      if (term) {
        term.paste(text);
        term.focusTerminal();
      } else setToast("Abra um terminal do Claude ou do Codex: o texto vai para a barra dele.");
    };
    // Sem barra (shell, ou agente encerrado, que não mostra a barra), o foco vai direto ao
    // terminal: o `focus` dele, num agente, mandaria de volta para cá, sem fim (v1.1.1).
    const proxy: DockHandle = {
      insert: (text) => (handle() ? handle()!.insert(text) : fallback(text)),
      type: (text) => (handle() ? handle()!.type(text) : fallback(text)),
      focus: () => (handle() ? handle()!.focus() : terminals.get(target() ?? "")?.focusTerminal()),
      toggleVoice: () => handle()?.toggleVoice(),
      attach: (files) => handle()?.attach(files),
      attachPaths: (paths) => (handle() ? handle()!.attachPaths(paths) : fallback(quotePaths(paths))),
    };
    return { current: proxy };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  const lastTerm = useRef<string | null>(null);

  // v0.9.9: o editor de código (Monaco) carrega em segundo plano para abrir na hora.
  useEffect(() => {
    if (harness.client) warmMonaco();
  }, [harness.client]);

  // v1.0.0: antes dos efeitos dos filhos (o React roda os deles primeiro). Com useEffect, o
  // Monaco e o terminal liam as cores do tema anterior e ficavam sempre uma troca atrás.
  useLayoutEffect(() => {
    applyTheme(theme);
    remember("harness.theme", theme);
    remember("harness.themeCustom", customOf(theme));
  }, [theme, appThemes]);
  // F1 (MÊTIS nativa): o tema escolhido mora também no núcleo (o ajuste `tema`), para o app em Swift
  // mostrar o mesmo. Trocado do outro lado, esta janela segue; trocado aqui, o núcleo fica sabendo.
  const coreTheme = harness.prefs?.tema;
  const themeSync = useRef<{ core?: string; theme?: string }>({});
  useEffect(() => {
    if (!harness.client || coreTheme === undefined) return; // núcleo de antes da F1: só a tela
    const sync = themeSync.current;
    if (coreTheme !== sync.core) {
      sync.core = coreTheme;
      if (coreTheme) {
        sync.theme = coreTheme;
        if (coreTheme !== theme) setTheme(coreTheme as ThemeName);
        return;
      }
    }
    if (theme !== sync.theme && theme !== coreTheme) {
      sync.core = theme;
      void harness.client.savePrefs({ tema: theme }).catch(() => undefined);
    }
    sync.theme = theme;
  }, [theme, coreTheme, harness.client]);
  // F2 (MÊTIS nativa): o tema do terminal também mora no núcleo (o ajuste `tema_terminal`), do mesmo
  // jeito que o tema da janela: trocado do outro lado, esta janela segue; trocado aqui, o núcleo fica sabendo.
  const coreTermTheme = harness.prefs?.tema_terminal;
  const termThemeSync = useRef<{ core?: string; mine?: string }>({});
  useEffect(() => {
    if (!harness.client || coreTermTheme === undefined) return; // núcleo de antes da F2: só a tela
    const sync = termThemeSync.current;
    const core = JSON.stringify(coreTermTheme ?? null);
    const mine = JSON.stringify(termTheme ?? null);
    if (core !== sync.core) {
      sync.core = core;
      if (sync.mine !== undefined || coreTermTheme) {
        sync.mine = core;
        if (core !== mine) setTermTheme(coreTermTheme ?? null);
        return;
      }
    }
    if (mine !== sync.mine && mine !== core) {
      sync.core = mine;
      void harness.client.savePrefs({ tema_terminal: termTheme ?? null }).catch(() => undefined);
    }
    sync.mine = mine;
  }, [termTheme, coreTermTheme, harness.client]);
  useEffect(() => {
    applyAppearance(appearance, inTauri());
    saveAppearance(appearance);
  }, [appearance]);
  useEffect(() => remember("harness.web.perfil", defaultProfile), [defaultProfile]);
  useEffect(() => remember("harness.web.links", linkTarget), [linkTarget]);
  useEffect(() => remember("harness.folder", folder), [folder]);
  useEffect(() => remember("harness.selected", selected), [selected]);
  useEffect(() => remember("harness.voice.language", language), [language]);
  useEffect(() => remember("harness.inspector.open", inspectorOpen), [inspectorOpen]);
  useEffect(() => remember("harness.inspector.tab", inspectorTab), [inspectorTab]);
  useEffect(() => remember("harness.notes", notes), [notes]);
  useEffect(() => remember("harness.layouts", layouts), [layouts]);
  useEffect(() => remember("harness.recents", recents), [recents]);
  // v1.9.0: depois de `metis projetos migrar`, o que a janela guardou pelo caminho antigo (notas de
  // revisão, divisão da tela de cada worktree, pasta atual e recentes) passa para o caminho novo.
  useEffect(() => {
    const client = harness.client;
    if (!client) return;
    let alive = true;
    client
      .folders()
      .then(({ migradas }) => {
        if (!alive || !Object.keys(migradas).length) return;
        setNotes((all) => movedKeys(all, migradas) ?? all);
        setLayouts((all) => movedKeys(all, migradas) ?? all);
        setFolder((current) => movedPath(current, migradas));
        setRecents((list) => (list.some((p) => movedPath(p, migradas) !== p) ? [...new Set(list.map((p) => movedPath(p, migradas)))] : list));
      })
      .catch(() => {});
    return () => {
      alive = false;
    };
  }, [harness.client]);
  useEffect(() => {
    remember("harness.termTheme", termTheme);
    // O fundo em volta do terminal (a margem do term-host) acompanha o tema do terminal.
    const root = document.documentElement;
    if (termTheme?.cores.background) root.style.setProperty("--term", termTheme.cores.background);
    else root.style.removeProperty("--term");
  }, [termTheme]);
  useEffect(() => {
    if (!toast) return;
    const timer = window.setTimeout(() => setToast(null), 6000);
    return () => window.clearTimeout(timer);
  }, [toast]);

  const placeFor = useCallback((path: string) => placeOf(path, harness.projects, wt.byProject), [harness.projects, wt.byProject]);
  const tabs = useMemo(() => harness.sessions.filter((s) => s.tag !== "float"), [harness.sessions]);
  const floatSession = harness.sessions.find((s) => s.tag === "float") ?? null;
  const tabKeys = [...tabs.map((s) => s.id), ...docs.map((d) => d.key)];
  const tabKeyList = tabKeys.join(",");

  // --- divisão da tela por worktree (v0.9.3) ------------------------------------------

  /** A worktree em que se está: a escolhida na barra lateral ("" = fora dos projetos). */
  const placeKey = selected?.path ?? "";
  const placeKeyOf = (cwd: string) => placeFor(cwd)?.worktree.path ?? "";
  /** A worktree de uma aba (é na tela dela que a aba aparece); null = aba desconhecida. */
  const tabPlace = (key: string): string | null => {
    const session = harness.sessions.find((s) => s.id === key);
    if (session) return placeKeyOf(session.cwd);
    const doc = docs.find((d) => d.key === key);
    if (doc) return doc.root ? placeKeyOf(doc.root) : "";
    return null;
  };
  /** A aba mais nova de uma worktree que não esteja na lista. */
  const newestIn = (place: string, except?: Set<string>) =>
    [...tabKeys].reverse().find((k) => !except?.has(k) && tabPlace(k) === place) ?? null;
  /**
   * A divisão de uma worktree; a que nunca foi mexida mostra a aba mais nova dela num
   * painel só (id fixo, para o foco e o React não se perderem a cada desenho).
   */
  const layoutOf = (place: string, all: Record<string, Layout> = layouts): Layout => {
    const saved = all[place];
    if (saved) return saved;
    const id = `base:${place}`;
    return { root: { t: "leaf", id, tab: newestIn(place) }, focus: id };
  };
  const updateLayout = (place: string, change: (layout: Layout) => Layout) =>
    setLayouts((all) => {
      const before = layoutOf(place, all);
      const after = change(before);
      return after === before && all[place] ? all : { ...all, [place]: after };
    });

  const current = layoutOf(placeKey);
  const { rects, dividers } = useMemo(() => measure(current.root), [current.root]);
  const tiled = rects.size > 1;
  const focusLeaf = findLeaf(current.root, current.focus) ?? leaves(current.root)[0];

  /** Abas que não somem da divisão enquanto trocam (agente reiniciando: a antiga fecha antes da nova chegar). */
  const keepTabs = useRef(new Set<string>());

  // Aba fechada sai da divisão de todas as worktrees: o painel dela some (a vizinha cresce);
  // o último painel fica, com a aba mais nova da worktree ou vazio. Só depois de o núcleo
  // mandar a lista: antes disso, aba que falta não é aba fechada.
  // A2: reiniciando o núcleo, as sessões fecham e voltam com o mesmo id: a divisão fica como está.
  useEffect(() => {
    if (!harness.hydrated || restartingCore()) return;
    const keys = new Set(tabKeys);
    const exists = (k: string) => keys.has(k) || keepTabs.current.has(k);
    setLayouts((all) => {
      let changed = false;
      const next: Record<string, Layout> = {};
      for (const [place, layout] of Object.entries(all)) {
        const after = prune(layout, exists, () => newestIn(place, new Set(visibleTabs(layout.root))));
        next[place] = after;
        if (after !== layout) changed = true;
      }
      return changed ? next : all;
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tabKeyList, harness.hydrated]);

  useEffect(() => {
    if (!floatSession && floatOpen) setFloatOpen(false);
  }, [floatSession, floatOpen]);

  useEffect(() => {
    if (floatFocused && !floatOpen) setFloatFocused(false);
  }, [floatFocused, floatOpen]);

  // A worktree escolhida pode sumir (apagada por fora); volta para a pasta principal do projeto.
  useEffect(() => {
    if (!selected) return;
    const list = wt.byProject[selected.project];
    if (harness.projects.length && !harness.projects.some((p) => p.id === selected.project)) setSelected(null);
    else if (list && list.length && !list.some((w) => w.path === selected.path)) setSelected({ project: selected.project, path: list[0].path });
  }, [selected, wt.byProject, harness.projects]);

  const focusedKey = floatFocused && floatOpen && floatSession ? floatSession.id : focusLeaf.tab;
  const focusedSession = harness.sessions.find((s) => s.id === focusedKey) ?? null;
  useEffect(() => {
    if (focusedKey) setRecents((list) => (list[0] === focusedKey ? list : [focusedKey, ...list.filter((k) => k !== focusedKey)].slice(0, 40)));
  }, [focusedKey]);
  const focusedDoc = docs.find((d) => d.key === focusedKey) ?? null;
  if (focusedSession) lastTerm.current = focusedSession.id;
  // O último terminal usado só vale se for desta worktree: a barra nunca escreve num terminal fora da tela.
  const dockTarget =
    focusedSession ??
    harness.sessions.find((s) => s.id === dockOverride) ??
    harness.sessions.find((s) => s.id === lastTerm.current && placeKeyOf(s.cwd) === placeKey) ??
    null;
  const ready = harness.connection === "online" && harness.client !== null;

  const selectedPlace: Place | null = useMemo(() => {
    if (!selected) return null;
    const project = harness.projects.find((p) => p.id === selected.project);
    const worktree = wt.byProject[selected.project]?.find((w) => w.path === selected.path);
    return project && worktree ? { project, worktree } : null;
  }, [selected, harness.projects, wt.byProject]);
  const contextPlace: Place | null =
    (focusedSession && placeFor(focusedSession.cwd)) || (focusedDoc && placeFor(focusedDoc.root)) || selectedPlace;
  const contextNotes = contextPlace ? (notes[contextPlace.worktree.path] ?? []) : [];

  const agentById = (id: string | null) => (id ? (harness.agents.find((a) => a.id === id) ?? null) : null);
  const accountName = (session: Session): string | null => {
    if (session.kind === "shell" || !session.account) return null;
    const entry = harness.accounts[session.kind];
    if (entry.accounts.length < 2) return null; // com uma conta só, o nome é ruído
    return entry.accounts.find((a) => a.id === session.account)?.name ?? session.account;
  };
  const sessionGlyph = (session: Session, size = 14) => {
    const agent = agentById(session.agent);
    return agent ? (
      <AgentSprite agent={agent} client={harness.client} size={size} state={spriteState(session)} />
    ) : (
      <KindIcon kind={session.kind} />
    );
  };

  // --- ações -------------------------------------------------------------

  /** Vai para a tela de outra worktree ("" = fora dos projetos). */
  const goToPlace = (path: string) => {
    if (!path) return setSelected(null);
    const place = placeFor(path);
    if (place) setSelected({ project: place.project.id, path: place.worktree.path });
  };

  /**
   * Mostra a aba: na tela da worktree dela (troca de worktree se precisar); se ela já está
   * num painel, foca o painel; senão, ocupa o painel em foco. `place` vale quando a aba
   * acabou de nascer e ainda não está na lista.
   */
  const select = (key: string, place?: string) => {
    setView("term");
    if (floatSession?.id === key) {
      setFloatOpen(true);
      setFloatFocused(true);
      return;
    }
    setFloatFocused(false);
    const where = place ?? tabPlace(key) ?? placeKey;
    if (where !== placeKey) goToPlace(where);
    updateLayout(where, (layout) => {
      const there = leafWithTab(layout.root, key);
      if (there) return there.id === layout.focus ? layout : { ...layout, focus: there.id };
      return { ...layout, root: setTab(layout.root, layout.focus, key) };
    });
  };

  const focusLeafId = (leafId: string) => {
    setFloatFocused(false);
    updateLayout(placeKey, (layout) => (layout.focus === leafId ? layout : { ...layout, focus: leafId }));
  };

  /** Parte o painel em foco; o novo lado ganha a aba mais nova desta worktree que não está na tela (ou fica vazio). */
  const splitFocused = (side: Side) => {
    setView("term");
    setFloatFocused(false);
    updateLayout(placeKey, (layout) => {
      const next = newestIn(placeKey, new Set(visibleTabs(layout.root)));
      const { root, created } = splitLeaf(layout.root, layout.focus, side, next);
      return { root, focus: created };
    });
  };

  /** Tira o painel da divisão (a aba continua aberta); o foco vai para o vizinho. */
  const closePane = (leafId = current.focus) =>
    updateLayout(placeKey, (layout) => {
      const root = removeLeaf(layout.root, leafId);
      if (!root) return layout;
      const near = (["left", "right", "top", "bottom"] as Direction[]).map((d) => neighbor(layout.root, leafId, d)).find((id) => id && findLeaf(root, id));
      const focus = layout.focus !== leafId && findLeaf(root, layout.focus) ? layout.focus : (near ?? leaves(root)[0].id);
      return { root, focus };
    });

  /** Um painel só, com a aba em foco. */
  const joinAll = () => updateLayout(placeKey, (layout) => (layout.root.t === "leaf" ? layout : single(focusLeaf.tab)));

  const focusNeighbor = (dir: Direction) => {
    const id = neighbor(current.root, current.focus, dir);
    if (id) focusLeafId(id);
    return !!id;
  };

  /** Aba arrastada e solta num painel: no meio, ocupa o painel; numa borda, divide ali. */
  const dropTab = (key: string, leafId: string, zone: Side | "center") => {
    const place = tabPlace(key);
    if (place !== null && place !== placeKey) {
      setToast("Essa aba é de outra worktree: ela aparece na divisão de lá.");
      return;
    }
    setFloatFocused(false);
    updateLayout(placeKey, (layout) => {
      const own = leafWithTab(layout.root, key);
      if (own?.id === leafId) return { ...layout, focus: leafId };
      if (zone === "center") return { root: setTab(layout.root, leafId, key), focus: leafId };
      // Saindo de outro painel, aquele painel sai junto (em vez de ficar vazio).
      const base = own ? (removeLeaf(layout.root, own.id) ?? layout.root) : layout.root;
      if (!findLeaf(base, leafId)) return layout;
      const { root, created } = splitLeaf(base, leafId, zone, key);
      return { root, focus: created };
    });
  };

  const cwdNow = () => selectedPlace?.worktree.path ?? (folder.trim() || "~");

  const create = async (kind: SessionKind, options: NewSessionOptions & { cwd?: string | null } = {}) => {
    const { cwd, ...rest } = options;
    const session = await harness.create(kind, cwd === null ? "" : (cwd ?? cwdNow()), rest);
    if (session) select(session.id, placeKeyOf(session.cwd));
    return session;
  };

  const launchAgent = (agent: Agent) => {
    setView("term");
    // Agente com pasta própria (os do Brain) abre nela; os de código, na worktree escolhida.
    // Outra CLI (v0.9.8) roda num terminal comum, com o comando do agente.
    void create(agent.cli === "outra" ? "shell" : agent.cli, { agent: agent.id, cwd: agent.folder ? null : cwdNow() });
  };

  /** v1.5.0: a conversa que o painel do agente na aba Estudo mostra ao abrir (pedida pela tela de Agentes). */
  const [studyPeek, setStudyPeek] = useState<string | null>(null);

  /** v1.5.0: pela tela de Agentes, o agente de estudo abre uma conversa de estudo com ele, no painel do
   * Estudo (o mesmo jeito do "Conversar com" do Estudo); o de trabalho continua abrindo em Terminais. */
  const launchFromAgents = async (agent: Agent) => {
    if (tipoOf(agent) !== "estudo") return launchAgent(agent);
    const client = harness.client;
    if (!client) return;
    setView("study");
    try {
      const session = await client.studySession("conversa", undefined, undefined, agent.id);
      harness.adopt(session);
      setStudyPeek(session.id);
    } catch (cause) {
      setToast(cause instanceof Error ? cause.message : String(cause));
    }
  };

  /** v1.5.0: a sessão já aberta fica onde nasceu: a conversa de estudo no Estudo, o resto em Terminais
   * (trocar o tipo do agente não move o terminal aberto). */
  const openFromAgents = (id: string) => {
    const session = harness.sessions.find((s) => s.id === id);
    if (session?.tag === "estudo" && session.status !== "exited") {
      setStudyPeek(id);
      setView("study");
      return;
    }
    setView("term");
    select(id);
  };

  const sessionsRef = useRef(harness.sessions);
  sessionsRef.current = harness.sessions;

  /** Espera a CLI ficar pronta para receber texto (o Claude avisa pelo hook; o Codex, só tempo). */
  const whenReady = (id: string, timeoutMs = 25000) =>
    new Promise<boolean>((resolve) => {
      const started = Date.now();
      const timer = window.setInterval(() => {
        const session = sessionsRef.current.find((s) => s.id === id);
        const elapsed = Date.now() - started;
        const ok = !!session && terminals.has(id) && (session.kind === "claude" ? session.status === "waiting" : elapsed > 4000);
        if (ok || !session || elapsed > timeoutMs) {
          window.clearInterval(timer);
          resolve(ok);
        }
      }, 300);
    });

  /** O agente da worktree: o terminal em foco, o último usado ou o mais novo; senão abre um Claude. */
  const agentSessionIn = async (place: Place): Promise<Session | null> => {
    const inside = tabs.filter((s) => s.kind !== "shell" && s.status !== "exited" && placeFor(s.cwd)?.worktree.path === place.worktree.path);
    const found =
      inside.find((s) => s.id === focusedKey) ?? inside.find((s) => s.id === lastTerm.current) ?? inside[inside.length - 1] ?? null;
    if (found) return found;
    // O agente do git dos Ajustes (v0.9.6) abre quando não há nenhum na worktree.
    const kind = harness.prefs?.agente_git ?? "claude";
    setToast(`Abrindo o ${KIND_LABEL[kind]} nesta worktree…`);
    const session = await create(kind, { cwd: place.worktree.path });
    if (!session) return null;
    await whenReady(session.id);
    return session;
  };

  const askCommit = async (staged: number) => {
    if (!contextPlace) return;
    // As receitas vêm de Ajustes → Git (v0.9.6); sem núcleo novo, os textos de antes.
    const prompt = staged
      ? (harness.prefs?.receita_commit_marcado ??
        "Escreva a mensagem e faça o commit só das mudanças já marcadas nesta worktree (git diff --cached), no padrão das mensagens recentes (git log -5 --oneline). Não marque nem desmarque outros arquivos.")
      : (harness.prefs?.receita_commit ??
        "Veja as mudanças desta worktree (git status e git diff), marque o que faz parte do mesmo trabalho e faça o commit com uma mensagem no padrão das mensagens recentes (git log -5 --oneline). Se houver mais de um assunto, me pergunte antes.");
    const session = await agentSessionIn(contextPlace);
    if (!session) return;
    select(session.id);
    void submit(session.id, prompt);
  };

  const sendNotes = async () => {
    if (!contextPlace || !contextNotes.length) return;
    const branch = worktreeLabel(contextPlace.worktree);
    const text = [
      `Notas da revisão do diff (${branch}):`,
      ...contextNotes.map((n) => `- ${n.file}:${n.line} — ${n.text}${n.code ? `\n  linha: ${n.code}` : ""}`),
      "Ajuste o código conforme cada nota e me diga o que mudou.",
    ].join("\n");
    const session = await agentSessionIn(contextPlace);
    if (!session) return;
    select(session.id);
    // Vai para a barra de entrada, para revisar antes de mandar.
    window.setTimeout(() => dock.current?.insert(text), 50);
  };

  const addNote = (root: string, note: Omit<ReviewNote, "id">) =>
    setNotes((all) => ({ ...all, [root]: [...(all[root] ?? []), { ...note, id: `${Date.now()}-${Math.random().toString(36).slice(2, 7)}` }] }));
  const removeNote = (root: string, id: string) => setNotes((all) => ({ ...all, [root]: (all[root] ?? []).filter((n) => n.id !== id) }));

  const openDoc = (doc: Omit<DocTab, "key">) => {
    // Comparar com uma ref é outra aba (dá para ter o diff normal e o contra o main lado a lado).
    const key = `doc:${doc.type}:${doc.root}:${doc.path}${doc.mode === "ref" && doc.ref ? `@${doc.ref}` : ""}`;
    setDocs((all) =>
      all.some((d) => d.key === key)
        ? // Pedida de novo com outro modo: a aba segue o pedido (e o arquivo pode ter deixado de
          // ser não rastreado, depois de marcado).
          doc.mode
          ? all.map((d) => (d.key === key ? { ...d, mode: doc.mode, ref: doc.ref, untracked: doc.untracked, seq: (d.seq ?? 0) + 1 } : d))
          : all
        : [...all, { ...doc, key }],
    );
    select(key, doc.root ? placeKeyOf(doc.root) : "");
  };
  const openDiff = (file: { path: string; untracked?: boolean }, options: { mode?: DiffMode; ref?: string } = {}) => {
    if (contextPlace) openDoc({ type: "diff", root: contextPlace.worktree.path, path: file.path, untracked: file.untracked, ...options });
  };
  /** Nota do Brain para editar numa aba ao lado dos terminais (na tela da worktree em uso). */
  const openNoteTab = (path: string) => openDoc({ type: "note", root: contextPlace?.worktree.path ?? "", path });
  const openConflict = (path: string) => {
    if (contextPlace) openDoc({ type: "conflict", root: contextPlace.worktree.path, path });
  };
  /** Pedido ao agente da worktree em foco (abre um, se não houver), mandado na hora. */
  const askAgent = async (prompt: string, root = contextPlace?.worktree.path) => {
    const place = root ? placeFor(root) : null;
    if (!place) return setToast("Escolha uma worktree para pedir ao agente.");
    const session = await agentSessionIn(place);
    if (!session) return;
    select(session.id);
    void submit(session.id, prompt);
  };
  const openFile = (path: string, root = contextPlace?.worktree.path) => {
    if (root) openDoc({ type: "file", root, path });
  };
  /** v1.2.0: arquivo citado na conversa de um agente. Dentro da worktree dele, abre ao lado do
   *  agente; fora dela (um print em /tmp, uma imagem em ~/Downloads), pela pasta do arquivo. */
  const openChatFile = (path: string, cwd: string) => {
    const root = (placeFor(cwd)?.worktree.path ?? cwd).replace(/\/$/, "");
    if (root && path.startsWith(`${root}/`)) return openDoc({ type: "file", root, path: path.slice(root.length + 1) });
    const cut = path.lastIndexOf("/");
    openDoc({ type: "file", root: path.slice(0, cut) || "/", path: path.slice(cut + 1) });
  };

  const webCount = useRef(0);

  /** v1.15.0: artefatos abertos (o /artifacts do Claude Code lista os seus; ⌃] reabre o último). */
  const [recentArtifacts, setRecentArtifacts] = useState<RecentArtifact[]>(loadRecent);
  useEffect(() => saveRecent(recentArtifacts), [recentArtifacts]);
  // O título da página do artefato vira o nome dele na lista de recentes.
  useEffect(() => {
    for (const doc of docs) {
      if (doc.type !== "artifact" || !doc.label) continue;
      const id = parseArtifactUrl(doc.path)?.id;
      const title = artifactTitle(webInfo[doc.label]?.title);
      if (id) setRecentArtifacts((list) => renameRecent(list, id, title));
    }
  }, [docs, webInfo]);
  /**
   * Visualizador de artefatos (v1.15.0): o link de artefato do Claude abre numa aba própria, ao
   * lado dos terminais da worktree. O mesmo artefato já aberto ganha o foco, sem aba repetida.
   */
  const openArtifact = (url: string, options: ArtifactOpen = {}): string | null => {
    const artifact = parseArtifactUrl(url);
    if (!artifact) return null;
    setRecentArtifacts((list) => pushRecent(list, { id: artifact.id, url: artifact.url, title: "Artefato", at: Date.now() }));
    const open = docsRef.current.find((d) => d.type === "artifact" && parseArtifactUrl(d.path)?.id === artifact.id);
    if (open?.label) {
      showArtifact(open.key, open.root ? placeKeyOf(open.root) : "", options);
      return open.label;
    }
    const root = options.root ?? contextPlace?.worktree.path ?? "";
    webCount.current += 1;
    const label = `artifact-${Date.now().toString(36)}${webCount.current}`;
    const key = `doc:artifact:${label}`;
    setDocs((all) => [...all, { key, type: "artifact", root, path: artifact.url, label }]);
    setWebInfo((all) => ({ ...all, [label]: { url: artifact.url, title: null, loading: true, design: false } }));
    showArtifact(key, root ? placeKeyOf(root) : "", options);
    return label;
  };

  /**
   * O artefato aparece num painel à direita, como no Claude para Mac, e o foco fica na conversa.
   * Já à mostra, nada muda; com outro artefato num painel da worktree, toma o lugar dele. Sem
   * `beside`, vale o painel em foco (vazio ou já de artefato, ocupa ele); com `beside` (o terminal
   * do agente que publicou), divide ao lado dele. `quiet` não troca de tela nem de worktree.
   */
  const showArtifact = (key: string, place: string, options: ArtifactOpen = {}) => {
    if (!options.quiet) {
      setView("term");
      setFloatFocused(false);
      if (place !== placeKey) goToPlace(place);
    }
    updateLayout(place, (layout) => {
      if (leafWithTab(layout.root, key)) return layout;
      const isArtifact = (tab: string | null) => !!tab && tab.startsWith("doc:artifact:");
      const anchor = options.beside ? leafWithTab(layout.root, options.beside) : null;
      const here = anchor ?? findLeaf(layout.root, layout.focus) ?? leaves(layout.root)[0];
      if (!anchor && (!here.tab || isArtifact(here.tab))) return { ...layout, root: setTab(layout.root, here.id, key) };
      const other = leaves(layout.root).find((l) => isArtifact(l.tab));
      if (other) return { ...layout, root: setTab(layout.root, other.id, key) };
      const { root } = splitLeaf(layout.root, here.id, "right", key);
      return { ...layout, root };
    });
  };

  /**
   * Artefato publicado pelo agente de um terminal aberto: abre sozinho ao lado desse terminal, na
   * worktree dele (o núcleo diz de que conversa veio cada cópia). A primeira leitura só marca o
   * que já existia; depois, artefato novo ou com versão nova abre.
   */
  const storedArtifacts = useArtifacts(harness.client);
  const artifactsSeen = useRef<Map<string, string> | null>(null);
  useEffect(() => {
    if (!storedArtifacts.loaded) return;
    const now = new Map(storedArtifacts.items.map((a) => [a.id, `${a.versao}|${a.atualizado}|${a.arquivos.length}`]));
    const before = artifactsSeen.current;
    artifactsSeen.current = now;
    if (!before) return;
    for (const a of storedArtifacts.items) {
      if (before.get(a.id) === now.get(a.id) || !a.pronto || !a.url || !a.transcript) continue;
      const session = harness.sessions.find((s) => s.statusline?.transcript === a.transcript);
      if (!session) continue;
      openArtifact(a.url, { root: session.cwd, beside: session.id, quiet: true });
      const place = placeKeyOf(session.cwd);
      if (view !== "term" || place !== placeKey) setToast(`${session.title || "O agente"} publicou "${storedTitle(a)}": está ao lado do terminal dele.`);
    }
  }, [storedArtifacts.items, storedArtifacts.loaded]); // eslint-disable-line react-hooks/exhaustive-deps

  const artifactWide = useRef<Record<string, PaneNode>>({});

  /** ⤢ do visualizador: o artefato sozinho na tela da worktree, ou de volta ao lado da conversa. */
  const toggleArtifactWide = (key: string) => {
    const place = tabPlace(key) ?? placeKey;
    updateLayout(place, (layout) => {
      if (layout.root.t !== "leaf") {
        artifactWide.current[place] = layout.root;
        return single(key);
      }
      const before = artifactWide.current[place];
      delete artifactWide.current[place];
      const open = new Set(tabKeys);
      const there = before ? leafWithTab(before, key) : null;
      if (before && there && visibleTabs(before).every((tab) => open.has(tab))) return { root: before, focus: there.id };
      // Sem a divisão de antes: a conversa mais nova da worktree volta à esquerda.
      const other = newestIn(place, new Set([key]));
      if (!other) return layout;
      const { root, created } = splitLeaf(layout.root, layout.focus, "left", other);
      return { root, focus: created };
    });
  };

  /** Aba de navegador nova, ligada à worktree em foco (é para o agente dela que o modo de design manda).
   *  Link de artefato do Claude (v1.15.0) vai para o visualizador, a não ser que o agente tenha
   *  pedido a página (background) ou que se peça o navegador de propósito (browser). */
  const openWeb = (url?: string, options: { root?: string; incognito?: boolean; design?: boolean; profile?: string; background?: boolean; browser?: boolean } = {}): string => {
    if (url && !options.background && !options.browser && !options.incognito && !options.design) {
      const label = openArtifact(url, { root: options.root });
      if (label) return label;
    }
    const root = options.root ?? contextPlace?.worktree.path ?? "";
    const port = contextPlace ? harness.sessions.find((s) => placeFor(s.cwd)?.worktree.path === root && s.ports.length)?.ports[0] : undefined;
    const start = url ?? (port ? `http://localhost:${port}` : "about:blank");
    webCount.current += 1;
    const label = `browser-${Date.now().toString(36)}${webCount.current}`;
    const key = `doc:web:${label}`;
    const profile = options.incognito ? undefined : (options.profile ?? defaultProfile);
    setDocs((all) => [...all, { key, type: "web", root, path: start, label, incognito: options.incognito, profile }]);
    // design: true pede o modo de design assim que a página nativa nascer (ver BrowserView).
    // Aberta pelo agente (background), a aba entra na lista sem tirar você do que está vendo.
    setWebInfo((all) => ({
      ...all,
      [label]: { url: start, title: null, loading: start !== "about:blank", design: !!options.design, agentAt: options.background ? Date.now() : undefined },
    }));
    if (options.background) return label;
    select(key, root ? placeKeyOf(root) : "");
    if (start === "about:blank") window.setTimeout(() => setUrlFocusTick((n) => n + 1), 50);
    return label;
  };

  /** Fechar aba com edição não salva (v0.9.7): o primeiro clique avisa, o segundo (em 5 s) descarta. */
  const closeArmed = useRef<{ key: string; at: number } | null>(null);
  const closeTab = (key: string) => {
    if (key.startsWith("doc:")) {
      if (dirtyDocs.has(key) && !(closeArmed.current?.key === key && Date.now() - closeArmed.current.at < 5000)) {
        closeArmed.current = { key, at: Date.now() };
        setToast("Há mudança não salva nessa aba: ⌘S salva. Feche de novo para descartar.");
        return;
      }
      closeArmed.current = null;
      setDocs((all) => all.filter((d) => d.key !== key));
    } else void harness.close(key);
  };

  const toggleFloat = async () => {
    if (floatOpen) {
      setFloatOpen(false);
      return;
    }
    setView("term");
    if (!floatSession) {
      const session = await harness.create("shell", cwdNow(), { tag: "float", title: "Flutuante" });
      if (!session) return;
    }
    setFloatOpen(true);
    setFloatFocused(true);
  };

  // --- projetos e worktrees ------------------------------------------------

  /** v0.9.9: o diálogo Adicionar projeto chama isto com a pasta escolhida, a sugerida ou a digitada. */
  const addProjectPath = async (path: string): Promise<Project | null> => {
    const client = harness.client;
    if (!client) return null;
    return client.addProject(path);
  };

  /** Projeto entrou (pasta, clone ou novo): fica escolhido e, se veio do Novo workspace, volta para ele. */
  const projectAdded = (project: Project) => {
    setSelected({ project: project.id, path: project.path });
    harness.bumpWorktrees();
    setToast(`${project.name} entrou nos projetos.`);
    setProjectDialog((current) => (current?.kind === "add" && current.back ? { kind: "workspace", project: project.id } : null));
  };

  /** v0.9.9: Novo workspace (⌘N): a worktree e o que abre nela (Claude, Codex, um agente ou um terminal). */
  const createWorkspace = async (request: NewWorkspaceRequest): Promise<boolean> => {
    const { project, name, copyEnv, open, mode, base, prompt } = request;
    const created = await harness.run((c) => c.createWorktree(project.id, name, copyEnv, base, mode));
    if (!created) return false;
    await wt.refresh();
    setSelected({ project: project.id, path: created.path });
    setView("term");
    const setup = created.setup
      ? "; o script de setup roda num terminal à vista"
      : created.setup_erro
        ? `; o script de setup não abriu (${created.setup_erro})`
        : "";
    setToast(`Workspace ${created.branch} criado${created.copied.length ? `, com ${created.copied.join(", ")}` : ""}${setup}.`);
    // O terminal do setup entra na lista na hora (o evento do núcleo pode chegar depois da resposta);
    // ganha o foco só se nada mais for abrir.
    if (created.setup) {
      const id = created.setup;
      if (!sessionsRef.current.some((s) => s.id === id)) {
        const found = (await harness.client?.listSessions().catch(() => []))?.find((s) => s.id === id);
        if (found) harness.adopt(found);
      }
      if (!open) select(id, created.path);
    }
    if (open) void create(open.kind, { cwd: created.path, agent: open.agent, prompt: open.kind === "shell" ? undefined : prompt || undefined });
    return true;
  };

  // --- sessões: retomar, reiniciar e passar o trabalho (v0.9.2) ------------------------

  /** A conta da conversa: o id que o núcleo manda; núcleo antigo manda só o nome. */
  const accountFor = (item: HistoryItem): string | undefined => {
    const list = harness.accounts[item.cli].accounts;
    if (item.conta_id && list.some((a) => a.id === item.conta_id)) return item.conta_id;
    const byName = list.find((a) => a.name === item.conta);
    if (byName) return byName.id;
    // "padrão" é a pasta de sempre (~/.claude, ~/.codex): a conta sem pasta própria.
    if (item.conta === "padrão") return list.find((a) => !a.dir)?.id;
    return undefined;
  };

  /** Retoma uma conversa do histórico na pasta e na conta dela; devolve o erro para o painel mostrar. */
  const resumeConversation = async (item: HistoryItem): Promise<string | null> => {
    const client = harness.client;
    if (!client) return "O núcleo está fora do ar.";
    const title = item.titulo.length > 32 ? `${item.titulo.slice(0, 31).trimEnd()}…` : item.titulo;
    try {
      const session = await client.createSession(item.cli, item.cwd, { resume: item.id, account: accountFor(item), title: title || undefined });
      harness.adopt(session);
      select(session.id, placeKeyOf(session.cwd));
      return null;
    } catch (cause) {
      return errorText(cause);
    }
  };

  /**
   * O agente saiu: sessão nova na mesma pasta e conta, no mesmo lugar da tela. O núcleo tira a
   * antiga da lista (fecha, se ainda estiver viva) e a nova nasce com o mesmo nome.
   * O painel é guardado: o aviso de "fechou" da antiga chega antes da resposta e tiraria o
   * painel dela da divisão; enquanto reinicia, a aba antiga conta como aberta.
   * O erro (409: conversa não achada) sobe para a faixa do terminal mostrar.
   */
  const restartAgent = async (old: Session, continuar: boolean) => {
    const client = harness.client;
    if (!client) throw new Error("O núcleo está fora do ar.");
    await replaceSession(old, () => client.restartSession(old.id, continuar));
  };

  /**
   * Sessão nova no lugar de outra, no mesmo painel (reiniciar, ou a v1.7.0 trocando o modelo ou a
   * força pela barra, que reabre a mesma conversa). O rascunho da barra vai junto.
   */
  const replaceSession = async (old: Session, open: () => Promise<Session>) => {
    const wasLast = lastTerm.current === old.id;
    // Antes do pedido: o aviso de "fechou" da antiga chega antes da resposta.
    keepTabs.current.add(old.id);
    try {
      const session = await open();
      if (session.id === old.id) return; // nada mudou: a mesma sessão continua
      moveDraft(old.id, session.id);
      harness.adopt(session);
      setLayouts((all) => {
        let changed = false;
        const next: Record<string, Layout> = {};
        for (const [place, layout] of Object.entries(all)) {
          const root = replaceTab(layout.root, old.id, session.id);
          next[place] = root === layout.root ? layout : { ...layout, root };
          if (root !== layout.root) changed = true;
        }
        return changed ? next : all;
      });
      select(session.id, placeKeyOf(session.cwd));
      if (wasLast) lastTerm.current = session.id;
      setDockOverride((current) => (current === old.id ? session.id : current));
      void harness.close(old.id);
    } finally {
      keepTabs.current.delete(old.id);
    }
  };

  /**
   * Passa o trabalho para a outra CLI; a sessão de origem fica aberta. Com a tela dividida,
   * a nova vai para um painel vizinho ao da origem (as duas ficam à vista).
   */
  const handOffAgent = async (old: Session, nota: string) => {
    const client = harness.client;
    if (!client) throw new Error("O núcleo está fora do ar.");
    const para = old.kind === "claude" ? "codex" : "claude";
    const session = await client.handOff(old.id, para, nota);
    harness.adopt(session);
    const place = placeKeyOf(session.cwd);
    const layout = layoutOf(place);
    const from = leafWithTab(layout.root, old.id);
    const other = from
      ? ((["right", "left", "bottom", "top"] as Direction[]).map((d) => neighbor(layout.root, from.id, d)).find(Boolean) ?? null)
      : null;
    if (other) {
      setView("term");
      setFloatFocused(false);
      if (place !== placeKey) goToPlace(place);
      updateLayout(place, (l) => ({ root: setTab(l.root, other, session.id), focus: other }));
    } else {
      select(session.id, place);
    }
    setToast(`O trabalho passou para o ${KIND_LABEL[para]}. ${old.title} continua aberto.`);
  };

  /** Clique num aviso do sino: vai para a sessão, a aprovação ou a automação, quando dá. */
  const openNotice = (notice: Notice) => {
    harness.inbox.markRead(notice.id);
    setBellOpen(false);
    if (notice.kind === "versao") {
      setSection("sobre");
      setView("settings");
      return;
    }
    const sessionOpen = !!notice.sessao && harness.sessions.some((s) => s.id === notice.sessao);
    if (notice.aprovacao) {
      // O cartão da aprovação aparece em toda tela menos Conectores: basta ir ao agente que pediu.
      if (sessionOpen && harness.approvals.some((a) => a.id === notice.aprovacao)) select(notice.sessao!);
      else setView("connectors");
      return;
    }
    if (sessionOpen) return select(notice.sessao!);
    if (notice.automacao) return setView("automations");
    if (notice.sessao) setToast("Essa sessão já foi fechada.");
  };
  const closeBell = useCallback(() => setBellOpen(false), []);

  /** A4: o botão "Atualizar agora" do aviso "vX pronta": a versão pronta entra já (a tela cobre a janela). */
  const applyFromBell = async (client: CoreClient, notice: Notice) => {
    const chave = notice.chave ?? `atualizar:${notice.acao?.versao ?? ""}`;
    try {
      const me = await appIdentity();
      const answer = await client.applyNow({ gatilho: "agora", pid: me?.pid, exe: me?.exe });
      if (answer.aplicando) {
        harness.inbox.settle(chave);
        if (answer.aplicar) window.dispatchEvent(new CustomEvent("metis:aplicar", { detail: answer.aplicar }));
        return;
      }
      if (answer.motivos.some((m) => /já é a versão em uso|não há versão nova/.test(m))) harness.inbox.settle(chave);
      setToast(`Ainda não deu para atualizar: ${blockersText(answer.motivos)}. Para passar por cima, Ajustes → Sobre → Atualizar mesmo assim.`);
    } catch (cause) {
      setToast(`Não deu para atualizar: ${cause instanceof Error ? cause.message : String(cause)}`);
    }
  };

  /** v1.17.0: o botão "Publicar vX" do sino: o núcleo faz o push do main e da tag que ficaram prontos. */
  const runNoticeAction = async (notice: Notice) => {
    const client = harness.client;
    if (client && notice.acao?.tipo === "atualizar") return applyFromBell(client, notice);
    if (!client || notice.acao?.tipo !== "publicar") return;
    const chave = notice.chave ?? `publicar:${notice.acao.versao}`;
    try {
      const state = await client.publishRelease();
      if (state.estado === "publicada") {
        harness.inbox.settle(chave);
        setToast(`MÊTIS ${state.versao ?? notice.acao.versao} publicada: o main e a tag estão no GitHub.`);
      } else setToast(`O push ainda não foi: ${state.push_erro || "tente de novo daqui a pouco"}.`);
    } catch (cause) {
      const text = cause instanceof Error ? cause.message : String(cause);
      // 409: não há mais versão esperando (publicada por `metis lancar --publicar`, ou outro lançamento).
      if (/não há versão esperando/.test(text)) harness.inbox.settle(chave);
      setToast(`Não deu para publicar: ${text}`);
    }
  };

  // v0.9.9: clique num aviso nativo do macOS. O alvo vem no aviso ("sessao:<id>", "aprovacao:<id>",
  // "automacao:<id>"; v1.16.0: "kanban:" do lote da coluna Auto e "versao:" da versão nova); com o
  // aviso no sino, abre como o sino abriria e marca lido.
  const noticeTarget = useRef<(target: string) => void>(() => undefined);
  noticeTarget.current = (target: string) => {
    const [kind, id = ""] = target.split(":");
    const field = kind === "sessao" ? "sessao" : kind === "aprovacao" ? "aprovacao" : kind === "automacao" ? "automacao" : null;
    const notice = field && id ? harness.inbox.items.find((n) => n[field] === id) : undefined;
    if (notice) return openNotice(notice);
    if (kind === "sessao" && harness.sessions.some((s) => s.id === id)) return select(id);
    if (kind === "sessao" && id) return setToast("Essa sessão já foi fechada.");
    if (kind === "aprovacao") return setView("connectors");
    if (kind === "automacao") return setView("automations");
    if (kind === "kanban") return setView("kanban");
    if (kind === "versao") {
      const latest = harness.inbox.items.find((n) => n.kind === "versao" && !n.lido);
      if (latest) return openNotice(latest);
      setSection("sobre");
      return setView("settings");
    }
  };
  useEffect(() => {
    let stop: (() => void) | undefined;
    let alive = true;
    void onNativeNoticeClick((target) => {
      void takePendingNotice(); // tratado ao vivo: não volta ao recarregar a janela
      noticeTarget.current(target);
    }).then((fn) => (alive ? (stop = fn) : fn()));
    return () => {
      alive = false;
      stop?.();
    };
  }, []);

  // O clique que abriu o app chegou antes da janela ouvir: com as sessões carregadas, vai até ele.
  useEffect(() => {
    if (!harness.hydrated) return;
    void takePendingNotice().then((target) => target && noticeTarget.current(target));
  }, [harness.hydrated]);

  // O núcleo avisa pelo executável do app com a janela fechada (ícone da MÊTIS em vez do osascript).
  useEffect(() => {
    const client = harness.client;
    if (!client) return;
    void appExecutable().then((exe) => (exe ? client.setNotifier(exe).catch(() => undefined) : undefined));
  }, [harness.client]);

  // --- Brain e kanban -------------------------------------------------------

  const openNote = (target: { title?: string; path?: string; query?: string }) => {
    setView("brain");
    setBrainRequest((last) => ({ id: (last?.id ?? 0) + 1, ...target }));
  };

  const openTasks = (project?: string) => {
    setView("kanban");
    setKanbanRequest((last) => ({ id: (last?.id ?? 0) + 1, project }));
  };

  /** v1.10.0: a aba Projetos, num projeto ou no "Novo projeto". */
  const openProjetos = (target: { project?: string; novo?: boolean } = {}) => {
    setView("projects");
    setProjetosRequest((last) => ({ id: (last?.id ?? 0) + 1, ...target }));
  };

  /** v1.10.0: um agente de apoio do projeto (gerente, arquiteto) aberto na pasta, com o pedido na
   *  barra de entrada para o Pedro revisar e mandar (como o Executar agora do kanban). */
  const runProjectAgent = async (agent: Agent, texto: string, pasta: string, project: string) => {
    setView("term");
    const session = await create(agent.cli === "outra" ? "shell" : agent.cli, { agent: agent.id, cwd: pasta });
    if (!session) return;
    await whenReady(session.id);
    setDockOverride(session.id);
    window.setTimeout(() => dock.current?.insert(texto), 50);
    setToast(`${agent.name} aberto para o projeto ${project}. O pedido está na barra de entrada: revise e mande.`);
  };

  /** Cartão do kanban → o repositório do projeto na barra lateral (ou um terminal na pasta, se não for git). */
  const openBoardProject = async (project: BoardProject) => {
    if (!harness.client || !project.directory) return;
    setView("term");
    try {
      const repo = await harness.client.addProject(project.directory);
      setSelected({ project: repo.id, path: repo.path });
      harness.bumpWorktrees();
    } catch {
      setSelected(null);
      setFolder(project.directory);
      setToast(`${project.name} não é um repositório git; os terminais novos abrem em ${project.directory}.`);
    }
  };

  /**
   * "Executar com agente": worktree nova com o nome da tarefa, Claude nela, a tarefa em
   * "Em andamento" e o pedido na barra de entrada para você revisar antes de mandar.
   * v1.1: do cartão aberto vêm o agente, o modelo, o raciocínio, a permissão e o lugar
   * (worktree ou pasta), e o pedido leva a descrição, o checklist, as datas e os anexos.
   */
  const runTask = async (project: BoardProject, task: KanbanTask, settings?: AutoSettings) => {
    const client = harness.client;
    if (!client || !project.directory) return;
    setView("term");
    let cwd = project.directory;
    let where = project.directory;
    const agent = settings?.agente ? harness.agents.find((a) => a.id === settings.agente) : undefined;
    const kind: "claude" | "codex" = agent && agent.cli !== "outra" ? agent.cli : (settings?.cli ?? "claude");
    if (settings?.onde !== "pasta") try {
      const repo = await client.addProject(project.directory);
      const name = `tarefa-${fold(task.text).replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 36)}`.replace(/-+$/, "");
      const created = await client.createWorktree(repo.id, name, true);
      await wt.refresh();
      harness.bumpWorktrees();
      setSelected({ project: repo.id, path: created.path });
      cwd = created.path;
      where = `a worktree ${created.branch}`;
    } catch (cause) {
      setToast(`Sem worktree (${cause instanceof Error ? cause.message : String(cause)}); o agente abre na pasta do projeto.`);
    }
    // Cartão da coluna ClickUp (id clickup-…): não é tarefa do Brain, então não há o que mover
    // nem comando `metis tarefa mover` que funcione para ela.
    const fromBrain = !task.id.startsWith("clickup-");
    const details = fromBrain ? await client.taskBrief(project.name, task.id).catch(() => "") : "";
    if (fromBrain) await client.moveTask(project.name, task.id, "em-andamento").catch(() => undefined);
    const session = await create(kind, {
      cwd,
      ...(settings
        ? { agent: agent?.id, model: settings.modelo || undefined, effort: settings.esforco || undefined, permissao: settings.permissao }
        : {}),
    });
    if (!session) return;
    await whenReady(session.id);
    const prompt = (
      fromBrain
        ? [
            `Tarefa do kanban da MÊTIS · projeto ${project.name} · id ${task.id}`,
            task.text,
            ...(details ? ["", details] : []),
            "",
            `Ela já está em "Em andamento". Quando estiver pronta para eu testar, rode \`metis tarefa mover ${task.id} em-teste\`. Se precisar de uma decisão minha, pergunte antes de seguir.`,
          ]
        : [
            `Tarefa do ClickUp · projeto ${project.name}`,
            task.text,
            "",
            "Quando estiver pronta para eu testar, me avise com um resumo do que mudou. Se precisar de uma decisão minha, pergunte antes de seguir.",
          ]
    ).join("\n");
    setDockOverride(session.id);
    window.setTimeout(() => dock.current?.insert(prompt), 50);
    setToast(`${agent?.name ?? (kind === "codex" ? "Codex" : "Claude")} aberto em ${where}. O pedido está na barra de entrada: revise e mande.`);
  };

  /**
   * Issue do GitHub no kanban (v0.9.6): como "Executar com agente" de uma tarefa, com a
   * worktree issue-<n>-<título> e o pedido de resolver e abrir o PR que fecha a issue.
   */
  const runIssue = async (project: BoardProject, issue: GithubIssue) => {
    const client = harness.client;
    if (!client || !project.directory) return;
    setView("term");
    let cwd = project.directory;
    let where = project.directory;
    try {
      const repo = await client.addProject(project.directory);
      const slug = fold(issue.titulo).replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 30).replace(/-+$/, "");
      const created = await client.createWorktree(repo.id, `issue-${issue.numero}-${slug}`, true);
      await wt.refresh();
      harness.bumpWorktrees();
      setSelected({ project: repo.id, path: created.path });
      cwd = created.path;
      where = `a worktree ${created.branch}`;
    } catch (cause) {
      setToast(`Sem worktree (${cause instanceof Error ? cause.message : String(cause)}); o agente abre na pasta do projeto.`);
    }
    const kind = harness.prefs?.agente_git ?? "claude";
    const session = await create(kind, { cwd });
    if (!session) return;
    await whenReady(session.id);
    const prompt = [
      `Issue #${issue.numero} do GitHub · ${issue.titulo}`,
      issue.url,
      "",
      `Leia a issue com \`gh issue view ${issue.numero}\` (e os comentários) e resolva nesta worktree. Quando estiver pronto, abra um PR com "Closes #${issue.numero}" no texto. Se precisar de uma decisão minha, pergunte antes de seguir.`,
    ].join("\n");
    setDockOverride(session.id);
    window.setTimeout(() => dock.current?.insert(prompt), 50);
    setToast(`${KIND_LABEL[kind]} aberto em ${where}. O pedido está na barra de entrada: revise e mande.`);
  };

  // Nomes dos projetos do Brain, para o filtro da busca.
  useEffect(() => {
    if (!harness.client || (view !== "brain" && !boardNames.length)) return;
    void harness.client
      .boardProjects()
      .then((list) => setBoardNames(list.map((p) => p.name)))
      .catch(() => undefined);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [harness.client, view, harness.brainTick]);

  // O Pomodoro nasce antes do aviso da tela; o que ele tem a dizer passa por aqui.
  useEffect(() => {
    if (!pomodoroToast) return;
    setToast(pomodoroToast);
    setPomodoroToast(null);
  }, [pomodoroToast]);

  // Rotina que rodou (ou pulou) vira aviso; o terminal dela aparece nas abas.
  useEffect(() => {
    const run = harness.routineRun;
    if (!run) return;
    if (run.status === "pulou") setToast(`Rotina "${run.name}" pulou: ${run.detail}.`);
    else if (run.status === "erro") setToast(`Rotina "${run.name}" deu erro: ${run.detail}`);
    else setToast(`Rotina "${run.name}" abriu num terminal${run.detail ? ` (${run.detail})` : ""}.`);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [harness.routineRun?.id]);

  /** Captura rápida: a mesma caixinha do ⌥Espaço, aberta pelo ⌘K. */
  const openCapture = () => {
    if (!inTauri()) return setToast("A captura rápida abre no app (⌥Espaço).");
    void import("@tauri-apps/api/core").then(({ invoke }) => invoke("capture_open")).catch((cause) => setToast(String(cause)));
  };

  /** Resposta do Pedro a um pedido de aprovação da central de MCP. */
  const decide = (id: string, approve: boolean) => {
    void harness.client?.decide(id, approve).catch((cause) => setToast(cause instanceof Error ? cause.message : String(cause)));
  };

  const confirmDelete = async (closeTerminals: boolean) => {
    if (!pendingDelete || !harness.client) return;
    const { project, worktree, force } = pendingDelete;
    setDeleting(true);
    try {
      if (closeTerminals) {
        for (const s of harness.sessions.filter((s) => placeFor(s.cwd)?.worktree.path === worktree.path)) await harness.close(s.id);
      }
      const result = await harness.client.deleteWorktree(project.id, worktree.path, force);
      setPendingDelete(null);
      setDocs((all) => all.filter((d) => d.root !== worktree.path));
      setNotes((all) => {
        const { [worktree.path]: _gone, ...rest } = all;
        return rest;
      });
      if (selected?.path === worktree.path) setSelected({ project: project.id, path: project.path });
      setToast(
        result.branch_kept
          ? `Worktree apagada. O branch ${result.branch} ficou guardado: tem commits que não foram juntados.`
          : `Worktree apagada${result.branch_deleted ? `, com o branch ${result.branch}` : ""}.`,
      );
      await wt.refresh();
    } catch (cause) {
      const detail = errorText(cause);
      if (cause instanceof CoreError && cause.status === 409) {
        const busy = /terminais/.test(detail);
        setPendingDelete({
          ...pendingDelete,
          force: !busy || force,
          reason: busy
            ? detail
            : /arquivamento/.test(detail)
              ? `${detail}. Apagando mesmo assim, a worktree sai mesmo com o script falhando.`
              : `${detail}. Apagando mesmo assim, essas mudanças se perdem.`,
          busyTerminals: busy ? detail.split(": ").pop()!.split(", ") : [],
        });
      } else {
        setPendingDelete({ ...pendingDelete, reason: detail });
      }
    } finally {
      setDeleting(false);
    }
  };

  // --- arrastar arquivos -------------------------------------------------

  /** Arquivos soltos: no terminal, o caminho vai direto; na barra, entra no texto. */
  const deliverPaths = (target: string | null, paths: string[]) => {
    if (!paths.length) return;
    if (target === "tarefa") {
      // v1.1: solto no cartão aberto do kanban: os arquivos viram anexos da tarefa.
      window.dispatchEvent(new CustomEvent("metis:anexar-tarefa", { detail: paths }));
      return;
    }
    // v1.7.0: na barra de um agente, o arquivo vira anexo com prévia (o caminho vai no envio).
    if (target?.startsWith("dock:")) {
      const own = docks.current.get(target.slice(5));
      if (own) return own.attachPaths(paths);
    }
    const id = target && target !== "dock" && !target.startsWith("dock:") ? target : null;
    const handle = terminals.get(id ?? live.current.dockTargetId ?? "");
    // Terminal de agente (só para ler): o anexo vai para a barra dele, não para o terminal.
    const ownDock = docks.current.get(id ?? live.current.dockTargetId ?? "");
    if (target === "dock" || !handle || ownDock) {
      if (ownDock) ownDock.attachPaths(paths);
      else dock.current?.attachPaths(paths);
      return;
    }
    handle.paste(`${quotePaths(paths)} `);
    handle.focus();
  };

  const live = useRef({ dockTargetId: dockTarget?.id ?? null, deliverPaths });
  live.current = { dockTargetId: dockTarget?.id ?? null, deliverPaths };

  useEffect(() => {
    if (!inTauri()) return;
    let unlisten: (() => void) | undefined;
    let gone = false;
    (async () => {
      const { getCurrentWebview } = await import("@tauri-apps/api/webview");
      const stop = await getCurrentWebview().onDragDropEvent((event) => {
        const payload = event.payload;
        if (payload.type === "leave") return setDrop(null);
        const ratio = window.devicePixelRatio || 1;
        const target = dropTargetAt(payload.position.x / ratio, payload.position.y / ratio);
        if (payload.type === "drop") {
          setDrop(null);
          live.current.deliverPaths(target, payload.paths);
        } else {
          setDrop(target ?? live.current.dockTargetId);
        }
      });
      if (gone) stop();
      else unlisten = stop;
    })();
    return () => {
      gone = true;
      unlisten?.();
    };
  }, []);

  const browserDrag = inTauri()
    ? {}
    : {
        onDragOver: (event: DragEvent) => {
          if (!event.dataTransfer.types.includes("Files")) return;
          event.preventDefault();
          setDrop(dropTargetAt(event.clientX, event.clientY) ?? dockTarget?.id ?? null);
        },
        onDragLeave: (event: DragEvent) => {
          if (event.relatedTarget === null) setDrop(null);
        },
        onDrop: async (event: DragEvent) => {
          event.preventDefault();
          setDrop(null);
          const target = dropTargetAt(event.clientX, event.clientY);
          const list = Array.from(event.dataTransfer.files);
          const client = harness.client;
          if (!client || !list.length) return;
          const paths = await harness.run(() => Promise.all(list.map((file) => client.upload(file, file.name))));
          if (paths) deliverPaths(target, paths);
        },
      };

  // --- atalhos -----------------------------------------------------------

  const openFilePalette = async () => {
    if (!contextPlace || !harness.client) {
      setToast("Escolha uma worktree para abrir arquivos.");
      return;
    }
    const answer = await harness.run((c) => c.files(contextPlace.worktree.path));
    if (!answer) return;
    setPaletteFiles(answer.files);
    setPalette("files");
  };

  /** Roda a ação de um atalho; false quando ela não vale agora (a tecla segue o caminho normal). */
  const runAction = (id: string): boolean => {
    const paletteToggle = (mode: Exclude<PaletteMode, null>) => setPalette((open) => (open === mode ? null : mode));
    const web = focusedDoc?.type === "web" && view === "term" ? focusedDoc : null;
    const artifactDoc = focusedDoc?.type === "artifact" && view === "term" ? focusedDoc : null;
    switch (id) {
      case "paleta":
        paletteToggle("all");
        return true;
      case "workspace.novo":
        setProjectDialog({ kind: "workspace", project: selected?.project ?? null });
        return true;
      case "pular":
        paletteToggle("jump");
        return true;
      case "comandos":
        paletteToggle("commands");
        return true;
      case "arquivo":
        void openFilePalette();
        return true;
      case "ajustes":
        setView((v) => (v === "settings" ? "term" : "settings"));
        return true;
      case "painel":
        setInspectorOpen((v) => !v);
        return true;
      case "flutuante":
        void toggleFloat();
        return true;
      case "barra":
        setView("term");
        if (focusedDoc?.type === "web") setUrlFocusTick((n) => n + 1);
        else dock.current?.focus();
        return true;
      case "ditar":
        setView("term");
        dock.current?.toggleVoice();
        return true;
      case "buscar":
        if (view !== "term" || !focusedSession) return false;
        setSearchSignal((last) => ({ id: focusedSession.id, n: (last?.n ?? 0) + 1 }));
        return true;
      case "conversa.alternar":
        if (view !== "term" || !focusedSession || focusedSession.kind === "shell") return false;
        setViewSignal((last) => ({ id: focusedSession.id, n: (last?.n ?? 0) + 1 }));
        return true;
      case "dividir.direita":
        splitFocused("right");
        return true;
      case "dividir.baixo":
        splitFocused("bottom");
        return true;
      case "dividir.fechar":
        if (view !== "term" || !tiled) return false;
        closePane();
        return true;
      case "dividir.juntar":
        joinAll();
        return true;
      case "foco.esquerda":
        return view === "term" && focusNeighbor("left");
      case "foco.direita":
        return view === "term" && focusNeighbor("right");
      case "foco.cima":
        return view === "term" && focusNeighbor("top");
      case "foco.baixo":
        return view === "term" && focusNeighbor("bottom");
      case "zoom.mais":
      case "zoom.menos":
      case "zoom.normal":
        setAppearance((current) => ({ ...current, zoom: id === "zoom.normal" ? 1 : nextZoom(current.zoom, id === "zoom.mais" ? 1 : -1) }));
        return true;
      case "artefato.reabrir": {
        // ⌃] reabre o último artefato, como no Claude Code (v1.15.0).
        const last = recentArtifacts[0];
        if (!last) {
          setToast("Nenhum artefato aberto ainda: clique num link de artefato do Claude na conversa ou no terminal.");
          return true;
        }
        setView("term");
        openArtifact(last.url);
        return true;
      }
      case "web.recarregar":
      case "web.voltar":
      case "web.avancar":
        // No artefato, ⌘R recarrega a página dele (voltar e avançar ficam com a própria página).
        if (artifactDoc && id === "web.recarregar") {
          window.dispatchEvent(new CustomEvent(ARTIFACT_RELOAD, { detail: artifactDoc.key }));
          return true;
        }
        if (!web?.label) return false;
        void browser.go(web.label, id === "web.recarregar" ? "reload" : id === "web.voltar" ? "back" : "forward").catch(() => undefined);
        return true;
    }
    return false;
  };

  const keyBindings = useMemo(() => bindings(harness.keymap), [harness.keymap]);
  /** Rótulo do atalho de uma ação, para as dicas da tela (segue o que o Pedro remapeou). */
  const hint = (id: string) => hintFor(harness.keymap, id);

  // O menu de contexto (v1.8.0) mostra os atalhos em vigor e roda as ações como o atalho rodaria.
  const menuLive = useRef({ runAction, hint });
  menuLive.current = { runAction, hint };
  useEffect(() => {
    setMenuActions({ run: (id) => menuLive.current.runAction(id), hint: (id) => menuLive.current.hint(id) });
    return () => setMenuActions(null);
  }, []);

  const keys = useRef<(event: KeyboardEvent) => void>(() => undefined);
  keys.current = (event: KeyboardEvent) => {
    if (recorder.active) return; // Ajustes → Atalhos está gravando uma tecla
    let handled = false;
    const onlyCmd = event.metaKey && !event.ctrlKey && !event.altKey && !event.shiftKey;
    if (onlyCmd && /^Digit[1-9]$/.test(event.code)) {
      const key = tabKeys[Number(event.code.slice(5)) - 1];
      if (key) {
        select(key);
        handled = true;
      }
    } else {
      const combo = comboOf(event);
      const action = combo ? keyBindings.get(combo) : undefined;
      // Com o foco num editor (Monaco, CodeMirror), os atalhos de edição são dele:
      // ⌘D próxima ocorrência, ⌘F buscar, ⌘L linha, ⌘⌥ e as setas, cursores.
      const inEditor = !!(event.target as Element | null)?.closest?.(".monaco-editor, .cm-editor");
      if (action && !(inEditor && EDITOR_KEYS.has(action))) handled = runAction(action);
    }
    if (handled) {
      event.preventDefault();
      event.stopPropagation();
    }
  };
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => keys.current(event);
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, []);

  // --- navegador embutido: eventos que vêm das páginas ---------------------------

  const browserLive = useRef({ docs, placeFor, keys, openWeb, setToast, client: harness.client });
  browserLive.current = { docs, placeFor, keys, openWeb, setToast, client: harness.client };
  const webInfoRef = useRef(webInfo);
  webInfoRef.current = webInfo;

  // Perfis do navegador e temas do núcleo: carregam ao ligar e quando o núcleo avisa que mudaram.
  useEffect(() => {
    if (!harness.client) return;
    void harness.client
      .profiles()
      .then((state) => setProfileName(state.atual !== "principal" ? (state.perfis.find((p) => p.id === state.atual)?.nome ?? state.atual) : null))
      .catch(() => setProfileName(null));
  }, [harness.client]);
  useEffect(() => {
    if (!harness.client) return;
    void harness.client
      .browserProfiles()
      .then((answer) => setProfiles(answer.perfis))
      .catch(() => undefined);
  }, [harness.client, harness.profilesTick]);
  useEffect(() => {
    if (!harness.client) return;
    void harness.client
      .appThemes()
      .then((answer) => {
        setCustomThemes(answer.temas);
        setAppThemes(answer.temas);
        // O tema em uso foi apagado: volta ao Drácula.
        setTheme((current) => (current.startsWith("tema:") && !answer.temas.some((t) => themeKey(t) === current) ? "dracula" : current));
      })
      .catch(() => undefined);
  }, [harness.client, harness.appThemesTick]);

  // --- navegador pelo MCP (v0.9.8): o agente pede pela central, a aba responde ------------

  /** Aba de navegador mais recente de cada worktree (a que o agente usa quando não diz qual). */
  const lastWeb = useRef<Record<string, string>>({});
  useEffect(() => {
    const doc = docs.find((d) => d.key === focusedKey);
    if (doc?.type === "web" && doc.label) lastWeb.current[doc.root] = doc.label;
  }, [focusedKey, docs]);

  const handleBrowserCommand = async (command: BrowserCommand): Promise<unknown> => {
    if (!browser.available()) throw new Error("o navegador da MÊTIS só funciona no app (não na versão de desenvolvimento no Chrome)");
    const sleep = (ms: number) => new Promise((done) => window.setTimeout(done, ms));
    const until = async (check: () => boolean, ms: number) => {
      const started = Date.now();
      while (!check()) {
        if (Date.now() - started > ms) return false;
        await sleep(100);
      }
      return true;
    };
    const root = command.cwd ? (browserLive.current.placeFor(command.cwd)?.worktree.path ?? "") : "";
    const all = () => browserLive.current.docs.filter((d) => d.type === "web");
    const here = () => all().filter((d) => d.root === root);
    const args = command.args;
    const wanted = typeof args.aba === "string" ? args.aba : null;
    const pick = () => {
      if (wanted) {
        const found = all().find((d) => d.label === wanted);
        if (!found) throw new Error(`a aba ${wanted} não existe (veja navegador_abas)`);
        return found;
      }
      const tabs = here();
      return tabs.find((d) => d.label === lastWeb.current[root]) ?? tabs[tabs.length - 1] ?? null;
    };
    const about = (label: string) => {
      const info = webInfoRef.current[label];
      return { aba: label, url: info?.url ?? "", titulo: info?.title ?? "" };
    };
    const touch = (label: string) => {
      lastWeb.current[root] = label;
      setWebInfo((current) => (current[label] ? { ...current, [label]: { ...current[label], agentAt: Date.now() } } : current));
    };
    // A página nativa nasce (mesmo escondida) e responde.
    const ready = async (label: string) => {
      const started = Date.now();
      for (;;) {
        try {
          await browser.eval(label, "1");
          return;
        } catch {
          if (Date.now() - started > 12000) throw new Error("a aba não ficou pronta em 12 s");
          await sleep(150);
        }
      }
    };
    const settle = async (label: string) => {
      await sleep(350);
      await until(() => !webInfoRef.current[label]?.loading, 15000);
    };

    if (command.action === "abas") {
      const active = pick()?.label;
      return here().map((d) => ({ ...about(d.label!), ativa: d.label === active, perfil: profiles.find((p) => p.id === (d.profile ?? "padrao"))?.nome ?? "Padrão" }));
    }
    if (command.action === "abrir") {
      const url = normalizeUrl(String(args.url ?? ""));
      const current = args.nova_aba ? null : pick();
      let label: string;
      if (current?.label) {
        label = current.label;
        touch(label);
        await ready(label);
        await browser.navigate(label, url);
      } else {
        label = browserLive.current.openWeb(url, { root, background: true });
        touch(label);
        await ready(label);
      }
      await settle(label);
      return about(label);
    }
    const doc = pick();
    if (!doc?.label) throw new Error("Nenhuma aba do navegador nesta worktree: abra uma com navegador_abrir.");
    const label = doc.label;
    touch(label);
    await ready(label);
    switch (command.action) {
      case "ler":
        return { ...about(label), texto: String(await agentAction(label, "ler", {})) };
      case "clicar":
      case "digitar":
      case "tecla":
      case "escolher":
      case "passar":
      case "rolar": {
        const done = await agentAction(label, command.action, args);
        await settle(label);
        return { ...about(label), feito: String(done) };
      }
      case "ir": {
        const go = { voltar: "back", avancar: "forward", recarregar: "reload" } as const;
        const acao = String(args.acao) as keyof typeof go;
        if (!go[acao]) throw new Error("acao: voltar, avancar ou recarregar");
        await browser.go(label, go[acao]);
        await settle(label);
        return { ...about(label), feito: acao };
      }
      case "esperar": {
        const seconds = Math.min(30, Math.max(1, Number(args.segundos) || 5));
        const started = Date.now();
        while (Date.now() - started < seconds * 1000) {
          const found = (await agentAction(label, "achar", { texto: args.texto, seletor: args.seletor }).catch(() => null)) as { achou?: boolean } | null;
          if (found?.achou) return { ...about(label), achou: true };
          await sleep(250);
        }
        return { ...about(label), achou: false };
      }
      case "foto":
        return { ...about(label), mime: "image/jpeg", base64: await browser.photo(label) };
      case "console":
      case "rede":
        return { aba: label, ...((await agentAction(label, command.action, args)) as object) };
      case "js":
        return { aba: label, valor: await agentJs(label, String(args.codigo ?? ""), 15000) };
      case "fechar":
        setDocs((current) => current.filter((d) => d.label !== label));
        return { aba: label };
      default:
        throw new Error(`ação desconhecida: ${command.action}`);
    }
  };
  harness.browserHandler.current = (command) => {
    const client = browserLive.current.client;
    // F2: com a MÊTIS nativa aberta e dona do navegador (Ajustes → Este app dela), ela atende e esta
    // recusa na hora (a recusa não ganha da resposta dela). Núcleo sem a rota: atende, como antes.
    void nativeOwnsBrowser(client)
      .then((native) => {
        if (native) throw new Error("o navegador dos agentes está na MÊTIS nativa (Ajustes → Este app dela)");
        return handleBrowserCommand(command);
      })
      .then((result) => client?.browserAnswer(command.id, true, result))
      .catch((cause) => client?.browserAnswer(command.id, false, null, cause instanceof Error ? cause.message : String(cause)))
      .catch(() => undefined);
  };

  // `metis web <endereço>` num terminal (de você ou de um agente) abre a aba aqui (ou na MÊTIS nativa, se ela for a dona do navegador).
  useEffect(() => {
    const request = harness.webRequest;
    if (!request) return;
    void nativeOwnsBrowser(browserLive.current.client).then((native) => {
      if (native) return;
      const { openWeb: open, placeFor: place } = browserLive.current;
      open(request.url || undefined, { root: request.cwd ? place(request.cwd)?.worktree.path : undefined });
    });
  }, [harness.webRequest]);

  const handlePick = async (label: string, data: string) => {
    const doc = docs.find((d) => d.label === label);
    let pick: DesignPick;
    try {
      pick = JSON.parse(data) as DesignPick;
    } catch {
      return;
    }
    const place = doc?.root ? placeFor(doc.root) : null;
    const text = describePick(pick, doc?.root || null);
    let target: Session | null = null;
    if (place) {
      const inside = tabs.filter((s) => s.kind !== "shell" && s.status !== "exited" && placeFor(s.cwd)?.worktree.path === place.worktree.path);
      target = inside.find((s) => s.id === lastTerm.current) ?? inside[inside.length - 1] ?? null;
      if (!target) {
        target = await agentSessionIn(place); // abre um Claude na worktree
        if (doc) select(doc.key); // e volta para a página
      }
    }
    if (target) setDockOverride(target.id);
    window.setTimeout(() => dock.current?.insert(text), 30);
    setToast(target ? `Elemento mandado para a barra de entrada de ${target.title}.` : "Elemento na barra de entrada. Escolha um terminal para mandar.");
  };
  const pickRef = useRef(handlePick);
  pickRef.current = handlePick;

  useEffect(() => {
    if (!inTauri()) return;
    const stops: Promise<() => void>[] = [
      onBrowserEvent<BrowserState>("browser:state", (state) => {
        if (state.loading === false && state.url && /^https?:/i.test(state.url)) {
          const doc = browserLive.current.docs.find((d) => d.label === state.label);
          // O histórico é do navegador: o visualizador de artefatos (v1.15.0) fica de fora.
          if (doc && doc.type === "web" && !doc.incognito) {
            const url = state.url;
            window.setTimeout(() => {
              const info = webInfoRef.current[state.label];
              if (info?.url === url) void browserLive.current.client?.addWebHistory(url, info.title).catch(() => undefined);
            }, 1500);
          }
        }
        setWebInfo((all) => {
          const prev = all[state.label] ?? { url: "about:blank", title: null, loading: false, design: false };
          return {
            ...all,
            [state.label]: {
              ...prev,
              url: state.url ?? prev.url,
              // Trocar só o # (o claude.ai faz isso ao abrir um artefato) não é outra página: o título fica.
              title: state.title ?? (state.url && state.url.split("#")[0] !== prev.url.split("#")[0] ? null : prev.title),
              loading: state.loading ?? prev.loading,
            },
          };
        });
      }),
      onBrowserEvent<{ label: string; data: string }>("browser:pick", ({ label, data }) => void pickRef.current(label, data)),
      onBrowserEvent<{ label: string; data: string }>("browser:design", ({ label }) =>
        setWebInfo((all) => (all[label] ? { ...all, [label]: { ...all[label], design: false } } : all)),
      ),
      onBrowserEvent<{ label: string; data: string }>("browser:key", ({ data }) => {
        try {
          const k = JSON.parse(data) as ForwardedKey;
          const fake = {
            key: k.key,
            code: k.code,
            metaKey: k.meta,
            shiftKey: k.shift,
            ctrlKey: k.ctrl,
            altKey: k.alt,
            preventDefault: () => undefined,
            stopPropagation: () => undefined,
          } as unknown as KeyboardEvent;
          browserLive.current.keys.current(fake);
        } catch {
          // tecla malformada: ignora
        }
      }),
      onBrowserEvent<{ label: string; data: string }>("browser:new-window", ({ label, data }) => {
        const from = browserLive.current.docs.find((d) => d.label === label);
        browserLive.current.openWeb(data, { root: from?.root });
      }),
      onBrowserEvent<{ label: string; url: string; path: string | null; success: boolean | null }>("browser:download", (event) => {
        if (event.success === true) browserLive.current.setToast(`Baixado em ${event.path ? shortPath(event.path) : "~/Downloads"}.`);
        else if (event.success === false) browserLive.current.setToast("O download falhou.");
        else browserLive.current.setToast(`Baixando para ${event.path ? shortPath(event.path) : "~/Downloads"}…`);
      }),
    ];
    return () => {
      stops.forEach((stop) => void stop.then((fn) => fn()));
    };
  }, []);

  const setDesign = (doc: DocTab, on: boolean) => {
    setWebInfo((all) => ({ ...all, [doc.label!]: { ...(all[doc.label!] ?? { url: doc.path, title: null, loading: false }), design: on } }));
    void browser.design(doc.label!, on).catch((cause) => setToast(String(cause)));
    if (on) void browser.go(doc.label!, "focus").catch(() => undefined);
  };

  // Páginas nativas ficam por cima de tudo; somem quando algo da interface precisa aparecer em cima.
  // Ao arrastar uma aba ou uma divisória também: a página nativa engoliria o ponteiro.
  const overlayOpen = !!palette || !!pendingDelete || floatOpen || bellOpen || historyOpen || !!tabDrag || resizing;

  // Ver a sessão é ler o que ela avisou: com a janela em foco, os avisos do terminal em foco saem do número.
  const markSession = harness.inbox.markSession;
  const focusedId = view === "term" ? (focusedSession?.id ?? null) : null;
  useEffect(() => {
    if (!focusedId) return;
    const mark = () => document.hasFocus() && markSession(focusedId);
    mark();
    window.addEventListener("focus", mark);
    return () => window.removeEventListener("focus", mark);
  }, [focusedId, markSession, harness.inbox.unread]);

  const openSessions = harness.sessions.filter((s) => s.status !== "exited").length;

  // --- abas e salto rápido -------------------------------------------------

  const tabItems: TabItem[] = [
    ...tabs.map((session) => {
      const place = placeFor(session.cwd);
      return {
        key: session.id,
        title: session.title,
        glyph: sessionGlyph(session, 14),
        dot: STATUS_COLOR[session.status],
        hint: place ? `${place.project.name} · ${wtName(place.worktree)}` : shortPath(session.cwd),
        away: (place?.worktree.path ?? "") !== placeKey,
      };
    }),
    ...docs.map((doc) => ({
      key: doc.key,
      title: docTitle(doc, doc.label ? webInfo[doc.label]?.title : null),
      glyph: <span className="mono doc-glyph">{doc.type === "diff" ? "±" : doc.type === "web" ? "◍" : doc.type === "artifact" ? "◈" : doc.type === "conflict" ? "!" : doc.type === "note" ? "✎" : "▤"}</span>,
      hint: doc.path,
      away: (doc.root ? placeKeyOf(doc.root) : "") !== placeKey,
    })),
  ];
  const tabByKey = new Map(tabItems.map((item) => [item.key, item]));
  const placeLabel = selectedPlace ? `${selectedPlace.project.name} · ${wtName(selectedPlace.worktree)}` : "fora dos projetos";

  // --- comandos salvos (v0.9.3) -------------------------------------------------------

  /** Comandos que valem aqui: os globais e os do projeto da worktree em foco. */
  const projectPath = contextPlace?.project.path ?? null;
  const commandsHere = harness.commands.filter((c) => !c.projeto || c.projeto === projectPath);

  /** Espera o terminal montar e o shell nascer, e digita (shell recém-aberto mostra as marcas de colagem). */
  const typeWhenReady = (id: string, text: string) => {
    const started = Date.now();
    const timer = window.setInterval(() => {
      const handle = terminals.get(id);
      if (handle || Date.now() - started > 8000) {
        window.clearInterval(timer);
        if (handle) window.setTimeout(() => handle.send(`${text}\r`), 1300);
      }
    }, 100);
  };

  /**
   * Comando: roda no shell em foco, ou no shell mais recente desta worktree, ou num shell
   * novo nela. Prompt: vai para a barra de entrada do terminal em foco, para revisar e mandar.
   */
  const runCommand = (command: SavedCommand) => {
    setView("term");
    if (command.tipo === "prompt") {
      if (!dockTarget) setToast("Abra um terminal do Claude ou do Codex: o prompt fica na barra de entrada dele.");
      window.setTimeout(() => dock.current?.insert(command.texto), 30);
      return;
    }
    const alive = (s: Session) => s.kind === "shell" && s.status !== "exited" && s.tag !== "float";
    const shell =
      (focusedSession && alive(focusedSession) ? focusedSession : null) ??
      [...tabs].reverse().find((s) => alive(s) && placeKeyOf(s.cwd) === placeKey) ??
      null;
    if (shell) {
      select(shell.id);
      terminals.get(shell.id)?.send(`${command.texto}\r`);
      return;
    }
    void create("shell", { title: command.nome }).then((session) => session && typeWhenReady(session.id, command.texto));
  };

  const screens: { id: View; label: string; hint?: string }[] = [
    { id: "term", label: "Terminais" },
    { id: "today", label: "Hoje", hint: "rotinas, em andamento, aprovações" },
    { id: "brain", label: "Brain" },
    { id: "projects", label: "Projetos", hint: "roadmap, kanban e agentes de cada projeto" },
    { id: "kanban", label: "Kanban de projetos" },
    { id: "boards", label: "Quadros" },
    { id: "artifacts", label: "Artefatos", hint: "os artefatos que os agentes publicaram" },
    { id: "automations", label: "Automações" },
    { id: "connectors", label: "Conectores" },
    { id: "study", label: "Estudo" },
    { id: "agents", label: "Agentes" },
    { id: "settings", label: "Ajustes", hint: hint("ajustes") },
  ];

  /** ⌘J: as abas pelas mais recentes, depois as worktrees e as telas. */
  const jumpItems = (): PaletteItem[] => {
    const recent = recents.filter((k) => k !== focusedKey && tabByKey.has(k)).slice(0, 9);
    const recentSet = new Set(recent);
    const tabItem = (item: TabItem, group: string): PaletteItem => ({
      id: `${group}-${item.key}`,
      group,
      label: item.title,
      hint: item.hint,
      glyph: item.glyph,
      run: () => select(item.key),
    });
    return [
      ...recent.map((k) => tabItem(tabByKey.get(k)!, "Recentes")),
      ...tabItems.filter((item) => !recentSet.has(item.key) && item.key !== focusedKey).map((item) => tabItem(item, "Abas")),
      ...harness.projects.flatMap((project) =>
        (wt.byProject[project.id] ?? []).map((worktree) => ({
          id: `jump-place-${worktree.path}`,
          group: "Worktrees",
          label: `${project.name} · ${wtName(worktree)}`,
          hint: worktree.path === placeKey ? "aqui" : worktree.changes ? `●${worktree.changes}` : undefined,
          glyph: <Icon d={worktree.main ? ICON.folder : ICON.branch} size={13} />,
          run: () => {
            setView("term");
            setFloatFocused(false);
            setSelected({ project: project.id, path: worktree.path });
          },
        })),
      ),
      {
        id: "jump-loose",
        group: "Worktrees",
        label: "Fora dos projetos",
        hint: placeKey === "" ? "aqui" : undefined,
        run: () => {
          setView("term");
          setFloatFocused(false);
          setSelected(null);
        },
      },
      ...screens.map((screen) => ({ id: `jump-view-${screen.id}`, group: "Telas", label: screen.label, hint: screen.hint, run: () => setView(screen.id) })),
    ];
  };

  /** ⌘⇧K: os comandos salvos daqui, e os atalhos para criar um. */
  const commandItems = (): PaletteItem[] => [
    ...commandsHere.map((command) => ({
      id: `cmd-${command.id}`,
      group: command.projeto ? `Comandos · ${contextPlace?.project.name ?? "projeto"}` : "Comandos · todos os projetos",
      label: command.nome,
      hint: `${command.tipo === "prompt" ? "prompt" : "$"} ${command.texto.split("\n")[0].slice(0, 60)}`,
      glyph: <span className="mono doc-glyph">{command.tipo === "prompt" ? "✎" : "$"}</span>,
      run: () => runCommand(command),
    })),
    {
      id: "cmd-new",
      group: "Comandos salvos",
      label: commandsHere.length ? "Editar os comandos salvos…" : "Nenhum comando salvo ainda: criar um…",
      hint: "Ajustes → Comandos salvos",
      glyph: <Icon d={ICON.plus} size={13} strokeWidth={2} />,
      run: () => (setSection("comandos"), setView("settings")),
    },
  ];

  const allThemes: ThemeName[] = [...BUILTIN_THEMES, ...appThemes.map(themeKey)];

  /** ⌘K com endereço e histórico do navegador (v0.9.8). */
  const paletteExtra = async (query: string): Promise<PaletteItem[]> => {
    const text = query.trim();
    if (text.length < 2) return [];
    const out: PaletteItem[] = [];
    const url = normalizeUrl(text);
    const looksLikeAddress = !url.startsWith("https://www.google.com/search");
    const root = contextPlace?.worktree.path;
    if (parseArtifactUrl(text)) out.push({ id: "artifact-open", group: "Artefatos", label: "Abrir o artefato no visualizador", hint: text.replace(/^https?:\/\//, "").slice(0, 60), glyph: <Icon d={ICON.artifact} size={14} />, run: () => void openArtifact(text, { root }) });
    else if (looksLikeAddress) out.push({ id: "addr-open", group: "Navegador", label: `Abrir ${url.replace(/^https?:\/\//, "")}`, hint: "nova aba", glyph: <Icon d={ICON.globe} size={14} />, run: () => openWeb(url, { root }) });
    const found = harness.client ? (await harness.client.webHistory(text, 6).catch(() => ({ itens: [] }))).itens : [];
    for (const item of found) {
      if (looksLikeAddress && item.url === url) continue;
      out.push({
        id: `hist-${item.url}`,
        group: "Histórico do navegador",
        label: item.titulo || item.url.replace(/^https?:\/\//, ""),
        hint: item.url.replace(/^https?:\/\//, "").slice(0, 60),
        glyph: <Icon d={ICON.globe} size={14} />,
        run: () => openWeb(item.url, { root }),
      });
    }
    if (!looksLikeAddress) out.push({ id: "addr-search", group: "Navegador", label: `Buscar “${text}” no Google`, glyph: <Icon d={ICON.globe} size={14} />, run: () => openWeb(url, { root }) });
    return out;
  };

  const paletteItems: PaletteItem[] =
    palette === "jump"
      ? jumpItems()
      : palette === "commands"
        ? commandItems()
        : palette === "files"
      ? paletteFiles.map((path) => ({
          id: `file-${path}`,
          group: contextPlace ? `Arquivos · ${contextPlace.project.name} · ${wtName(contextPlace.worktree)}` : "Arquivos",
          label: path,
          run: () => openFile(path),
        }))
      : [
          ...tabItems.map((item, index) => ({
            id: `go-${item.key}`,
            group: "Abas",
            label: item.title,
            hint: index < 9 ? `⌘${index + 1}` : item.hint,
            glyph: item.glyph,
            run: () => select(item.key),
          })),
          ...(["claude", "codex", "shell"] as SessionKind[]).map((kind) => ({
            id: `new-${kind}`,
            group: "Abrir",
            label: `Novo ${KIND_LABEL[kind]} em ${selectedPlace ? `${selectedPlace.project.name} · ${wtName(selectedPlace.worktree)}` : folder.trim() || "~"}`,
            glyph: <KindIcon kind={kind} />,
            run: () => void create(kind),
          })),
          {
            id: "history",
            group: "Abrir",
            label: "Retomar uma conversa…",
            hint: "Claude e Codex, todas as contas",
            glyph: <Icon d={ICON.history} size={14} />,
            run: () => setHistoryOpen(true),
          },
          ...harness.agents.map((agent) => ({
            id: `agent-${agent.id}`,
            group: "Agentes",
            label: `Abrir ${agent.name}`,
            hint: agent.description,
            glyph: <AgentSprite agent={agent} client={harness.client} size={16} />,
            run: () => launchAgent(agent),
          })),
          ...harness.projects.flatMap((project) =>
            (wt.byProject[project.id] ?? []).map((worktree) => ({
              id: `place-${worktree.path}`,
              group: "Worktrees",
              label: `${project.name} · ${wtName(worktree)}`,
              hint: worktree.changes ? `●${worktree.changes}` : undefined,
              run: () => (setView("term"), setFloatFocused(false), setSelected({ project: project.id, path: worktree.path })),
            })),
          ),
          ...recentArtifacts.slice(0, 8).map((item, index) => ({
            id: `artifact-${item.id}`,
            group: "Artefatos",
            label: item.title,
            hint: index === 0 ? `${hint("artefato.reabrir")} · o último aberto` : item.url.replace(/^https?:\/\//, ""),
            glyph: <Icon d={ICON.artifact} size={14} />,
            run: () => (setView("term"), void openArtifact(item.url)),
          })),
          { id: "web", group: "Navegador", label: "Abrir navegador", hint: contextPlace ? wtName(contextPlace.worktree) : undefined, run: () => openWeb() },
          { id: "web-private", group: "Navegador", label: "Abrir aba anônima", run: () => openWeb(undefined, { incognito: true }) },
          focusedDoc?.type === "web" && focusedDoc.label
            ? {
                id: "design",
                group: "Navegador",
                label: webInfo[focusedDoc.label]?.design ? "Sair do modo de design" : "Modo de design",
                hint: "clique num elemento da página e ele vai para o agente",
                run: () => setDesign(focusedDoc, !webInfo[focusedDoc.label!]?.design),
              }
            : { id: "design", group: "Navegador", label: "Modo de design", hint: "abre uma aba do navegador já no modo", run: () => openWeb(undefined, { design: true }) },
          ...harness.sessions.flatMap((s) =>
            s.ports.map((port) => ({ id: `port-${s.id}-${port}`, group: "Navegador", label: `Abrir localhost:${port}`, hint: s.title, run: () => openWeb(`http://localhost:${port}`, { root: placeFor(s.cwd)?.worktree.path }) })),
          ),
          { id: "jump", group: "Tela", label: "Pular para…", hint: `${hint("pular")} recentes, worktrees e telas`, run: () => window.setTimeout(() => setPalette("jump"), 0) },
          { id: "commands", group: "Tela", label: "Comandos salvos…", hint: hint("comandos"), run: () => window.setTimeout(() => setPalette("commands"), 0) },
          { id: "files", group: "Tela", label: "Abrir arquivo da worktree", hint: hint("arquivo"), run: () => void openFilePalette() },
          { id: "split-right", group: "Divisão", label: "Dividir à direita", hint: hint("dividir.direita"), run: () => splitFocused("right") },
          { id: "split-down", group: "Divisão", label: "Dividir para baixo", hint: hint("dividir.baixo"), run: () => splitFocused("bottom") },
          ...(tiled
            ? [
                { id: "split-close", group: "Divisão", label: "Tirar o painel em foco da divisão", hint: hint("dividir.fechar"), run: () => closePane() },
                { id: "split-join", group: "Divisão", label: "Juntar tudo num painel", hint: hint("dividir.juntar") || placeLabel, run: joinAll },
              ]
            : []),
          ...(focusedSession
            ? [{ id: "search", group: "Tela", label: "Buscar no terminal", hint: hint("buscar"), run: () => setSearchSignal((last) => ({ id: focusedSession.id, n: (last?.n ?? 0) + 1 })) }]
            : []),
          { id: "float", group: "Tela", label: floatOpen ? "Esconder o terminal flutuante" : "Terminal flutuante", hint: hint("flutuante"), run: () => void toggleFloat() },
          { id: "inspector", group: "Tela", label: inspectorOpen ? "Fechar o painel da worktree" : "Painel da worktree", hint: hint("painel"), run: () => setInspectorOpen((v) => !v) },
          { id: "voice", group: "Tela", label: "Ditar para o terminal em foco", hint: hint("ditar"), run: () => dock.current?.toggleVoice() },
          ...commandsHere.map((command) => ({
            id: `cmd-${command.id}`,
            group: "Comandos salvos",
            label: command.nome,
            hint: `${command.tipo === "prompt" ? "prompt" : "$"} ${command.texto.split("\n")[0].slice(0, 60)}`,
            glyph: <span className="mono doc-glyph">{command.tipo === "prompt" ? "✎" : "$"}</span>,
            run: () => runCommand(command),
          })),
          {
            id: "inbox",
            group: "Tela",
            label: "Avisos",
            hint: harness.inbox.unread ? `${harness.inbox.unread} sem ler` : "o sino da barra de título",
            glyph: <Icon d={ICON.bell} size={14} />,
            run: () => setBellOpen(true),
          },
          ...harness.accounts.claude.accounts
            .filter((a) => !a.active)
            .map((a) => ({ id: `acc-claude-${a.id}`, group: "Contas", label: `Usar a conta ${a.name} no Claude Code`, run: () => void harness.run((c) => c.activateAccount("claude", a.id)) })),
          ...harness.accounts.codex.accounts
            .filter((a) => !a.active)
            .map((a) => ({ id: `acc-codex-${a.id}`, group: "Contas", label: `Usar a conta ${a.name} no Codex`, run: () => void harness.run((c) => c.activateAccount("codex", a.id)) })),
          ...allThemes.filter((t) => t !== theme).map((t) => ({ id: `theme-${t}`, group: "Aparência", label: `Tema ${themeLabel(t)}`, run: () => setTheme(t) })),
          { id: "zoom-in", group: "Aparência", label: "Aumentar o zoom", hint: `${hint("zoom.mais")} · agora ${Math.round(appearance.zoom * 100)}%`, run: () => runAction("zoom.mais") },
          { id: "zoom-out", group: "Aparência", label: "Diminuir o zoom", hint: hint("zoom.menos"), run: () => runAction("zoom.menos") },
          { id: "capture", group: "Hoje", label: "Captura rápida", hint: "⌥Espaço de qualquer app", run: openCapture },
          { id: "study", group: "Estudo", label: "Estudo", hint: "Pomodoro e placar", run: () => setView("study") },
          pomodoro.state.phase === "idle"
            ? { id: "pomodoro", group: "Estudo", label: `Começar Pomodoro de ${pomodoro.state.focusMin} min`, run: () => (pomodoro.start(pomodoro.state.subject), setView("study")) }
            : { id: "pomodoro", group: "Estudo", label: "Parar o Pomodoro", hint: pomodoro.label, run: pomodoro.stop },
          { id: "today", group: "Hoje", label: "Hoje", hint: "rotinas do dia, em andamento, aprovações", run: () => setView("today") },
          { id: "routine-new", group: "Hoje", label: "Rotinas", hint: "agendar um agente", run: () => setView("today") },
          { id: "connectors", group: "Conectores", label: "Conectores", hint: "Slack, ClickUp, Notion, GitHub, Google e MCPs", run: () => setView("connectors") },
          {
            id: "agents-board",
            group: "Kanban",
            label: "Painel de agentes",
            hint: "precisa de você, trabalhando, feito, parado",
            run: () => (setView("kanban"), setKanbanRequest((last) => ({ id: (last?.id ?? 0) + 1, agents: true }))),
          },
          { id: "automations", group: "Automações", label: "Automações", hint: "passos ligados: ferramentas, agentes, condições e aprovações", run: () => setView("automations") },
          { id: "brain-search", group: "Brain", label: "Buscar no Brain", hint: "decisões, incidentes, aprendizados, notas", run: () => openNote({ query: "" }) },
          { id: "kanban", group: "Brain", label: "Kanban de projetos", run: () => openTasks() },
          { id: "projetos", group: "Brain", label: "Projetos", hint: "roadmap, kanban e agentes de cada projeto", run: () => openProjetos() },
          { id: "projeto-novo", group: "Brain", label: "Novo projeto", hint: "nasce no Brain com roadmap e kanban", run: () => openProjetos({ novo: true }) },
          { id: "boards", group: "Brain", label: "Quadros", hint: "quadro livre por projeto, o .canvas que abre no Obsidian", run: () => setView("boards") },
          ...(contextPlace ? [{ id: "brain-panel", group: "Brain", label: "Precedentes desta worktree", hint: "painel da worktree → Brain", run: () => (setInspectorOpen(true), setInspectorTab("brain")) }] : []),
          { id: "agents", group: "Ajustes", label: "Agentes", run: () => setView("agents") },
          { id: "settings-accounts", group: "Ajustes", label: "Contas e uso", hint: hint("ajustes"), run: () => (setSection("contas"), setView("settings")) },
          { id: "settings-agents", group: "Ajustes", label: "Agentes e avisos", hint: "permissões, Mac acordado, avisos, desligar", run: () => (setSection("agentes"), setView("settings")) },
          { id: "settings-skills", group: "Ajustes", label: "Skills", run: () => (setSection("skills"), setView("settings")) },
          { id: "settings-resources", group: "Ajustes", label: "Recursos", hint: "memória e CPU do núcleo e das sessões", run: () => (setSection("recursos"), setView("settings")) },
          { id: "settings-voice", group: "Ajustes", label: "Voz", run: () => (setSection("voz"), setView("settings")) },
          { id: "settings-keys", group: "Ajustes", label: "Atalhos", hint: "mudar qualquer atalho", run: () => (setSection("atalhos"), setView("settings")) },
          { id: "settings-commands", group: "Ajustes", label: "Comandos salvos", hint: "comandos e prompts, globais ou do projeto", run: () => (setSection("comandos"), setView("settings")) },
          { id: "settings-look", group: "Ajustes", label: "Aparência e tema do terminal", hint: "temas, importar do Ghostty", run: () => (setSection("aparencia"), setView("settings")) },
          { id: "settings-about", group: "Ajustes", label: "Sobre", run: () => (setSection("sobre"), setView("settings")) },
        ];

  // --- tela --------------------------------------------------------------

  /** Folha de cada aba à vista nesta worktree. */
  const leafOfTab = new Map(leaves(current.root).flatMap((l) => (l.tab ? [[l.tab, l.id] as const] : [])));

  const slotOf = (key: string): Slot => {
    if (floatSession?.id === key) return floatOpen ? "float" : "hidden";
    return leafOfTab.has(key) ? "tile" : "hidden";
  };
  const boxOf = (key: string): CSSProperties | undefined => {
    const id = leafOfTab.get(key);
    const r = id ? rects.get(id) : undefined;
    return r ? boxStyle(r) : undefined;
  };

  const focusSlot = (key: string) => {
    if (!key.startsWith("doc:")) setDockOverride(null);
    if (floatSession?.id === key) return setFloatFocused(true);
    const id = leafOfTab.get(key);
    if (id) focusLeafId(id);
  };

  // --- arrastar abas e divisórias --------------------------------------------------

  const panesRef = useRef<HTMLDivElement>(null);
  /** Folhas em pixels na tela agora (para o arrasto achar o painel sob o ponteiro). */
  const leafAt = (x: number, y: number): TabDrag["target"] => {
    const box = panesRef.current?.getBoundingClientRect();
    if (!box) return null;
    for (const [id, r] of rects) {
      const px = { left: box.left + r.x * box.width, top: box.top + r.y * box.height, width: r.w * box.width, height: r.h * box.height };
      if (x >= px.left && x < px.left + px.width && y >= px.top && y < px.top + px.height) return { leaf: id, zone: dropZone(px, x, y) };
    }
    return null;
  };

  const onTabDrag = (phase: "move" | "end" | "cancel", key: string, x: number, y: number) => {
    if (phase === "cancel") return setTabDrag(null);
    const target = leafAt(x, y);
    if (phase === "move") return setTabDrag({ key, x, y, target });
    setTabDrag(null);
    if (target) dropTab(key, target.leaf, target.zone);
  };

  /** Arrastar a divisória muda a proporção; dois cliques voltam ao meio. */
  const startResize = (event: ReactPointerEvent<HTMLDivElement>, splitId: string, dir: "row" | "col", box: Rect) => {
    if (event.button !== 0) return;
    event.preventDefault();
    const host = panesRef.current?.getBoundingClientRect();
    if (!host) return;
    const handle = event.currentTarget;
    handle.setPointerCapture(event.pointerId);
    setResizing(true);
    const place = placeKey;
    const move = (ev: PointerEvent) => {
      const ratio =
        dir === "row" ? ((ev.clientX - host.left) / host.width - box.x) / box.w : ((ev.clientY - host.top) / host.height - box.y) / box.h;
      updateLayout(place, (layout) => {
        const root = setRatio(layout.root, splitId, ratio);
        return root === layout.root ? layout : { ...layout, root };
      });
    };
    const up = () => {
      handle.removeEventListener("pointermove", move);
      handle.removeEventListener("pointerup", up);
      handle.removeEventListener("pointercancel", up);
      setResizing(false);
    };
    handle.addEventListener("pointermove", move);
    handle.addEventListener("pointerup", up);
    handle.addEventListener("pointercancel", up);
  };

  /** Onde fica a divisória de um nó (6px para pegar com o mouse, centrada na linha de 1px). */
  const dividerStyle = (dir: "row" | "col", box: Rect, ratio: number): CSSProperties => {
    const pct = (n: number) => `${(n * 100).toFixed(4)}%`;
    return dir === "row"
      ? { left: `calc(${pct(box.x + box.w * ratio)} - 3.5px)`, top: pct(box.y), height: pct(box.h), width: "6px" }
      : { top: `calc(${pct(box.y + box.h * ratio)} - 3.5px)`, left: pct(box.x), width: pct(box.w), height: "6px" };
  };

  /** Realce do que soltar a aba faria: o painel todo (trocar) ou a metade do lado (dividir). */
  const dropPreview = (target: NonNullable<TabDrag["target"]>): CSSProperties | undefined => {
    const r = rects.get(target.leaf);
    if (!r) return undefined;
    const half = { ...r };
    if (target.zone === "left") half.w = r.w / 2;
    else if (target.zone === "right") (half.x = r.x + r.w / 2), (half.w = r.w / 2);
    else if (target.zone === "top") half.h = r.h / 2;
    else if (target.zone === "bottom") (half.y = r.y + r.h / 2), (half.h = r.h / 2);
    return boxStyle(half);
  };

  const inspectorSessions = contextPlace ? harness.sessions.filter((s) => placeFor(s.cwd)?.worktree.path === contextPlace.worktree.path) : [];

  /**
   * Menu de contexto de uma aba (v1.8.0). Na aba do painel em foco, dividir puxa outra aba para
   * o lado (como o botão da barra); nas outras, a aba abre ao lado do painel em foco (como
   * arrastá-la até a borda dele).
   */
  const tabMenu = (key: string): MenuEntry[] => {
    const item = tabItems.find((t) => t.key === key);
    if (!item) return [];
    const isFloat = floatSession?.id === key;
    const leaf = leafOfTab.get(key);
    const here = !isFloat && leaf === current.focus;
    const index = tabKeys.indexOf(key);
    const beside = !item.away && !isFloat;
    return [
      { label: "Mostrar", hint: index >= 0 && index < 9 ? `⌘${index + 1}` : undefined, run: () => select(key) },
      "-",
      beside && (here
        ? { label: "Dividir à direita", hint: hint("dividir.direita"), run: () => splitFocused("right") }
        : { label: "Abrir à direita", run: () => dropTab(key, current.focus, "right") }),
      beside && (here
        ? { label: "Dividir para baixo", hint: hint("dividir.baixo"), run: () => splitFocused("bottom") }
        : { label: "Abrir embaixo", run: () => dropTab(key, current.focus, "bottom") }),
      tiled && !!leaf && !item.away && { label: "Tirar da divisão", hint: here ? hint("dividir.fechar") : undefined, run: () => closePane(leaf) },
      "-",
      { label: "Fechar", danger: true, run: () => closeTab(key) },
    ];
  };

  return (
    <div className="app" {...browserDrag}>
      <AppSidebar
        view={view}
        onView={setView}
        client={harness.client}
        agents={harness.agents}
        sessions={tabs}
        focusedId={focusedSession?.id ?? null}
        projects={harness.projects}
        sidebar={harness.sidebar}
        currentProject={selected?.project ?? null}
        usage={harness.usage}
        accounts={harness.accounts}
        connection={harness.connection}
        badges={{ inicio: harness.inbox.unread, conectores: harness.approvals.length }}
        profile={profileName}
        theme={theme}
        pomodoro={pomodoro.state.phase !== "idle" ? { label: pomodoro.label, phase: pomodoro.state.phase } : null}
        bell={{
          items: harness.inbox.items,
          unread: harness.inbox.unread,
          open: bellOpen,
          onToggle: () => setBellOpen((v) => !v),
          onClose: closeBell,
          onPick: openNotice,
          onMarkAllRead: harness.inbox.markAllRead,
          onClear: harness.inbox.clear,
          onAction: runNoticeAction,
        }}
        onPalette={() => setPalette("all")}
        onOpenSession={(id) => {
          setView("term");
          select(id);
        }}
        onNewAgent={() => {
          setView("agents");
          setAgentsRequest((last) => ({ id: (last?.id ?? 0) + 1, novo: true }));
        }}
        onProject={(project) => {
          setView("term");
          if (!project) return;
          const main = wt.byProject[project.id]?.find((w) => w.main) ?? wt.byProject[project.id]?.[0];
          setSelected({ project: project.id, path: main?.path ?? project.path });
        }}
        onOpenAccounts={() => {
          setSection("contas");
          setView("settings");
        }}
        onProfile={() => (setSection("perfis"), setView("settings"))}
        onCycleTheme={() => setTheme(allThemes[(allThemes.indexOf(theme) + 1) % allThemes.length])}
        onPomodoro={() => setView("study")}
      />
      <div className="app-stage">
      {/* Sem barra de título (v1.9.0): esta faixa fina no topo arrasta a janela. */}
      <div className="drag-strip" data-tauri-drag-region aria-hidden="true" />
      {harness.coreVersion && harness.coreVersion !== __APP_VERSION__ && <CoreVersionBanner core={harness.coreVersion} open={openSessions} />}
      <UpdateCover client={harness.client} />
      <div className="body">
        {view === "settings" && (
          <Settings
            section={section}
            onSection={setSection}
            client={harness.client}
            accounts={harness.accounts}
            usage={harness.usage}
            theme={theme}
            onTheme={setTheme}
            language={language}
            onLanguage={setLanguage}
            run={harness.run}
            onOpenSession={(provider, accountId, title) => {
              setView("term");
              void create(provider, { account: accountId, title });
            }}
            prefs={harness.prefs}
            onSavePrefs={harness.savePrefs}
            openSessions={openSessions}
            skillsCwd={contextPlace?.worktree.path ?? ""}
            skillsCwdLabel={contextPlace ? `${contextPlace.project.name} · ${wtName(contextPlace.worktree)}` : null}
            onCloseSession={harness.close}
            onGoToSession={(id) => select(id)}
            keymap={harness.keymap}
            keymapFile={harness.keymapFile}
            onSaveKeymap={harness.saveKeymap}
            onReloadKeymap={() => void harness.reloadKeymap()}
            commands={harness.commands}
            projects={harness.projects}
            currentProject={projectPath}
            onRunCommand={runCommand}
            termTheme={termTheme}
            onTermTheme={setTermTheme}
            appThemes={appThemes}
            appearance={appearance}
            onAppearance={setAppearance}
            profiles={profiles}
            defaultProfile={defaultProfile}
            onDefaultProfile={setDefaultProfile}
            linkTarget={linkTarget}
            onLinkTarget={setLinkTarget}
            openTabs={(id) => docs.filter((d) => d.type === "web" && (d.profile ?? "padrao") === id).length}
            onCloseProfileTabs={(id) => setDocs((current) => current.filter((d) => !(d.type === "web" && (d.profile ?? "padrao") === id)))}
            onUpdateStarted={(session) => {
              harness.adopt(session);
              select(session.id, placeKeyOf(session.cwd));
              setToast("Atualizando num terminal à vista. Quando terminar, feche e abra a MÊTIS.");
            }}
          />
        )}
        {view === "agents" && (
          <Agents
            client={harness.client}
            agents={harness.agents}
            accounts={harness.accounts}
            run={harness.run}
            onLaunch={(agent) => void launchFromAgents(agent)}
            onTest={(draft) => {
              setView("term");
              if (draft.cli === "outra") {
                setToast("Salve o agente para testar outra CLI: o teste sem salvar é só do Claude e do Codex.");
                return;
              }
              void create(draft.cli, {
                cwd: draft.folder || null,
                title: `${draft.name} (teste)`,
                draft: { name: draft.name, cli: draft.cli, model: draft.model, folder: draft.folder, prompt: draft.prompt },
              });
            }}
            connectors={harness.connectors ?? []}
            sessions={harness.sessions}
            events={harness.agentEvents}
            tick={harness.routinesTick}
            onOpenSession={openFromAgents}
            request={agentsRequest}
          />
        )}
        {view === "study" && (
          <StudyView
            client={harness.client}
            tick={harness.routinesTick + harness.brainTick}
            pomodoro={pomodoro}
            agents={harness.agents}
            onOpenAgents={() => setView("agents")}
            onSession={(session) => {
              harness.adopt(session);
              setView("term");
              select(session.id, placeKeyOf(session.cwd));
            }}
            onOpenNote={(title) => openNote({ title })}
            sessions={harness.sessions}
            onAdopt={(session) => harness.adopt(session)}
            onOpenSession={(id) => (setView("term"), select(id))}
            peekRequest={studyPeek}
            onPeekUsed={() => setStudyPeek(null)}
            onError={setToast}
            theme={theme}
            notebookTick={harness.notebookTick}
            webInfo={webInfo[STUDY_WEB_LABEL]}
            covered={overlayOpen}
            browserProfiles={profiles}
            defaultProfile={defaultProfile}
            onWebDesign={(on) => {
              setWebInfo((all) => ({ ...all, [STUDY_WEB_LABEL]: { ...(all[STUDY_WEB_LABEL] ?? { url: "about:blank", title: null, loading: false }), design: on } }));
              void browser.design(STUDY_WEB_LABEL, on).catch((cause) => setToast(String(cause)));
            }}
            onWebDevice={(id) =>
              setWebInfo((all) => ({ ...all, [STUDY_WEB_LABEL]: { ...(all[STUDY_WEB_LABEL] ?? { url: "about:blank", title: null, loading: false, design: false }), device: id } }))
            }
            onLink={(url, external) => {
              if (external !== (linkTarget === "mac")) void openExternal(url);
              else {
                openWeb(url);
                setView("term");
              }
            }}
            onOpenFile={(path, cwd) => {
              openChatFile(path, cwd);
              setView("term");
            }}
          />
        )}
        {view === "today" && (
          <TodayView
            client={harness.client}
            tick={harness.routinesTick + harness.brainTick}
            agents={harness.agents}
            sessions={harness.sessions}
            approvals={harness.approvals}
            hasSlack={(harness.connectors ?? []).some((a) => a.kind === "slack")}
            onOpenSession={select}
            onOpenTasks={(project) => openTasks(project)}
            onDecide={decide}
            onToast={setToast}
            suggestionsTick={harness.suggestionsTick}
            onOpenNote={(title) => openNote({ title })}
            usage={harness.usage}
            accounts={harness.accounts}
            onOpenAccounts={() => {
              setSection("contas");
              setView("settings");
            }}
            events={harness.agentEvents}
            connectors={harness.connectors ?? []}
            onView={setView}
            onOpenKanban={(project) => {
              setView("kanban");
              setKanbanRequest((last) => ({ id: (last?.id ?? 0) + 1, ...(project ? { project } : {}) }));
            }}
          />
        )}
        {view === "connectors" && (
          <ConnectorsView
            client={harness.client}
            accounts={harness.connectors}
            approvals={harness.approvals}
            activity={harness.activity}
            onActivity={harness.setActivity}
            onDecide={decide}
            onToast={setToast}
            events={harness.agentEvents}
            onEvents={harness.setAgentEvents}
            onOpenSession={(id) => (setView("term"), select(id))}
            agents={harness.agents}
            onSaveAgent={(agent, connectors) => void harness.run((c) => c.updateAgent(agent.id, { ...toDraft(agent), connectors }))}
          />
        )}
        {view === "automations" && (
          <AutomationsView
            client={harness.client}
            agents={harness.agents}
            tick={harness.automationTick}
            event={harness.automationEvent}
            onOpenSession={select}
            onToast={setToast}
            mcpAccounts={(harness.connectors ?? []).filter((a) => a.kind === "mcp")}
          />
        )}
        {view === "artifacts" && <ArtifactsView client={harness.client} onOpenBeside={(url) => void openArtifact(url)} onToast={setToast} />}
        {view === "boards" && (
          <BoardsView
            client={harness.client}
            sessions={harness.sessions}
            agents={harness.agents}
            onOpenSession={select}
            onOpenNote={(target) => openNote(target)}
            onOpenTasks={(project) => openTasks(project)}
            onOpenWeb={(url, design) => openWeb(url, { design })}
            onNewSession={(kind, cwd, agent) => create(kind, { cwd, agent })}
            onToast={setToast}
          />
        )}
        {view === "brain" && (
          <BrainView
            client={harness.client}
            tick={harness.brainTick}
            request={brainRequest}
            projects={boardNames}
            onOpenTasks={(project) => openTasks(project)}
            onError={setToast}
            suggestionsTick={harness.suggestionsTick}
            onOpenTab={openNoteTab}
            sessions={harness.sessions}
            agents={harness.agents}
            onOpenSession={(id) => (setView("term"), select(id))}
            onStart={harness.create}
          />
        )}
        {view === "projects" && (
          <ProjetosView
            client={harness.client}
            tick={harness.brainTick}
            agents={harness.agents}
            request={projetosRequest}
            onOpenNote={(target) => openNote(target)}
            onOpenTasks={(project) => openTasks(project)}
            onOpenTerminals={(project) => void openBoardProject(project)}
            onRunAgent={(agent, texto, pasta, project) => void runProjectAgent(agent, texto, pasta, project)}
            onOpenAgents={() => setView("agents")}
            onError={setToast}
          />
        )}
        {view === "kanban" && (
          <KanbanView
            client={harness.client}
            tick={harness.brainTick}
            request={kanbanRequest}
            onOpenNote={(title) => openNote({ title })}
            onOpenProject={(project) => void openBoardProject(project)}
            onRunTask={(project, task, settings) => void runTask(project, task, settings)}
            onRunIssue={(project, issue) => void runIssue(project, issue)}
            onOpenUrl={(url) => openWeb(url)}
            onError={setToast}
            onOpenSession={(id) => (setView("term"), select(id))}
            clickupAccounts={(harness.connectors ?? []).filter((a) => a.kind === "clickup")}
            auto={harness.kanbanAuto}
            onAuto={harness.setKanbanAuto}
            lotes={harness.kanbanLotes}
            onLotes={harness.setKanbanLotes}
            agents={harness.agents}
            onTerminals={() => setView("term")}
          />
        )}
        {view === "term" && (
          <Sidebar
            client={harness.client}
            projects={harness.projects}
            worktrees={wt.byProject}
            worktreeErrors={wt.errors}
            sessions={tabs}
            agents={harness.agents}
            accounts={harness.accounts}
            focusedId={focusedSession?.id ?? null}
            selected={selected}
            folder={folder}
            ready={ready}
            error={harness.error}
            accountName={accountName}
            onSelectPlace={setSelected}
            onFolder={setFolder}
            onCreate={(kind) => void create(kind)}
            onWeb={() => openWeb()}
            onLaunchAgent={launchAgent}
            onSelect={select}
            onClose={harness.close}
            onOpenAddProject={() => setProjectDialog({ kind: "add" })}
            onNewWorkspace={(projectId) => setProjectDialog({ kind: "workspace", project: projectId ?? selected?.project ?? null })}
            onRemoveProject={(project) => {
              void harness.run((c) => c.removeProject(project.id)).then(() => setToast(`${project.name} saiu da lista; o repositório continua no disco.`));
              if (selected?.project === project.id) setSelected(null);
            }}
            onDeleteWorktree={(project, worktree) => setPendingDelete({ project, worktree, force: false, reason: null, busyTerminals: [] })}
            onAccounts={() => {
              setSection("contas");
              setView("settings");
            }}
            onAgents={() => setView("agents")}
            onDismissError={() => harness.setError(null)}
            sidebar={harness.sidebar}
            onPin={(path, fixo) => void harness.run((c) => c.patchSidebar({ fixar: { caminho: path, fixo } })).then((state) => state && harness.setSidebar(state))}
            onAlias={(path, nome) => void harness.run((c) => c.patchSidebar({ nome: { caminho: path, nome } })).then((state) => state && harness.setSidebar(state))}
            onColor={(projeto, cor) => void harness.run((c) => c.patchSidebar({ cor: { projeto, cor } })).then((state) => state && harness.setSidebar(state))}
            onRenameSession={(id, titulo) => void harness.run((c) => c.renameSession(id, titulo))}
            onTasks={() => {
              setView("kanban");
              const name = contextPlace?.project.name;
              setKanbanRequest((last) => ({ id: (last?.id ?? 0) + 1, tasks: true, ...(name && boardNames.includes(name) ? { project: name } : {}) }));
            }}
            onRoutines={() => setView("today")}
          />
        )}
        {/* Os terminais ficam sempre montados; nas outras telas, só somem. */}
        <main className="main" hidden={view !== "term"}>
          {tabItems.length > 0 && (
            <Tabs
              items={tabItems}
              visible={visibleTabs(current.root)}
              focusedKey={focusedKey}
              tiled={tiled}
              floatOpen={floatOpen}
              inspectorOpen={inspectorOpen}
              hints={{ split: hint("dividir.direita"), splitDown: hint("dividir.baixo"), float: hint("flutuante"), panel: hint("painel"), palette: hint("paleta") }}
              onSelect={(key) => select(key)}
              onClose={closeTab}
              onSplit={splitFocused}
              onDrag={onTabDrag}
              onToggleFloat={() => void toggleFloat()}
              onToggleInspector={() => setInspectorOpen((v) => !v)}
              onPalette={() => setPalette("all")}
              menuFor={tabMenu}
            />
          )}
          <div className="workspace">
            <div className="panes" ref={panesRef} data-split={tiled ? "true" : undefined} data-resizing={resizing ? "true" : undefined}>
              {harness.client &&
                harness.sessions.map((session) => {
                  const slot = slotOf(session.id);
                  const agent = agentById(session.agent);
                  const place = placeFor(session.cwd);
                  return (
                    <TerminalView
                      key={session.id}
                      session={session}
                      client={harness.client!}
                      theme={theme}
                      slot={slot}
                      box={boxOf(session.id)}
                      focused={session.id === focusedKey}
                      tiled={tiled}
                      colors={termTheme?.cores ?? customOf(theme)?.terminal ?? null}
                      font={appearance}
                      searchSignal={searchSignal?.id === session.id ? searchSignal.n : undefined}
                      viewSignal={viewSignal?.id === session.id ? viewSignal.n : undefined}
                      defaultView={harness.prefs?.vista_agente ?? "conversa"}
                      onOpenFile={(path) => openChatFile(path, session.cwd)}
                      accountName={accountName(session)}
                      badge={agent ? <AgentSprite agent={agent} client={harness.client} size={16} /> : undefined}
                      place={place ? `${place.project.name} · ${wtName(place.worktree)}` : null}
                      dropping={drop === session.id}
                      onLink={(url, external) => (external !== (linkTarget === "mac") ? void openExternal(url) : void openWeb(url, { root: place?.worktree.path }))}
                      onFocus={() => focusSlot(session.id)}
                      readOnly={session.kind !== "shell"}
                      onTyped={(text) => {
                        focusSlot(session.id);
                        window.setTimeout(() => dock.current?.type(text), 0);
                      }}
                      onPasteFiles={(files) => {
                        focusSlot(session.id);
                        // Agente: o print vira anexo na barra do próprio painel. Shell: o caminho
                        // é colado no terminal, como no arrastar.
                        const own = docks.current.get(session.id);
                        if (own) return own.attach(files);
                        void harness
                          .run((core) => Promise.all(files.map((file) => core.upload(file, file.name))))
                          .then((paths) => paths && deliverPaths(session.id, paths));
                      }}
                      onFocusInput={() => dock.current?.focus()}
                      corner={
                        session.kind !== "shell" && slot !== "float" ? (
                          <MiniMap
                            client={harness.client!}
                            sessionId={session.id}
                            tick={(harness.sessionMapTicks[session.id] ?? 0) + harness.brainTick}
                            onOpenNote={(title) => openNote({ title })}
                          />
                        ) : undefined
                      }
                      onHide={
                        slot === "float"
                          ? () => setFloatOpen(false)
                          : tiled && slot === "tile"
                            ? () => closePane(leafOfTab.get(session.id))
                            : undefined
                      }
                      onRestart={session.kind !== "shell" ? (continuar) => restartAgent(session, continuar) : undefined}
                      onHandOff={session.kind !== "shell" ? (nota) => handOffAgent(session, nota) : undefined}
                      quotaHint={quotaHint(session)}
                      onClose={() => closeTab(session.id)}
                      onHistory={() => setHistoryOpen(true)}
                      footer={
                        // Todo painel de agente tem a própria barra, o flutuante também (ele é só de leitura).
                        session.kind !== "shell" ? (
                          <Dock
                            ref={(handle) => {
                              if (handle) docks.current.set(session.id, handle);
                              else docks.current.delete(session.id);
                            }}
                            client={harness.client}
                            target={session}
                            targetAccount={accountName(session)}
                            language={language}
                            dropping={drop === `dock:${session.id}`}
                            compact
                            onSettings={(ajustes) => replaceSession(session, async () => (await harness.client!.sessionSettings(session.id, ajustes)).sessao)}
                          />
                        ) : undefined
                      }
                    />
                  );
                })}
              {harness.client &&
                docs.map((doc) => {
                  const slot = slotOf(doc.key);
                  const docSlot = slot === "float" ? "hidden" : slot;
                  if (doc.type === "artifact") {
                    return (
                      <ArtifactView
                        key={doc.key}
                        tabKey={doc.key}
                        url={doc.path}
                        client={harness.client!}
                        slot={docSlot}
                        box={boxOf(doc.key)}
                        focused={doc.key === focusedKey}
                        expanded={!tiled}
                        onFocus={() => focusSlot(doc.key)}
                        onClose={() => closeTab(doc.key)}
                        onExpand={() => toggleArtifactWide(doc.key)}
                        onToast={setToast}
                        onTitle={(title) => setWebInfo((all) => (all[doc.label!] && all[doc.label!].title !== title ? { ...all, [doc.label!]: { ...all[doc.label!], title } } : all))}
                      />
                    );
                  }
                  if (doc.type === "web") {
                    return (
                      <BrowserView
                        key={doc.key}
                        label={doc.label!}
                        initialUrl={doc.path}
                        incognito={!!doc.incognito}
                        info={webInfo[doc.label!]}
                        profileId={doc.profile ?? "padrao"}
                        profiles={profiles}
                        keepAlive={!!webInfo[doc.label!]?.agentAt}
                        onProfile={(id) => setDocs((current) => current.map((d) => (d.key === doc.key ? { ...d, profile: id } : d)))}
                        onDevice={(id) => setWebInfo((current) => ({ ...current, [doc.label!]: { ...current[doc.label!], device: id } }))}
                        shown={docSlot !== "hidden" && view === "term" && !overlayOpen}
                        slot={docSlot}
                        box={boxOf(doc.key)}
                        focused={doc.key === focusedKey}
                        focusUrlSignal={urlFocusTick}
                        onFocus={() => focusSlot(doc.key)}
                        onDesign={(on) => setDesign(doc, on)}
                        onError={setToast}
                      />
                    );
                  }
                  return (
                    <DocView
                      key={doc.key}
                      doc={doc}
                      theme={theme}
                      client={harness.client!}
                      visible={docSlot !== "hidden" && view === "term"}
                      focused={doc.key === focusedKey && tiled}
                      slot={docSlot}
                      box={boxOf(doc.key)}
                      notes={notes[doc.root] ?? []}
                      onAddNote={(note) => addNote(doc.root, note)}
                      onRemoveNote={(id) => removeNote(doc.root, id)}
                      onFocus={() => focusSlot(doc.key)}
                      onOpenFile={(path) => openFile(path, doc.root)}
                      onError={setToast}
                      onGitChanged={() => {
                        setGitTick((n) => n + 1);
                        void wt.refresh();
                      }}
                      onAgent={(prompt) => void askAgent(prompt, doc.root)}
                      onOpenNote={(title) => openNote({ title })}
                    />
                  );
                })}
              {/* Painéis vazios da divisão: escolher uma aba ou abrir algo ali. */}
              {tiled &&
                leaves(current.root)
                  .filter((l) => !l.tab)
                  .map((l) => (
                    <div
                      key={l.id}
                      className="pane pane-empty"
                      data-slot="tile"
                      style={boxStyle(rects.get(l.id)!)}
                      onMouseDown={() => focusLeafId(l.id)}
                      data-focused={l.id === current.focus && !floatFocused ? "true" : undefined}
                    >
                      <button type="button" className="icon-btn pane-empty-close" title={`Tirar da divisão (${hint("dividir.fechar")})`} onClick={() => closePane(l.id)}>
                        <Icon d={ICON.close} size={13} strokeWidth={2} />
                      </button>
                      <span className="small">Painel vazio. Arraste uma aba para cá, escolha uma aba ou abra aqui:</span>
                      <div className="pane-empty-buttons">
                        {(["claude", "codex", "shell"] as SessionKind[]).map((kind) => (
                          <button key={kind} type="button" className="btn" disabled={!ready} onClick={() => void create(kind)}>
                            <KindIcon kind={kind} /> {KIND_LABEL[kind]}
                          </button>
                        ))}
                        <button type="button" className="btn" onClick={() => openWeb()}>
                          ◍ Navegador
                        </button>
                      </div>
                    </div>
                  ))}
              {!tiled && !focusLeaf.tab && (
                <div className="empty">
                  <h1>{tabItems.length === 0 ? "Nenhum terminal aberto" : "Nada aberto aqui"}</h1>
                  <p>
                    {tabItems.length > 0
                      ? `Os terminais abertos são de outras worktrees (na barra de abas, em cinza). Abra um em ${placeLabel}:`
                      : harness.projects.length === 0
                        ? "Adicione um projeto na barra lateral para trabalhar por worktree, ou abra um terminal numa pasta qualquer."
                        : "Escolha uma worktree na barra lateral e abra o Claude Code, o Codex ou um agente nela."}
                  </p>
                  <div className="pane-empty-buttons">
                    <button type="button" className="btn primary" disabled={!ready} onClick={() => void create("claude")}>
                      <KindIcon kind="claude" size={15} /> Claude Code
                    </button>
                    <button type="button" className="btn" disabled={!ready} onClick={() => void create("codex")}>
                      <KindIcon kind="codex" size={15} /> Codex
                    </button>
                    <button type="button" className="btn" disabled={!ready} onClick={() => void create("shell")}>
                      &gt;_ Shell
                    </button>
                    <button type="button" className="btn" onClick={() => openWeb()}>
                      ◍ Navegador
                    </button>
                  </div>
                  <button type="button" className="link-btn empty-history" disabled={!ready} onClick={() => setHistoryOpen(true)}>
                    <Icon d={ICON.history} size={13} /> Retomar uma conversa…
                  </button>
                  <span className="small">
                    {!ready
                      ? harness.connection === "offline"
                        ? "núcleo fora do ar"
                        : "conectando ao núcleo…"
                      : `em ${selectedPlace ? `${selectedPlace.project.name} · ${wtName(selectedPlace.worktree)}` : folder.trim() || "~"} · ${hint("paleta")} para tudo · ${hint("pular")} para pular`}
                  </span>
                </div>
              )}
              {/* Divisórias: arrastar muda a proporção, dois cliques voltam ao meio. */}
              {dividers.map((d) => (
                <div
                  key={d.id}
                  className="pane-divider"
                  data-dir={d.dir}
                  role="separator"
                  aria-orientation={d.dir === "row" ? "vertical" : "horizontal"}
                  title="Arraste para mudar o tamanho · dois cliques voltam ao meio"
                  style={dividerStyle(d.dir, d.box, d.ratio)}
                  onPointerDown={(event) => startResize(event, d.id, d.dir, d.box)}
                  onDoubleClick={() => updateLayout(placeKey, (layout) => ({ ...layout, root: setRatio(layout.root, d.id, 0.5) }))}
                />
              ))}
              {tabDrag && (
                <>
                  <div className="tab-drop-cover" />
                  {tabDrag.target && <div className="tab-drop-preview" data-zone={tabDrag.target.zone} style={dropPreview(tabDrag.target)} />}
                </>
              )}
              {/* Sem abas não há barra de abas, e era nela o único botão do painel: ele fica aqui, no mesmo canto. */}
              {tabItems.length === 0 && !inspectorOpen && (
                <button
                  type="button"
                  className="icon-btn panel-reopen"
                  title="Mudanças, arquivos, portas e Brain da worktree (⌘⇧B)"
                  aria-label="Abrir o painel da worktree"
                  onClick={() => setInspectorOpen(true)}
                >
                  <Icon d={ICON.panel} size={15} />
                </button>
              )}
            </div>
            {inspectorOpen && (
              <Inspector
                client={harness.client}
                place={contextPlace}
                tab={inspectorTab}
                onTab={setInspectorTab}
                sessions={inspectorSessions}
                notes={contextNotes}
                tick={gitTick}
                onOpenDiff={openDiff}
                onOpenConflict={openConflict}
                onAgent={(prompt) => void askAgent(prompt)}
                onSession={(session) => {
                  harness.adopt(session);
                  select(session.id, placeKeyOf(session.cwd));
                }}
                prefs={harness.prefs}
                onOpenUrl={(url) => openWeb(url, { root: contextPlace?.worktree.path })}
                onOpenFile={(path) => openFile(path)}
                onAskCommit={(staged) => void askCommit(staged)}
                onSendNotes={() => void sendNotes()}
                onClearNotes={() => {
                  if (contextPlace) setNotes((all) => ({ ...all, [contextPlace.worktree.path]: [] }));
                }}
                onChanged={() => {
                  setGitTick((n) => n + 1);
                  void wt.refresh();
                }}
                onError={(message) => harness.setError(message)}
                onClose={() => setInspectorOpen(false)}
                brainTick={harness.brainTick}
                codeGraphEvent={harness.codeGraphEvent}
                onOpenNote={(title) => openNote({ title })}
                onOpenTasks={(project) => openTasks(project)}
                suggestionsTick={harness.suggestionsTick}
                contextSession={dockTarget}
                onNotice={setToast}
                approvals={harness.approvals}
                onDecide={decide}
              />
            )}
          </div>
        </main>
      </div>
      {view === "term" && (
        <StatusBar
          client={harness.client}
          usage={harness.usage}
          accounts={harness.accounts}
          active={dockTarget}
          connection={harness.connection}
          onOpenAccounts={() => {
            setSection("contas");
            setView("settings");
          }}
          onOpenContext={() => {
            setView("term");
            setInspectorOpen(true);
            setInspectorTab("context");
          }}
          onOpenResources={() => {
            setSection("recursos");
            setView("settings");
          }}
        />
      )}
      </div>
      {projectDialog?.kind === "add" && (
        <AddProjectDialog
          client={harness.client}
          onClose={() => setProjectDialog(null)}
          onAddPath={addProjectPath}
          onAdded={projectAdded}
          onError={(message) => harness.setError(message)}
          onBrainProject={() => (setProjectDialog(null), openProjetos({ novo: true }))}
        />
      )}
      {projectDialog?.kind === "workspace" && (
        <NewWorkspaceDialog
          client={harness.client}
          projects={harness.projects}
          colors={harness.sidebar.cores}
          agents={harness.agents}
          initialProject={projectDialog.project}
          onClose={() => setProjectDialog(null)}
          onAddProject={() => setProjectDialog({ kind: "add", back: true })}
          onCreate={createWorkspace}
        />
      )}
      {historyOpen && (
        <HistoryPanel
          client={harness.client}
          here={contextPlace?.worktree.path ?? ""}
          hereLabel={contextPlace ? wtName(contextPlace.worktree) : null}
          onResume={resumeConversation}
          onClose={() => setHistoryOpen(false)}
        />
      )}
      {palette && (
        <Palette
          key={palette}
          items={paletteItems}
          extra={palette === "all" ? paletteExtra : undefined}
          onClose={() => setPalette(null)}
          placeholder={
            palette === "files"
              ? "Abrir arquivo…"
              : palette === "jump"
                ? "Pular para uma aba, worktree ou tela…"
                : palette === "commands"
                  ? "Rodar um comando salvo…"
                  : undefined
          }
        />
      )}
      {tabDrag && tabByKey.get(tabDrag.key) && (
        <div className="tab-drag-ghost" style={{ left: tabDrag.x + 12, top: tabDrag.y + 10 }}>
          {tabByKey.get(tabDrag.key)!.glyph} {tabByKey.get(tabDrag.key)!.title}
          <span className="small">
            {!tabDrag.target
              ? "solte num painel"
              : tabDrag.target.zone === "center"
                ? "mostrar aqui"
                : `dividir: ${{ left: "à esquerda", right: "à direita", top: "em cima", bottom: "embaixo" }[tabDrag.target.zone]}`}
          </span>
        </div>
      )}
      {pendingDelete && (
        <Confirm
          title={`Apagar a worktree ${wtName(pendingDelete.worktree)}?`}
          confirmLabel={pendingDelete.busyTerminals.length ? "Fechar terminais e apagar" : pendingDelete.force ? "Apagar mesmo assim" : "Apagar"}
          danger
          busy={deleting}
          onCancel={() => setPendingDelete(null)}
          onConfirm={() => void confirmDelete(pendingDelete.busyTerminals.length > 0)}
        >
          <p className="mono small">{shortPath(pendingDelete.worktree.path)}</p>
          <p>
            A pasta sai do disco. O branch <b>{pendingDelete.worktree.branch ?? "—"}</b> sai junto se já foi juntado; se tiver commits só
            dele, fica guardado.
          </p>
          {pendingDelete.reason && <div className="error-box">{pendingDelete.reason}</div>}
        </Confirm>
      )}
      {harness.approvals.length > 0 && view !== "connectors" && (
        <div className="approval-float">
          <ApprovalCard approval={harness.approvals[0]} onDecide={decide} agents={harness.agents} client={harness.client} />
          {harness.approvals.length > 1 && (
            <button type="button" className="link-btn approval-more" onClick={() => setView("connectors")}>
              mais {harness.approvals.length - 1} aguardando
            </button>
          )}
        </div>
      )}
      {toast && (
        <div className="toast" role="status" onClick={() => setToast(null)}>
          {toast}
        </div>
      )}
      <ContextMenuHost />
      <TooltipHost />
    </div>
  );
}
