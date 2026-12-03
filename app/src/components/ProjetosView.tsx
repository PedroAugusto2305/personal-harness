import { useEffect, useMemo, useRef, useState, type MouseEvent as ReactMouseEvent } from "react";
import { ICON, Icon } from "../icons";
import type { CoreClient } from "../lib/core";
import { renderInline, renderNote } from "../lib/obsidian";
import type { Agent, NovoProjeto, ProjetoAgente, ProjetoItem, ProjetoPapel, Roadmap, RoadmapKey, Stage, TaskState } from "../types";
import { Modal } from "../ui/Modal";
import { Select } from "../ui/Select";
import { AgentAvatar } from "./AgentSprite";
import "./projects.css";
import "./projetos.css";

/**
 * A aba Projetos (v1.10.0): a lista dos projetos do Brain, o roadmap de cada um (anotações,
 * documentação, próximos passos e ideias, na nota "Roadmap de <Projeto>" da pasta do projeto),
 * o caminho para o kanban, a nota e os terminais do projeto, os agentes de apoio (gerente de
 * projetos e arquiteto de sistemas) e a porta de entrada para criar um projeto novo, que já
 * nasce com roadmap e kanban.
 */

export interface ProjetosRequest {
  id: number;
  project?: string;
  /** Abrir direto o "Novo projeto". */
  novo?: boolean;
}

interface Props {
  client: CoreClient | null;
  tick: number;
  agents: Agent[];
  request: ProjetosRequest | null;
  onOpenNote: (target: { title?: string; path?: string }) => void;
  onOpenTasks: (project: string) => void;
  onOpenTerminals: (project: ProjetoItem) => void;
  /** Abre o agente na pasta, com o pedido na barra de entrada para o Pedro revisar. */
  onRunAgent: (agent: Agent, texto: string, pasta: string, project: string) => void;
  onOpenAgents: () => void;
  onError: (message: string) => void;
}

const STAGES: { key: Stage; label: string; color: string }[] = [
  { key: "construindo", label: "Construindo", color: "var(--run)" },
  { key: "planejando", label: "Planejando", color: "var(--wait)" },
  { key: "ideia", label: "Ideia", color: "var(--fnt)" },
  { key: "em-producao", label: "Em produção", color: "var(--acc)" },
  { key: "pausado", label: "Pausado", color: "var(--line2)" },
  { key: "", label: "Sem estágio", color: "var(--line2)" },
];
const stageOf = (key: Stage) => STAGES.find((s) => s.key === key) ?? STAGES[STAGES.length - 1];

const TASKS: { key: TaskState; label: string }[] = [
  { key: "pendente", label: "pendentes" },
  { key: "em-andamento", label: "em andamento" },
  { key: "em-teste", label: "em teste" },
  { key: "concluida", label: "concluídas" },
];

const SECTION_ICON: Record<RoadmapKey, string> = {
  anotacoes: "📝",
  documentacao: "📚",
  proximos: "🧭",
  ideias: "💡",
};

