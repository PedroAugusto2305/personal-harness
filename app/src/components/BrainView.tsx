import { useEffect, useMemo, useRef, useState, type CSSProperties } from "react";
import { KindIcon } from "./KindIcon";
import { ICON, ICON_FILL, Icon } from "../icons";
import { openExternal } from "../lib/browser";
import type { CoreClient, NewSessionOptions } from "../lib/core";
import { renderNote, snippetParts } from "../lib/obsidian";
import type { Agent, BrainGraphData, BrainHit, BrainNote, SemanticStatus, Session, SessionKind, Suggestion } from "../types";
import { AgentAvatar } from "./AgentSprite";
import { BrainGraph } from "./BrainGraph";
import { BR, KindGlyph, RECORD_KINDS, kindMeta } from "./brainKinds";
import { NoteEditor } from "./NoteEditor";
import { SessionPeek } from "./SessionPeek";
import { SuggestionCard } from "./SuggestionCard";
import { VaultTree } from "./VaultTree";
import "./brain.css";
import { Select } from "../ui/Select";

/** Pedido vindo de fora da tela (kanban, painel da worktree, ⌘K): abrir uma nota ou buscar. */
export interface BrainRequest {
  id: number;
  title?: string;
  path?: string;
  query?: string;
}

interface Props {
  client: CoreClient | null;
  tick: number;
  request: BrainRequest | null;
  projects: string[];
  onOpenTasks: (project: string) => void;
  onError: (message: string) => void;
  suggestionsTick: number;
  /** v0.9.7: abre a nota para editar numa aba ao lado dos terminais. */
  onOpenTab: (path: string) => void;
  /** v0.9.9: a gaveta de conversas com os agentes. */
  sessions: Session[];
  agents: Agent[];
  onOpenSession: (id: string) => void;
  onStart: (kind: SessionKind, cwd: string, options: NewSessionOptions) => Promise<Session | null>;
}

const FILTERS: { key: string; label: string; tipos: string[] }[] = [
  { key: "tudo", label: "Tudo", tipos: [] },
  { key: "decisao", label: "Decisões", tipos: ["decisao"] },
  { key: "incidente", label: "Incidentes", tipos: ["incidente"] },
  { key: "aprendizado", label: "Aprendizados", tipos: ["aprendizado"] },
  { key: "entrega", label: "Entregas", tipos: ["entrega"] },
  { key: "projeto", label: "Projetos", tipos: ["projeto"] },
  { key: "conhecimento", label: "Conhecimento", tipos: ["permanente", "literatura", "moc"] },
];

/** v1.9.0: os quatro registros viram os contadores do topo; a fileira de filtros fica com o resto. */
const ROW_FILTERS = FILTERS.filter((f) => !(RECORD_KINDS as readonly string[]).includes(f.key));

/** Sem busca, a lista mostra os registros mais recentes. */
const RECENT_TYPES = ["decisao", "incidente", "aprendizado", "entrega"];

export function Snippet({ text }: { text: string }) {
  return (
    <>
      {snippetParts(text).map((part, i) => (part.hit ? <mark key={i}>{part.text}</mark> : <span key={i}>{part.text}</span>))}
    </>
  );
}

export function HitRow({ hit, active, onOpen }: { hit: BrainHit; active?: boolean; onOpen: () => void }) {
  const preview = hit.snippet || hit.resumo;
  return (
    <button type="button" className="brain-hit" aria-current={active ? "true" : undefined} onClick={onOpen}>
      <span className="brain-hit-title">
        <KindGlyph tipo={hit.tipo} size={14} />
        <span>{hit.title}</span>
      </span>
      <span className="brain-hit-meta mono">{[kindMeta(hit.tipo).label, hit.projeto, hit.status, hit.data].filter(Boolean).join(" · ")}</span>
      {preview && (
        <span className="brain-hit-snippet">
          <Snippet text={preview.slice(0, 260)} />
        </span>
      )}
    </button>
  );
}

const TABS_KEY = "harness.brain.tabs";

function storedTabs(): string[] {
  try {
    const raw = JSON.parse(localStorage.getItem(TABS_KEY) || "[]");
    return Array.isArray(raw) ? raw.filter((x) => typeof x === "string").slice(0, 12) : [];
  } catch {
    return [];
  }
}

const titleOf = (path: string) => path.split("/").pop()!.replace(/\.md$/, "");

const MONTHS = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"];

/** "2026-12-02" → "2 dez 2026"; o resto fica como veio. */
function shortDate(value: string | undefined): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(value ?? "");
  return m ? `${Number(m[3])} ${MONTHS[Number(m[2]) - 1] ?? m[2]} ${m[1]}` : (value ?? "");
}

/** Como a sessão chegou à nota (o mesmo vocabulário do mini-mapa do terminal). */
const VIA_LABEL: Record<string, string> = {
  início: "no início",
  precedente: "precedente",
  leitura: "leu",
  busca: "achou na busca",
  conflito: "checou",
  sugestão: "sugestão",
  registro: "registrou",
};