const message = (cause: unknown) => (cause instanceof Error ? cause.message : String(cause));
const fold = (text: string) => text.normalize("NFKD").replace(/[̀-ͯ]/g, "").toLowerCase();
const slug = (text: string) =>
  fold(text)
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
/** Texto de tarefa sem [[links]], rótulos nem marcação, para uma linha curta. */
const plain = (text: string) =>
  text
    .replace(/\[\[([^\]|]+)\|?([^\]]*)\]\]/g, (_, a: string, b: string) => b || a)
    .replace(/(^|\s)#[\w\-/]+/g, "")
    .replace(/[*_`]/g, "")
    .trim();
const sectionTitle = (title: string) => title.replace(/^\S+\s/, "");

/** Clique num [[link]] do texto renderizado abre a nota no Brain. */
function linkClick(event: ReactMouseEvent, onOpenNote: Props["onOpenNote"]): boolean {
  const link = (event.target as HTMLElement).closest("a");
  if (!link) return false;
  event.preventDefault();
  event.stopPropagation();
  const note = link.getAttribute("data-note");
  if (note) onOpenNote({ title: note });
  else if (link.getAttribute("href")?.startsWith("http")) window.open(link.getAttribute("href") ?? "", "_blank");
  return true;
}

// --- uma seção do roadmap -------------------------------------------------------------------

function SectionCard(props: {
  section: Roadmap["secoes"][number];
  editing: boolean;
  onEdit: () => void;
  onCancel: () => void;
  onSave: (text: string) => Promise<void>;
  onOpenNote: Props["onOpenNote"];
}) {
  const { section, editing } = props;
  const [draft, setDraft] = useState(section.texto);
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    if (editing) setDraft(section.texto);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [editing]);
  const html = useMemo(() => (section.texto ? renderNote(section.texto) : ""), [section.texto]);
  const save = async () => {
    if (busy) return;
    setBusy(true);
    try {
      await props.onSave(draft);
    } finally {
      setBusy(false);
    }
  };
  return (
    <section className="pj-card" data-key={section.chave} data-editing={editing ? "true" : undefined} aria-label={sectionTitle(section.titulo)}>
      <header className="pj-card-head">
        <span className="pj-card-icon" aria-hidden="true">
          {SECTION_ICON[section.chave]}
        </span>
        <h3 className="pj-card-title">{sectionTitle(section.titulo)}</h3>
        {!editing && (
          <button type="button" className="pj-icon" onClick={props.onEdit} title="Editar" aria-label={`Editar ${sectionTitle(section.titulo)}`}>
            <Icon d={ICON_PENCIL} size={15} />
          </button>
        )}
      </header>
      {editing ? (
        <form
          className="pj-edit"
          onSubmit={(event) => {
            event.preventDefault();
            void save();
          }}
        >
          <textarea
            autoFocus
            value={draft}
            onChange={(e) => setDraft(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) {
                e.preventDefault();
                void save();
              } else if (e.key === "Escape") {
                e.stopPropagation();
                props.onCancel();
              }
            }}
            placeholder={`Markdown: listas, [[nota do Brain]], links… (${section.dica}). ⌘Enter salva, Esc desiste.`}
            aria-label={sectionTitle(section.titulo)}
            spellCheck
          />
          <div className="pj-edit-foot">
            <span className="small pd-muted">Grava só esta seção da nota.</span>
            <button type="button" className="btn" onClick={props.onCancel} disabled={busy}>
              Cancelar
            </button>
            <button type="submit" className="btn primary" disabled={busy || draft === section.texto}>
              {busy ? "Salvando…" : "Salvar"}
            </button>
          </div>
        </form>
      ) : section.texto ? (
        <div
          className="pj-card-body markdown"
          tabIndex={0}
          title="Clique para editar"
          onClick={(e) => !linkClick(e, props.onOpenNote) && props.onEdit()}
          onKeyDown={(e) => e.key === "Enter" && props.onEdit()}
          dangerouslySetInnerHTML={{ __html: html }}
        />
      ) : (
        <button type="button" className="pj-card-empty" onClick={props.onEdit}>
          {section.dica.charAt(0).toUpperCase() + section.dica.slice(1)}.
        </button>
      )}
    </section>
  );
}

/** Lápis (Phosphor PencilSimple, regular). */
const ICON_PENCIL =
  "M227.31,73.37,182.63,28.68a16,16,0,0,0-22.63,0L36.69,152A15.86,15.86,0,0,0,32,163.31V208a16,16,0,0,0,16,16H92.69A15.86,15.86,0,0,0,104,219.31L227.31,96a16,16,0,0,0,0-22.63ZM92.69,208H48V163.31l88-88L180.69,120ZM192,108.68,147.31,64l24-24L216,84.68Z";

// --- agentes do projeto ---------------------------------------------------------------------

function RoleCard(props: {
  role: ProjetoAgente;
  agents: Agent[];
  client: CoreClient | null;
  busy: boolean;
  onChoose: (agentId: string) => void;
  onRun: (agent: Agent) => void;
  onOpenAgents: () => void;
}) {
  const { role, agents } = props;
  const agent = agents.find((a) => a.id === role.agente) ?? null;
  return (
    <div className="pj-role">
      <div className="pj-role-head">
        {agent ? (
          <AgentAvatar agent={agent} client={props.client} size={40} />
        ) : (
          <span className="pj-role-blank" aria-hidden="true">
            <Icon d={ICON.robot} size={20} />
          </span>
        )}
        <span className="pj-role-text">
          <span className="pj-role-name">{role.nome}</span>
          <span className="pj-role-agent mono">{agent ? agent.name : "nenhum agente"}</span>
        </span>
      </div>
      <p className="pj-role-does small">{role.faz}</p>
      <div className="pj-role-foot">
        {agents.length > 0 ? (
          <Select value={role.agente} onChange={props.onChoose} aria-label={`Agente que faz o papel de ${role.nome.toLowerCase()}`} className="pj-role-select">
            <option value="">Nenhum</option>
            {agents.map((a) => (
              <option key={a.id} value={a.id}>
                {a.name}
              </option>
            ))}
          </Select>
        ) : (
          <button type="button" className="btn" onClick={props.onOpenAgents}>
            Criar um agente
          </button>
        )}
        <button type="button" className="btn primary" disabled={!agent || props.busy} onClick={() => agent && props.onRun(agent)} title={agent ? `Abrir ${agent.name} com o pedido na barra de entrada` : "Escolha o agente do papel"}>
          {props.busy ? "Abrindo…" : "Acionar"}
        </button>
      </div>
    </div>
  );
}

// --- projeto novo ---------------------------------------------------------------------------

function NewProjectDialog(props: { client: CoreClient | null; onClose: () => void; onCreated: (name: string) => void }) {
  const { client } = props;
  const [nome, setNome] = useState("");
  const [objetivo, setObjetivo] = useState("");
  const [estagio, setEstagio] = useState<Stage>("ideia");
  const [codigo, setCodigo] = useState<NonNullable<NovoProjeto["codigo"]>>("nenhum");
  const [pasta, setPasta] = useState("");
  const [base, setBase] = useState("~/metis/projetos");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    if (!client) return;
    void client
      .folders()
      .then((f) => setBase(f.projetos.replace(/^\/Users\/[^/]+/, "~")))
      .catch(() => undefined);
  }, [client]);
  const ready = !!nome.trim() && (codigo !== "pasta" || !!pasta.trim()) && !busy;
  const submit = async () => {
    if (!client || !ready) return;
    setBusy(true);
    setError(null);
    try {
      const made = await client.createBrainProject({ nome: nome.trim(), objetivo: objetivo.trim(), estagio, codigo, pasta: pasta.trim() });
      props.onCreated(made.projeto);
    } catch (cause) {
      setError(message(cause));
      setBusy(false);
    }
  };
  const CODE: { key: NonNullable<NovoProjeto["codigo"]>; label: string; hint: string }[] = [
    { key: "nenhum", label: "Só no Brain", hint: "nota, roadmap e kanban; a pasta do código pode vir depois" },
    { key: "criar", label: "Repositório novo", hint: `${base}/${slug(nome) || "nome-do-projeto"}, com git e o primeiro commit` },
    { key: "pasta", label: "Pasta que já existe", hint: "o repositório (ou a pasta) do código deste projeto" },
  ];
  return (
    <Modal label="Novo projeto" onClose={props.onClose} className="pd pj-new" dismissable={false}>
      <header className="pd-head">
        <h2 className="pd-title">Novo projeto</h2>
        <button type="button" className="pd-x" onClick={props.onClose} aria-label="Fechar">
          ×
        </button>
      </header>
      <form
        className="pd-body"
        onSubmit={(event) => {
          event.preventDefault();
          void submit();
        }}
      >
        <label className="pd-field">
          <span className="pd-label">Nome</span>
          <input autoFocus value={nome} onChange={(e) => setNome(e.target.value)} placeholder="ex.: Portal do Aluno" maxLength={80} />
        </label>
        <label className="pd-field">
          <span className="pd-label">Objetivo</span>
          <textarea value={objetivo} onChange={(e) => setObjetivo(e.target.value)} placeholder="O resultado que define o projeto, numa ou duas frases." rows={3} maxLength={600} />
        </label>
        <div className="pd-field">
          <span className="pd-label">Estágio</span>
          <Select value={estagio} onChange={(v) => setEstagio(v as Stage)} aria-label="Estágio">
            {STAGES.filter((s) => s.key).map((s) => (
              <option key={s.key} value={s.key}>
                {s.label}
              </option>
            ))}
          </Select>
        </div>
        <div className="pd-field" role="radiogroup" aria-label="Código do projeto">
          <span className="pd-label">Código</span>
          <div className="pj-code">
            {CODE.map((c) => (
              <button key={c.key} type="button" role="radio" aria-checked={codigo === c.key} className="pj-code-opt" onClick={() => setCodigo(c.key)}>
                <span className="pj-code-label">{c.label}</span>
                <span className="pj-code-hint small">{c.hint}</span>
              </button>
            ))}
          </div>
        </div>
        {codigo === "pasta" && (
          <label className="pd-field">
            <span className="pd-label">Pasta</span>
            <input value={pasta} onChange={(e) => setPasta(e.target.value)} placeholder="~/metis/projetos/meu-repositorio" spellCheck={false} />
          </label>
        )}
        {error && <p className="pd-error small">{error}</p>}
        <div className="pd-foot">
          <span className="small pd-muted">Nasce no Brain com a nota do projeto, o roadmap e o kanban (Próximas ações).</span>
          <button type="submit" className="btn primary" disabled={!ready}>
            {busy ? "Criando…" : "Criar projeto"}
          </button>
        </div>
      </form>
    </Modal>
  );
}

// --- a tela ---------------------------------------------------------------------------------

export function ProjetosView(props: Props) {
  const { client, tick, agents, request, onOpenNote, onError } = props;
  const [list, setList] = useState<ProjetoItem[] | null>(null);
  const [current, setCurrent] = useState<string | null>(null);
  const [query, setQuery] = useState("");
  const [roadmap, setRoadmap] = useState<Roadmap | null>(null);
  const [roadmapError, setRoadmapError] = useState<string | null>(null);
  const [editing, setEditing] = useState<RoadmapKey | null>(null);
  const [roles, setRoles] = useState<ProjetoAgente[]>([]);
  const [running, setRunning] = useState<ProjetoPapel | null>(null);
  const [creating, setCreating] = useState(false);
  const [reload, setReload] = useState(0);
  const editingRef = useRef(editing);
  editingRef.current = editing;

  useEffect(() => {
    if (!client) return;
    let alive = true;
    client
      .projetos()
      .then((items) => {
        if (!alive) return;
        setList(items);
        setCurrent((cur) => (cur && items.some((p) => p.name === cur) ? cur : (items.find((p) => p.stage === "construindo") ?? items[0])?.name ?? null));
      })
      .catch((cause) => onError(message(cause)));
    return () => {
      alive = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [client, tick, reload]);

  useEffect(() => {
    if (!client) return;
    void client
      .projetoAgentes()
      .then(setRoles)
      .catch(() => undefined);
  }, [client, agents]);

  // O roadmap do projeto aberto; com uma seção em edição, a mudança de fora não atropela o rascunho.
  useEffect(() => {
    if (!client || !current) {
      setRoadmap(null);
      return;
    }
    if (editingRef.current && roadmap?.projeto === current) return;
    let alive = true;
    setRoadmapError(null);
    client
      .roadmap(current)
      .then((data) => alive && setRoadmap(data))
      .catch((cause) => alive && setRoadmapError(message(cause)));
    return () => {
      alive = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [client, current, tick]);

  useEffect(() => {
    if (!request) return;
    if (request.project) setCurrent(request.project);
    if (request.novo) setCreating(true);
  }, [request?.id]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => setEditing(null), [current]);

  const project = list?.find((p) => p.name === current) ?? null;
  const groups = useMemo(() => {
    const q = fold(query.trim());
    const items = (list ?? []).filter((p) => !q || fold(`${p.name} ${p.objetivo}`).includes(q));
    return STAGES.map((stage) => ({ stage, items: items.filter((p) => (p.stage || "") === stage.key) })).filter((g) => g.items.length);
  }, [list, query]);

  const saveSection = async (key: RoadmapKey, text: string) => {
    if (!client || !current) return;
    try {
      const data = await client.saveRoadmapSection(current, key, text);
      setRoadmap(data);
      setEditing(null);
      const filled = data.secoes.filter((s) => s.texto).length;
      setList((all) => all?.map((p) => (p.name === current ? { ...p, roadmap: { existe: true, preenchidas: filled } } : p)) ?? all);
    } catch (cause) {
      onError(message(cause));
    }
  };

  const chooseAgent = async (papel: ProjetoPapel, agente: string) => {
    if (!client) return;
    const before = roles;
    setRoles((all) => all.map((r) => (r.papel === papel ? { ...r, agente } : r)));
    try {
      await client.savePrefs({ projetos_agentes: { [papel]: agente } });
    } catch (cause) {
      setRoles(before);
      onError(message(cause));
    }
  };

  const runRole = async (papel: ProjetoPapel, agent: Agent) => {
    if (!client || !project) return;
    setRunning(papel);
    try {
      const pedido = await client.projetoPedido(project.name, papel);
      props.onRunAgent(agent, pedido.texto, pedido.pasta, project.name);
      if (!roadmap?.existe) setReload((n) => n + 1);
    } catch (cause) {
      onError(message(cause));
    } finally {
      setRunning(null);
    }
  };

  const createRoadmap = async () => {
    if (!client || !current) return;
    try {
      setRoadmap(await client.ensureRoadmap(current));
      setReload((n) => n + 1);
    } catch (cause) {
      onError(message(cause));
    }
  };

  const open = project ? TASKS.reduce((n, t) => (t.key === "concluida" ? n : n + (project.tasks[t.key] ?? 0)), 0) : 0;

  return (
    <div className="pj-screen">
      <aside className="pj-list" aria-label="Lista de projetos">
        <header className="pj-list-head">
          <h1 className="screen-title">Projetos</h1>
          <button type="button" className="pj-icon" title="Novo projeto" aria-label="Novo projeto" onClick={() => setCreating(true)}>
            <Icon d={ICON.plus} size={17} />
          </button>
        </header>
        <div className="pj-search">
          <Icon d={ICON.search} size={14} />
          <input value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Filtrar projetos" aria-label="Filtrar projetos" spellCheck={false} />
        </div>
        <div className="pj-list-body">
          {list === null && <p className="small pj-note">Carregando…</p>}
          {list !== null && list.length === 0 && (
            <div className="pj-note">
              <p className="small">Nenhum projeto no Brain ainda.</p>
              <button type="button" className="btn primary" onClick={() => setCreating(true)}>
                Criar o primeiro
              </button>
            </div>
          )}
          {list !== null && list.length > 0 && groups.length === 0 && <p className="small pj-note">Nada com esse nome.</p>}
          {groups.map(({ stage, items }) => (
            <section key={stage.key || "none"} className="pj-group">
              <span className="pj-group-name mono">
                {stage.label} · {items.length}
              </span>
              {items.map((p) => {
                const pending = (p.tasks.pendente ?? 0) + (p.tasks["em-andamento"] ?? 0) + (p.tasks["em-teste"] ?? 0);
                return (
                  <button key={p.name} type="button" className="pj-item" aria-current={p.name === current ? "true" : undefined} onClick={() => setCurrent(p.name)} title={p.objetivo || p.name}>
                    <span className="pj-dot" style={{ background: stage.color }} />
                    <span className="pj-item-name">{p.name}</span>
                    {p.roadmap.existe && (
                      <span className="pj-item-map" title={`Roadmap: ${p.roadmap.preenchidas} de 4 seções escritas`}>
                        <Icon d={ICON.map} size={13} />
                      </span>
                    )}
                    <span className="pj-item-count mono" title="Tarefas abertas">
                      {pending || ""}
                    </span>
                  </button>
                );
              })}
            </section>
          ))}
        </div>
        <footer className="pj-list-foot">
          <button type="button" className="btn primary pj-new-btn" onClick={() => setCreating(true)}>
            <Icon d={ICON.plus} size={15} />
            Novo projeto
          </button>
        </footer>
      </aside>

      <main className="pj-main">
        {!project && list !== null && (
          <div className="pj-blank">
            <Icon d={ICON.map} size={40} />
            <p>Escolha um projeto à esquerda para ver o roadmap, ou crie um novo.</p>
          </div>
        )}
        {project && (
          <>
            <header className="pj-head">
              <div className="pj-head-top">
                <span className="pj-stage" style={{ ["--stage" as string]: stageOf(project.stage).color }}>
                  {stageOf(project.stage).label}
                </span>
                {project.area && <span className="pj-area mono">{project.area}</span>}
                {project.deadline && <span className="pj-area mono">prazo {project.deadline}</span>}
              </div>
              <h2 className="pj-title">{project.name}</h2>
              {project.objetivo ? (
                <p className="pj-goal" dangerouslySetInnerHTML={{ __html: renderInline(project.objetivo) }} onClick={(e) => linkClick(e, onOpenNote)} />
              ) : (
                <p className="pj-goal pd-muted">Sem objetivo na nota do projeto.</p>
              )}
              <div className="pj-actions">
                <button type="button" className="btn primary" onClick={() => props.onOpenTasks(project.name)} title="O kanban das tarefas deste projeto">
                  <Icon d={ICON.kanban} size={15} />
                  Abrir kanban{open ? ` · ${open}` : ""}
                </button>
                <button type="button" className="btn" onClick={() => onOpenNote({ path: project.path })}>
                  <Icon d={ICON.brain} size={15} />
                  Nota do projeto
                </button>
                {project.directory && (
                  <button type="button" className="btn" onClick={() => props.onOpenTerminals(project)} title={project.directory}>
                    <Icon d={ICON.term} size={15} />
                    Terminais
                  </button>
                )}
              </div>
              <div className="pj-stats" aria-label="Tarefas do kanban">
                {TASKS.map((t) => (
                  <button key={t.key} type="button" className="pj-stat" onClick={() => props.onOpenTasks(project.name)} title="Abrir no kanban">
                    <span className="pj-stat-n">{project.tasks[t.key] ?? 0}</span>
                    <span className="pj-stat-l small">{t.label}</span>
                  </button>
                ))}
                <span className="pj-stat pj-stat-static" title="Decisões, incidentes, entregas e aprendizados na pasta do projeto">
                  <span className="pj-stat-n">{project.records.decisoes + project.records.incidentes + project.records.entregas + project.records.aprendizados}</span>
                  <span className="pj-stat-l small">registros</span>
                </span>
              </div>
            </header>

            <div className="pj-body">
              <section className="pj-roadmap" aria-label="Roadmap">
                <header className="pj-section-head">
                  <span className="pj-section-label mono">Roadmap</span>
                  {roadmap?.existe ? (
                    <>
                      <span className="small pd-muted">{roadmap.atualizado ? `atualizado em ${roadmap.atualizado.split("-").reverse().join("/")}` : ""}</span>
                      <span className="grow" />
                      <button type="button" className="pj-link small" onClick={() => onOpenNote({ path: roadmap.caminho })}>
                        abrir no Brain
                      </button>
                    </>
                  ) : (
                    <>
                      <span className="small pd-muted">ainda sem nota; nasce quando você escrever a primeira seção</span>
                      <span className="grow" />
                      <button type="button" className="pj-link small" onClick={() => void createRoadmap()}>
                        criar agora
                      </button>
                    </>
                  )}
                </header>
                {roadmapError && <p className="pd-error small">Não deu para ler o roadmap: {roadmapError}</p>}
                {roadmap && roadmap.projeto === project.name && (
                  <div className="pj-grid">
                    {roadmap.secoes.map((s) => (
                      <SectionCard
                        key={s.chave}
                        section={s}
                        editing={editing === s.chave}
                        onEdit={() => setEditing(s.chave)}
                        onCancel={() => setEditing(null)}
                        onSave={(text) => saveSection(s.chave, text)}
                        onOpenNote={onOpenNote}
                      />
                    ))}
                  </div>
                )}
              </section>

              <aside className="pj-side" aria-label="Agentes do projeto">
                <header className="pj-section-head">
                  <span className="pj-section-label mono">Agentes do projeto</span>
                </header>
                {roles.map((role) => (
                  <RoleCard
                    key={role.papel}
                    role={role}
                    agents={agents}
                    client={client}
                    busy={running === role.papel}
                    onChoose={(id) => void chooseAgent(role.papel, id)}
                    onRun={(agent) => void runRole(role.papel, agent)}
                    onOpenAgents={props.onOpenAgents}
                  />
                ))}
                <p className="small pd-muted pj-side-note">O pedido vai para a barra de entrada do agente: revise antes de mandar. Ele lê e escreve o roadmap; tarefa no kanban só com o seu OK.</p>
                {project.next.length > 0 && (
                  <div className="pj-next">
                    <span className="pj-section-label mono">No kanban agora</span>
                    {project.next.map((text, i) => (
                      <button key={i} type="button" className="pj-next-item small" onClick={() => props.onOpenTasks(project.name)} title="Abrir no kanban">
                        {plain(text)}
                      </button>
                    ))}
                  </div>
                )}
              </aside>
            </div>
          </>
        )}
      </main>

      {creating && (
        <NewProjectDialog
          client={client}
          onClose={() => setCreating(false)}
          onCreated={(name) => {
            setCreating(false);
            setCurrent(name);
            setReload((n) => n + 1);
          }}
        />
      )}
    </div>
  );
}