type View = "nota" | "grafo";

export function BrainView({ client, tick, request, projects, onOpenTasks, onError, suggestionsTick, onOpenTab, sessions, agents, onOpenSession, onStart }: Props) {
  const [editing, setEditing] = useState(false);
  const [query, setQuery] = useState("");
  const [filter, setFilter] = useState("tudo");
  const [project, setProject] = useState("");
  const [hits, setHits] = useState<BrainHit[]>([]);
  const [searching, setSearching] = useState(false);
  const [note, setNote] = useState<BrainNote | null>(null);
  const [missing, setMissing] = useState<Set<string>>(new Set());
  const [vault, setVault] = useState<{ vault: string; total: number; available: boolean; types?: Record<string, number> } | null>(null);
  const [semantic, setSemantic] = useState<SemanticStatus | null>(null);
  const [scanning, setScanning] = useState(false);
  const [related, setRelated] = useState<Suggestion[]>([]);
  const [pending, setPending] = useState<Suggestion[]>([]);
  /** v1.9.0: Notas (a nota aberta, a vizinhança e onde ela serve) ou Grafo (o vault inteiro). */
  const [view, setView] = useState<View>("grafo");
  /** As notas abertas (abas, lembradas entre aberturas) e a que está no leitor. */
  const [tabs, setTabs] = useState<string[]>(storedTabs);
  const [active, setActive] = useState<string | null>(null);
  /** A última nota aberta: fica marcada no grafo e na árvore. */
  const [lastPath, setLastPath] = useState<string | null>(null);
  /** O grafo inteiro, só para a vizinhança da nota (o grafo grande lê o dele). */
  const [graph, setGraph] = useState<BrainGraphData | null>(null);
  const [readers, setReaders] = useState<{ session: Session; via: string[] }[]>([]);
  const [drawer, setDrawer] = useState(false);
  const [peek, setPeek] = useState<string | null>(null);
  const [ask, setAsk] = useState("");
  const body = useRef<HTMLDivElement>(null);
  const searchBox = useRef<HTMLInputElement>(null);
  const askBox = useRef<HTMLTextAreaElement>(null);
  const graphLoaded = useRef(false);

  const listing = !!query.trim() || filter !== "tudo";

  const tipos = useMemo(() => {
    const chosen = FILTERS.find((f) => f.key === filter)?.tipos ?? [];
    return chosen.length ? chosen : query.trim() ? [] : RECENT_TYPES;
  }, [filter, query]);

  useEffect(() => {
    try {
      localStorage.setItem(TABS_KEY, JSON.stringify(tabs));
    } catch {
      // sem armazenamento
    }
  }, [tabs]);

  useEffect(() => {
    if (!client) return;
    void client
      .brainStatus()
      .then((s) => setVault(s))
      .catch(() => setVault(null));
  }, [client, tick]);

  useEffect(() => {
    if (!client) return;
    const load = () => void client.brainSemantic().then(setSemantic).catch(() => setSemantic(null));
    load();
    void client.suggestions().then(setPending).catch(() => setPending([]));
    const timer = window.setInterval(load, 30000);
    return () => window.clearInterval(timer);
  }, [client, tick, suggestionsTick]);

  useEffect(() => {
    if (!client || !note) return setRelated([]);
    let alive = true;
    const asks = [client.suggestions({ note: note.path })];
    if (note.tipo === "projeto") asks.push(client.suggestions({ project: note.title }));
    void Promise.all(asks)
      .then((lists) => {
        const seen = new Set<number>();
        alive && setRelated(lists.flat().filter((s) => !seen.has(s.id) && seen.add(s.id)));
      })
      .catch(() => alive && setRelated([]));
    return () => {
      alive = false;
    };
  }, [client, note, suggestionsTick]);

  // Vizinhança: o grafo do vault, lido quando há nota na tela; uma rajada de mudanças vira uma leitura.
  const wantGraph = view === "nota" && !!note;
  useEffect(() => {
    if (!client || !wantGraph) return;
    let alive = true;
    const timer = window.setTimeout(
      () =>
        void client
          .brainGraph()
          .then((g) => alive && setGraph(g))
          .catch(() => undefined),
      graphLoaded.current ? 1500 : 0,
    );
    graphLoaded.current = true;
    return () => {
      alive = false;
      window.clearTimeout(timer);
    };
  }, [client, tick, wantGraph]);

  // Quem leu: as sessões de agente abertas cuja trilha do Brain (o mini-mapa) passou por esta nota.
  const agentSessions = sessions.filter((s) => (s.kind === "claude" || s.kind === "codex") && s.status !== "exited");
  const liveKey = agentSessions.map((s) => s.id).join(",");
  useEffect(() => {
    if (!client || !note || view !== "nota" || !agentSessions.length) return setReaders([]);
    let alive = true;
    const path = note.path;
    void Promise.all(
      agentSessions.map((s) =>
        client
          .sessionMap(s.id)
          .then((map) => ({ session: s, node: map.nodes.find((n) => n.path === path) }))
          .catch(() => null),
      ),
    ).then((list) => {
      if (!alive) return;
      setReaders(list.flatMap((x) => (x?.node ? [{ session: x.session, via: x.node.via }] : [])));
    });
    return () => {
      alive = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [client, note?.path, view, liveKey, tick]);

  const scan = async () => {
    if (!client || scanning) return;
    setScanning(true);
    try {
      const done = await client.scanSuggestions();
      onError(
        done.skipped
          ? "Já tem uma varredura em andamento."
          : done.baseline != null
            ? `Começou a acompanhar o Brain: ${done.baseline} registros existentes ficam como vistos.`
            : `${done.new ?? 0} registro(s) novo(s), ${done.judged ?? 0} julgado(s), ${done.created?.length ?? 0} sugestão(ões) nova(s).`,
      );
      setSemantic(await client.brainSemantic());
    } catch (cause) {
      onError(cause instanceof Error ? cause.message : String(cause));
    } finally {
      setScanning(false);
    }
  };

  // Busca enquanto digita, com uma pausa curta para não disparar a cada letra. Sem palavra, um
  // contador ou filtro escolhido lista os registros mais recentes daquele tipo.
  useEffect(() => {
    if (!client || !listing) {
      setHits([]);
      return;
    }
    let alive = true;
    setSearching(true);
    const timer = window.setTimeout(() => {
      client
        .brainSearch(query, { tipo: tipos, projeto: project, limit: 60 })
        .then((found) => alive && setHits(found))
        .catch((cause) => alive && onError(String(cause)))
        .finally(() => alive && setSearching(false));
    }, 160);
    return () => {
      alive = false;
      window.clearTimeout(timer);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [client, query, tipos, project, tick, listing]);

  /** Abre a nota no leitor (e numa aba). */
  const open = async (target: { path?: string; title?: string }) => {
    if (!client) return;
    try {
      const next = await client.brainNote(target);
      setNote(next);
      setLastPath(next.path);
      setTabs((all) => (all.includes(next.path) ? all : [...all.slice(-11), next.path]));
      setActive(next.path);
      setView("nota");
      setEditing(false);
      body.current?.scrollTo({ top: 0 });
    } catch (cause) {
      onError(cause instanceof Error ? cause.message : String(cause));
    }
  };

  const pickView = (next: View) => {
    setView(next);
    if (next !== "nota") return;
    const target = active ?? lastPath ?? tabs[tabs.length - 1];
    if (target && note?.path !== target) void open({ path: target });
  };

  const closeTab = (path: string) => {
    // Fora do setTabs: abrir a outra aba chama o núcleo, e função de estado não pode ter efeito.
    const next = tabs.filter((p) => p !== path);
    setTabs(next);
    if (active === path) {
      const fallback = next[next.length - 1];
      if (fallback) void open({ path: fallback });
      else {
        setActive(null);
        setView("grafo");
      }
    }
  };

  // Pedido de fora: abre a nota ou preenche a busca.
  useEffect(() => {
    if (!request) return;
    if (request.query !== undefined) {
      setQuery(request.query);
      window.setTimeout(() => searchBox.current?.focus(), 30);
    }
    if (request.title || request.path) void open({ title: request.title, path: request.path });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [request?.id]);

  // A nota aberta acompanha mudanças feitas pela MÊTIS (tarefa movida, estágio trocado).
  useEffect(() => {
    if (note && tick && active === note.path) void client?.brainNote({ path: note.path }).then(setNote).catch(() => undefined);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tick]);

  const html = useMemo(() => (note ? renderNote(note.body.replace(/^\s*# [^\n]*\n/, "")) : ""), [note]);
  const showNote = view === "nota" && !!note && note.path === active;

  // Links para notas que não existem ficam tracejados, como no Obsidian.
  useEffect(() => {
    if (!client || !body.current) return;
    const titles = [...new Set([...body.current.querySelectorAll<HTMLElement>("a.wikilink")].map((a) => a.dataset.note ?? ""))].filter(Boolean);
    if (!titles.length) return setMissing(new Set());
    void client
      .brainKnown(titles)
      .then((known) => {
        const ok = new Set(known.map((t) => t.toLowerCase()));
        setMissing(new Set(titles.filter((t) => !ok.has(t.toLowerCase()))));
      })
      .catch(() => undefined);
  }, [client, html, active, showNote, editing]);

  useEffect(() => {
    body.current?.querySelectorAll<HTMLElement>("a.wikilink").forEach((a) => {
      a.classList.toggle("missing", missing.has(a.dataset.note ?? ""));
    });
  }, [missing, html, showNote, editing]);

  const onBodyClick = (event: React.MouseEvent) => {
    const link = (event.target as HTMLElement).closest("a");
    if (!link) return;
    event.preventDefault();
    if (link.classList.contains("wikilink")) {
      if (!link.classList.contains("missing")) void open({ title: link.dataset.note });
      return;
    }
    const href = link.getAttribute("href") ?? "";
    if (/^https?:\/\//.test(href)) void openExternal(href);
  };

  // Conversas com os agentes abertos (as do vault primeiro), acima da barra de pergunta.
  const inVault = (s: Session) => !!vault?.vault && s.cwd.startsWith(vault.vault);
  const drawerList = [...agentSessions.filter(inVault), ...agentSessions.filter((s) => !inVault(s))];
  const vaultCount = agentSessions.filter(inVault).length;
  const peekSession = drawerList.find((s) => s.id === peek) ?? drawerList[0] ?? null;
  const agentOf = (s: Session) => agents.find((a) => a.id === s.agent) ?? null;
  const hermes = agents.find((a) => a.id === "hermes" || a.name.toLowerCase() === "hermes") ?? null;

  const startAsk = async () => {
    const text = ask.trim();
    if (!text || !vault?.vault) return;
    const session = await onStart(hermes && hermes.cli !== "outra" ? hermes.cli : "claude", hermes?.folder || vault.vault, {
      prompt: text,
      title: hermes ? undefined : "Brain",
      agent: hermes?.id,
    });
    if (session) {
      setAsk("");
      if (askBox.current) askBox.current.style.height = "";
      setPeek(session.id);
      setDrawer(true);
    }
  };

  const meta = note?.meta ?? {};
  const isProject = note?.tipo === "projeto";
  const found = useMemo(() => (query.trim() ? new Set(hits.map((h) => h.path)) : null), [query, hits]);
  const crumbs = note ? note.path.split("/").slice(1, -1) : [];
  const status = note ? note.status || meta.status : "";
  const tasksOf = note ? (isProject ? note.title : note.projeto) : "";
  const pendingHere = related.filter((r) => r.status === "pendente");
  const pastHere = related.filter((r) => r.status !== "pendente");

  return (
    <div className="bv" data-view={view}>
      <section className="bv-left" aria-label="Arquivos e busca do Brain">
        <div className="bv-left-top">
          <div className="bv-left-head">
            <h1 className="screen-title">Brain</h1>
            <div className="bv-mode" role="group" aria-label="Visão">
              <button type="button" aria-pressed={view === "nota"} onClick={() => pickView("nota")}>
                <Icon d={view === "nota" ? ICON_FILL.listView! : ICON.listView} size={15} />
                Notas
              </button>
              <button type="button" aria-pressed={view === "grafo"} onClick={() => pickView("grafo")}>
                <Icon d={view === "grafo" ? ICON_FILL.graph! : ICON.graph} size={15} />
                Grafo
              </button>
            </div>
          </div>
          <div className="bv-search">
            <Icon d={ICON.search} size={15} />
            <input
              ref={searchBox}
              value={query}
              placeholder="Buscar no Brain…"
              aria-label="Buscar no Brain"
              spellCheck={false}
              onChange={(event) => setQuery(event.target.value)}
              onKeyDown={(event) => {
                if (event.key === "Enter" && hits[0]) void open({ path: hits[0].path });
                if (event.key === "Escape") setQuery("");
              }}
            />
            {searching && <span className="rec-dot" aria-label="buscando" />}
          </div>
          <div className="bv-kinds" role="group" aria-label="Registros por tipo">
            {RECORD_KINDS.map((key) => {
              const kind = kindMeta(key);
              const count = vault?.types?.[key];
              return (
                <button
                  key={key}
                  type="button"
                  className="bv-kind"
                  aria-pressed={filter === key}
                  title={`${FILTERS.find((f) => f.key === key)?.label}: ${filter === key ? "voltar à árvore" : "os mais recentes"}`}
                  onClick={() => setFilter((f) => (f === key ? "tudo" : key))}
                >
                  <span style={{ color: `var(${kind.color})` }}>
                    <Icon d={kind.icon} size={14} />
                  </span>
                  {vault?.types ? (count ?? 0).toLocaleString("pt-BR") : kind.label}
                </button>
              );
            })}
          </div>
        </div>
        {listing ? (
          <div className="bv-results">
            <div className="brain-filters" role="group" aria-label="Tipo de nota">
              {ROW_FILTERS.map((f) => (
                <button key={f.key} type="button" className="filter-chip" aria-pressed={filter === f.key} onClick={() => setFilter(f.key)}>
                  {f.label}
                </button>
              ))}
            </div>
            <Select className="brain-project" value={project} onChange={(choice) => setProject(choice)} aria-label="Projeto">
              <option value="">Todos os projetos</option>
              {projects.map((name) => (
                <option key={name} value={name}>
                  {name}
                </option>
              ))}
            </Select>
            <div className="bv-count">
              <span>{`${hits.length} resultado${hits.length === 1 ? "" : "s"}`}</span>
              <button
                type="button"
                className="link-btn"
                onClick={() => {
                  setQuery("");
                  setFilter("tudo");
                }}
              >
                voltar à árvore
              </button>
            </div>
            <div className="brain-hits">
              {hits.map((hit) => (
                <HitRow key={hit.path} hit={hit} active={hit.path === note?.path} onOpen={() => void open({ path: hit.path })} />
              ))}
              {!hits.length && !searching && <p className="small brain-empty">Nada encontrado. Tente outra palavra do título ou do resumo.</p>}
            </div>
          </div>
        ) : (
          <VaultTree client={client} tick={tick} current={lastPath} onOpen={(path) => void open({ path })} storageKey="harness.brain.tree" />
        )}
        {vault && (
          <div className="bv-foot mono">
            <div>{vault.total.toLocaleString("pt-BR")} notas no índice</div>
            {semantic && (
              <SemanticLine
                status={semantic}
                scanning={scanning}
                onScan={() => void scan()}
                onDownload={() => client && void client.brainSemanticDownload().then(() => client.brainSemantic().then(setSemantic))}
              />
            )}
          </div>
        )}
      </section>

      {view === "grafo" ? (
        <main className="bv-main bv-graph" aria-label="Grafo">
          {vault && !vault.available ? (
            <MissingVault />
          ) : (
            // O grafo de sempre (pedido do Pedro na v0.9.9): zoom, arrasto, filtros e forças. A
            // busca da esquerda acende as notas achadas; clicar num nó abre a nota.
            <BrainGraph client={client} tick={tick} highlight={found} current={lastPath} onOpen={(path) => void open({ path })} />
          )}
        </main>
      ) : (
        <>
          <main className="bv-main bv-note-col" aria-label="Nota">
            {tabs.length > 1 && (
              <div className="bv-opened" role="tablist" aria-label="Notas abertas">
                {tabs.map((path) => (
                  <span key={path} className="bv-open-tab" role="tab" aria-selected={active === path}>
                    <button type="button" className="bv-open-name" onClick={() => void open({ path })} title={path}>
                      {titleOf(path)}
                    </button>
                    <button type="button" className="bv-open-close" aria-label={`Fechar ${titleOf(path)}`} title="Fechar" onClick={() => closeTab(path)}>
                      <Icon d={ICON.close} size={11} />
                    </button>
                  </span>
                ))}
                <button type="button" className="bv-open-plus" aria-label="Buscar outra nota" title="Buscar outra nota" onClick={() => searchBox.current?.focus()}>
                  <Icon d={ICON.plus} size={13} />
                </button>
              </div>
            )}

            {showNote && note ? (
              <>
                <header className="bv-note-bar">
                  <nav className="bv-crumbs" aria-label="Onde a nota está">
                    {(crumbs.length ? crumbs : ["vault"]).map((part, i) => (
                      <span key={`${i}-${part}`} className="bv-crumb">
                        {i > 0 && <Icon d={ICON.chevron} size={11} />}
                        {part}
                      </span>
                    ))}
                  </nav>
                  <div className="bv-tools">
                    <button type="button" className="bv-tool" aria-pressed={editing} onClick={() => setEditing((v) => !v)}>
                      <Icon d={editing ? ICON.eye : ICON.edit} size={16} />
                      {editing ? "Ler" : "Editar"}
                    </button>
                    <button type="button" className="bv-tool" title="Editar numa aba ao lado dos terminais" onClick={() => onOpenTab(note.path)}>
                      <Icon d={BR.columns} size={16} />
                      Ao lado
                    </button>
                    {tasksOf && (
                      <button type="button" className="bv-tool" title={`Kanban de ${tasksOf}`} onClick={() => onOpenTasks(tasksOf)}>
                        <Icon d={ICON.kanban} size={16} />
                        Tarefas
                      </button>
                    )}
                    <button type="button" className="bv-tool" onClick={() => client && void client.openInObsidian(note.path).catch((cause) => onError(String(cause)))}>
                      <Icon d={ICON.external} size={16} />
                      Obsidian
                    </button>
                  </div>
                </header>
                <div className="bv-reader" ref={body} onClick={onBodyClick}>
                  <article className="bv-article">
                    <div className="bv-tags">
                      <span className="bv-tag" style={{ "--k": `var(${kindMeta(note.tipo).color})` } as CSSProperties}>
                        <Icon d={kindMeta(note.tipo).icon} size={14} />
                        {kindMeta(note.tipo).label}
                      </span>
                      {status && (
                        <span className="bv-tag bv-status" data-status={status}>
                          <span className="bv-status-dot" />
                          {status}
                        </span>
                      )}
                      <span className="bv-meta mono">
                        {[shortDate(meta.data || meta.atualizado || note.data), meta.estagio && `estágio ${meta.estagio}`].filter(Boolean).join(" · ")}
                      </span>
                      {note.projeto && !isProject && (
                        <button type="button" className="bv-meta-link mono" title="Abrir a nota do projeto" onClick={() => void open({ title: note.projeto })}>
                          {note.projeto}
                        </button>
                      )}
                    </div>
                    <h2 className="bv-title">{note.title}</h2>
                    {note.resumo && !editing && <p className="bv-summary">{note.resumo}</p>}
                    {editing && client ? (
                      <NoteEditor
                        client={client}
                        path={note.path}
                        docKey="brain-reader"
                        visible
                        onOpenNote={(title) => void open({ title })}
                        onError={onError}
                        onSaved={() => void client.brainNote({ path: note.path }).then((fresh) => setNote((current) => (current?.path === fresh.path ? fresh : current))).catch(() => undefined)}
                      />
                    ) : (
                      <div className="markdown brain-markdown bv-md" dangerouslySetInnerHTML={{ __html: html }} />
                    )}
                    {!editing && (
                      <section className="bv-links" aria-label="Conexões">
                        <h3>
                          Conexões
                          <span className="mono">
                            {note.backlinks.length} {note.backlinks.length === 1 ? "nota cita esta" : "notas citam esta"}
                          </span>
                        </h3>
                        {note.backlinks.slice(0, 30).map((hit) => (
                          <button key={hit.path} type="button" className="bv-link" onClick={() => void open({ path: hit.path })} title={hit.path}>
                            <KindGlyph tipo={hit.tipo} size={16} />
                            <span className="bv-link-title">{hit.title}</span>
                            <span className="bv-link-where">{hit.projeto && hit.projeto === note.projeto ? "este projeto" : hit.projeto || hit.path.split("/").slice(1, -1).join(" / ")}</span>
                          </button>
                        ))}
                        {!note.backlinks.length && <p className="bv-quiet">Nenhuma nota cita esta.</p>}
                      </section>
                    )}
                  </article>
                </div>
              </>
            ) : vault && !vault.available ? (
              <MissingVault />
            ) : (
              <div className="bv-empty">
                <h2>Nenhuma nota aberta</h2>
                <p>Escolha uma nota na árvore, na busca ou no grafo. Ela abre aqui, com a vizinhança, quem leu e onde mais ela pode servir.</p>
              </div>
            )}

            <div className="bv-talk">
              {drawer && (
                <section className="bv-convs" aria-label="Conversas com os agentes">
                  <div className="bv-conv-tabs">
                    {drawerList.slice(0, 6).map((s) => {
                      const agent = agentOf(s);
                      return (
                        <button key={s.id} type="button" className="bv-conv-tab" aria-selected={peek !== "__nova__" && peekSession?.id === s.id} onClick={() => setPeek(s.id)}>
                          {agent ? <AgentAvatar agent={agent} client={client} size={18} radius={5} /> : <KindIcon kind={s.kind as "claude" | "codex"} />}
                          <span className="bv-conv-name">{agent?.name ?? s.title}</span>
                          <span className="bv-conv-dot" data-status={s.status} />
                        </button>
                      );
                    })}
                    <button
                      type="button"
                      className="bv-conv-icon"
                      title="Nova conversa no vault"
                      aria-label="Nova conversa no vault"
                      onClick={() => {
                        setPeek("__nova__");
                        askBox.current?.focus();
                      }}
                    >
                      <Icon d={ICON.plus} size={13} />
                    </button>
                    <span className="bv-conv-grow" />
                    <button type="button" className="bv-conv-icon" title="Recolher as conversas" aria-label="Recolher as conversas" onClick={() => setDrawer(false)}>
                      <Icon d={ICON.caretDown} size={13} />
                    </button>
                  </div>
                  <div className="bv-conv-body">
                    {client && peekSession && peek !== "__nova__" ? (
                      <SessionPeek client={client} session={peekSession} placeholder="Responda ou peça mais…" onError={onError} onOpen={() => onOpenSession(peekSession.id)} />
                    ) : (
                      <p className="bv-quiet bv-conv-hint">Escreva embaixo: abre uma conversa nova no vault. Na conversa, @ cita uma nota e / chama um comando.</p>
                    )}
                  </div>
                </section>
              )}
              <form
                className="bv-ask"
                onSubmit={(event) => {
                  event.preventDefault();
                  void startAsk();
                }}
              >
                {hermes ? (
                  <AgentAvatar agent={hermes} client={client} size={30} radius={9} />
                ) : (
                  <span className="bv-ask-mark">
                    <Icon d={ICON.brain} size={16} />
                  </span>
                )}
                <textarea
                  ref={askBox}
                  rows={1}
                  value={ask}
                  onChange={(e) => {
                    setAsk(e.target.value);
                    e.target.style.height = "";
                    e.target.style.height = `${Math.min(120, e.target.scrollHeight)}px`;
                  }}
                  onKeyDown={(e) => {
                    if (e.key === "Enter" && !e.shiftKey && !e.nativeEvent.isComposing) {
                      e.preventDefault();
                      void startAsk();
                    }
                  }}
                  placeholder={hermes ? "Pergunte ao Brain ou peça ao Hermes…" : "Pergunte ao Brain…"}
                  title="Abre uma conversa no vault"
                  aria-label="Pergunta ao Brain"
                />
                <button
                  type="button"
                  className="bv-ask-convs"
                  aria-expanded={drawer}
                  onClick={() => setDrawer((v) => !v)}
                  title={drawer ? "Recolher as conversas" : "Ver as conversas com os agentes"}
                >
                  {drawerList.length} {drawerList.length === 1 ? "conversa" : "conversas"}
                  {drawerList.length > 0 && vaultCount === drawerList.length ? " no vault" : ""}
                </button>
                <button type="submit" className="bv-ask-send" aria-label="Perguntar" disabled={!ask.trim() || !vault?.vault}>
                  <Icon d={ICON.up} size={15} />
                </button>
              </form>
            </div>
          </main>

          <aside className="bv-aside" aria-label={showNote ? "Em volta da nota" : "Precedentes"}>
            {showNote && note ? (
              <>
                <div className="bv-block">
                  <div className="bv-block-head">
                    <span className="bv-caps">Vizinhança</span>
                    <button type="button" className="bv-head-link" onClick={() => setView("grafo")}>
                      Abrir no grafo
                    </button>
                  </div>
                  <Neighborhood graph={graph} note={note} onOpen={(path) => void open({ path })} />
                </div>

                <div className="bv-block">
                  <span className="bv-caps">Pode servir em · {pendingHere.length}</span>
                  {pendingHere.map((item) => (
                    <div key={item.id} className="bv-serve">
                      <SuggestionCard client={client} item={item} showTarget compact onOpenNote={(title) => void open({ title })} onDone={onError} onError={onError} />
                    </div>
                  ))}
                  {!pendingHere.length && !pastHere.length && <span className="bv-quiet">Nenhum outro projeto esperando esta nota.</span>}
                  {pastHere.map((item) => (
                    <p key={item.id} className="brain-suggestion-past">
                      <Icon d={item.status === "aceita" ? BR.checkCircle : ICON.close} size={13} />
                      <span>
                        {item.status === "aceita" ? "virou decisão em" : "recusada para"} {item.target_project}:{" "}
                        <button type="button" className="link-btn" onClick={() => void open(item.note ? { path: item.note } : { title: item.title })}>
                          {item.title}
                        </button>
                      </span>
                    </p>
                  ))}
                </div>

                <div className="bv-block">
                  <span className="bv-caps">Agentes que leram</span>
                  {readers.map(({ session, via }) => {
                    const agent = agentOf(session);
                    return (
                      <button key={session.id} type="button" className="bv-reader-row" title="Abrir a conversa" onClick={() => onOpenSession(session.id)}>
                        {agent ? <AgentAvatar agent={agent} client={client} size={24} radius={7} /> : <KindIcon kind={session.kind as "claude" | "codex"} size={18} />}
                        <span className="bv-reader-name">{agent?.name ?? session.title}</span>
                        <span className="bv-reader-via mono">{via.map((v) => VIA_LABEL[v] ?? v).join(", ")}</span>
                      </button>
                    );
                  })}
                  {!readers.length && <span className="bv-quiet">Nenhuma sessão aberta passou por esta nota.</span>}
                </div>
              </>
            ) : (
              <>
                <span className="bv-quiet">
                  {vault ? `${vault.total.toLocaleString("pt-BR")} notas · ${projects.length} projetos. ` : ""}Clique numa nota (na árvore, na busca ou no grafo) para ver a
                  vizinhança, quem leu e onde mais ela pode servir.
                </span>
                <div className="bv-block">
                  <span className="bv-caps">Precedentes esperando você · {pending.length}</span>
                  {pending.slice(0, 4).map((item) => (
                    <div key={item.id} className="bv-serve">
                      <SuggestionCard client={client} item={item} showTarget compact onOpenNote={(title) => void open({ title })} onDone={onError} onError={onError} />
                    </div>
                  ))}
                  {!pending.length && <span className="bv-quiet">Nenhum agora.</span>}
                </div>
              </>
            )}
          </aside>
        </>
      )}
    </div>
  );
}

function MissingVault() {
  return (
    <div className="brain-welcome">
      <h2>Brain</h2>
      <p>Não achei o vault em ~/Documents/Brain. Ajuste a variável BRAIN_VAULT e reabra a MÊTIS.</p>
    </div>
  );
}

const HOOD_W = 284;
const HOOD_H = 212;

/** A vizinhança da nota: as ligações diretas no grafo do vault, em volta dela. Clique abre. */
function Neighborhood({ graph, note, onOpen }: { graph: BrainGraphData | null; note: BrainNote; onOpen: (path: string) => void }) {
  const hood = useMemo(() => {
    if (!graph) return null;
    const me = graph.nodes.findIndex((n) => n.path === note.path);
    if (me < 0) return { total: 0, items: [], inner: [] as [number, number][] };
    const near = new Set<number>();
    for (const [a, b] of graph.edges) {
      if (a === me) near.add(b);
      else if (b === me) near.add(a);
    }
    const list = [...near].sort((a, b) => graph.nodes[b].degree - graph.nodes[a].degree).slice(0, 12);
    const cx = HOOD_W / 2;
    const cy = HOOD_H / 2;
    const items = list.map((i, k) => {
      const angle = -Math.PI / 2 + (2 * Math.PI * k) / Math.max(1, list.length) + (list.length % 2 ? 0 : 0.3);
      const n = graph.nodes[i];
      return { i, n, x: cx + Math.cos(angle) * 104, y: cy + Math.sin(angle) * 76, r: 3.5 + Math.min(3.5, Math.sqrt(n.degree) * 0.6) };
    });
    const at = new Map(items.map((it, k) => [it.i, k]));
    const inner = graph.edges.filter(([a, b]) => at.has(a) && at.has(b)).map(([a, b]) => [at.get(a)!, at.get(b)!] as [number, number]);
    return { total: near.size, items, inner };
  }, [graph, note.path]);

  if (!hood) return <div className="bv-hood bv-hood-empty">lendo o grafo…</div>;
  if (!hood.items.length) return <div className="bv-hood bv-hood-empty">Nenhuma ligação ainda.</div>;

  const cx = HOOD_W / 2;
  const cy = HOOD_H / 2;
  // Nome só nos vizinhos de outros projetos (um por projeto, no máximo três): onde a nota cruza.
  const labeled = new Set<number>();
  const seen = new Set<string>();
  hood.items.forEach((it, k) => {
    if (labeled.size >= 3 || !it.n.projeto || it.n.projeto === note.projeto || seen.has(it.n.projeto)) return;
    seen.add(it.n.projeto);
    labeled.add(k);
  });
  const clampX = (x: number) => Math.max(46, Math.min(HOOD_W - 46, x));

  return (
    <div className="bv-hood">
      <svg width="100%" height={HOOD_H} viewBox={`0 0 ${HOOD_W} ${HOOD_H}`} role="img" aria-label={`Vizinhança: ${hood.total} ligações`}>
        {hood.inner.map(([a, b]) => (
          <line key={`i-${a}-${b}`} x1={hood.items[a].x} y1={hood.items[a].y} x2={hood.items[b].x} y2={hood.items[b].y} className="bv-hood-edge" />
        ))}
        {hood.items.map((it) => (
          <line
            key={`s-${it.i}`}
            x1={cx}
            y1={cy}
            x2={it.x}
            y2={it.y}
            className="bv-hood-spoke"
            data-cross={it.n.projeto && note.projeto && it.n.projeto !== note.projeto ? "true" : undefined}
          />
        ))}
        <circle cx={cx} cy={cy} r={12} className="bv-hood-halo" />
        <circle cx={cx} cy={cy} r={7} style={{ fill: `var(${kindMeta(note.tipo).color})` }} />
        <text x={cx + 13} y={cy + 4} className="bv-hood-label">
          esta nota
        </text>
        {hood.items.map((it, k) => (
          <g key={it.i} className="bv-hood-node" onClick={() => onOpen(it.n.path)}>
            <title>{`${it.n.title}${it.n.projeto ? ` · ${it.n.projeto}` : ""}`}</title>
            <circle cx={it.x} cy={it.y} r={it.r + 6} className="bv-hood-hit" />
            <circle cx={it.x} cy={it.y} r={it.r} style={{ fill: `var(${kindMeta(it.n.tipo).color})` }} />
            {labeled.has(k) && (
              <text x={clampX(it.x)} y={it.y + it.r + 12} textAnchor="middle" className="bv-hood-label">
                {it.n.projeto.length > 22 ? `${it.n.projeto.slice(0, 21)}…` : it.n.projeto}
              </text>
            )}
          </g>
        ))}
      </svg>
      {hood.total > hood.items.length && <span className="bv-hood-more mono">+{hood.total - hood.items.length} ligações no grafo</span>}
    </div>
  );
}

const MODEL_STATE: Record<string, string> = {
  pronto: "carregado",
  parado: "pronto (fora da memória)",
  carregando: "carregando…",
  baixando: "baixando…",
  ausente: "não baixado",
  erro: "com erro",
};

/** Rodapé da lista: o modelo de significado, os vetores e o juiz das sugestões. */
function SemanticLine({ status, scanning, onScan, onDownload }: { status: SemanticStatus; scanning: boolean; onScan: () => void; onDownload: () => void }) {
  const { model, index, suggestions } = status;
  const pending = suggestions.counts.pendente ?? 0;
  return (
    <div className="brain-semantic" title={model.error || `${model.model} · ${model.url}`}>
      <div>
        significado: <span data-state={model.state}>{MODEL_STATE[model.state] ?? model.state}</span>
        {model.state !== "ausente" && ` · ${index.vectors}/${index.notes} vetores`}
        {model.state === "ausente" && (
          <button type="button" className="link-btn" onClick={onDownload}>
            baixar (500 MB)
          </button>
        )}
      </div>
      <div>
        sugestões:{" "}
        <span data-pending={pending ? "true" : undefined}>
          {pending} pendente{pending === 1 ? "" : "s"}
        </span>{" "}
        · juiz {suggestions.judged_today}/{suggestions.daily_max} hoje ·{" "}
        <button type="button" className="link-btn" disabled={scanning} onClick={onScan}>
          {scanning ? "procurando…" : "procurar agora"}
        </button>
      </div>
      {model.error && <div className="brain-semantic-err">{model.error}</div>}
    </div>
  );
}
