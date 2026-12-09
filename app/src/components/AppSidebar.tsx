import { useEffect, useState } from "react";
import { themeLabel } from "../lib/appearance";
import { inTauri, watchFullscreen } from "../lib/core";
import type { CoreClient } from "../lib/core";
import { pct, resetIn } from "../lib/format";
import { ICON, ICON_FILL, Icon, MetisMark } from "../icons";
import type { Accounts, Agent, Connection, Project, Provider, Session, SidebarState, ThemeName, Usage, View } from "../types";
import { AgentAvatar } from "./AgentSprite";
import { Bell, type BellProps } from "./Chrome";
import "./shell.css";

/**
 * A barra lateral da MÊTIS (v1.9.0, o protótipo aprovado em 2026-12-03). Substitui a faixa de
 * ícones e a barra de título: as telas com nome, a Equipe com as sprites de quem está trabalhando,
 * os Projetos (que abrem os terminais naquele lugar), o uso dos planos, os avisos e os Ajustes.
 */

type NavKey = "home" | "map" | "kanban" | "canvas" | "squaresFour" | "brain" | "bank" | "study" | "flow" | "plug";
const NAV: { key: NavKey; label: string; view: View }[] = [
  { key: "home", label: "Início", view: "today" },
  { key: "map", label: "Projetos", view: "projects" },
  { key: "kanban", label: "Kanban", view: "kanban" },
  { key: "canvas", label: "Quadros", view: "boards" },
  { key: "squaresFour", label: "Artefatos", view: "artifacts" },
  { key: "brain", label: "Brain", view: "brain" },
  { key: "bank", label: "Agentes", view: "agents" },
  { key: "study", label: "Estudo", view: "study" },
  { key: "flow", label: "Automações", view: "automations" },
  { key: "plug", label: "Conectores", view: "connectors" },
];

/** Cores de projeto do Obsidian ("1" a "6") e o padrão por posição. */
const OBSIDIAN: Record<string, string> = { "1": "#ff5555", "2": "#ffb86c", "3": "#f1fa8c", "4": "#50fa7b", "5": "#8be9fd", "6": "#bd93f9" };
const PROJECT_COLORS = ["#82a0ff", "#8be9fd", "#ff79c6", "#bd93f9", "#ffb86c", "#a9aec9"];

const COLLAPSED_KEY = "metis.barra.recolhida";

interface Props {
  view: View;
  onView: (view: View) => void;
  client: CoreClient | null;
  agents: Agent[];
  sessions: Session[];
  focusedId: string | null;
  projects: Project[];
  sidebar: SidebarState;
  /** Projeto em que os terminais estão (marca a linha em Projetos). */
  currentProject: string | null;
  usage: Usage;
  accounts: Accounts;
  connection: Connection;
  badges: { inicio: number; conectores: number };
  profile: string | null;
  theme: ThemeName;
  pomodoro: { label: string; phase: string } | null;
  bell: BellProps;
  onPalette: () => void;
  onOpenSession: (id: string) => void;
  onNewAgent: () => void;
  onProject: (project: Project | null) => void;
  onOpenAccounts: () => void;
  onProfile: () => void;
  onCycleTheme: () => void;
  onPomodoro: () => void;
}

export function AppSidebar(props: Props) {
  const { view, client, agents, sessions } = props;
  const [collapsed, setCollapsed] = useState(() => {
    try {
      return localStorage.getItem(COLLAPSED_KEY) === "1";
    } catch {
      return false;
    }
  });
  const toggle = () =>
    setCollapsed((value) => {
      try {
        localStorage.setItem(COLLAPSED_KEY, value ? "0" : "1");
      } catch {
        // sem armazenamento: vale até fechar
      }
      return !value;
    });
  const [fullscreen, setFullscreen] = useState(false);
  useEffect(() => {
    let alive = true;
    let stop: (() => void) | undefined;
    void watchFullscreen((full) => alive && setFullscreen(full)).then((unlisten) => {
      if (alive) stop = unlisten;
      else unlisten();
    });
    return () => {
      alive = false;
      stop?.();
    };
  }, []);

  // Equipe: quem tem conversa aberta, na ordem do que mais pede você; o resto descansa.
  const team = agents
    .map((agent) => {
      const own = sessions.filter((s) => s.agent === agent.id && s.status !== "exited");
      const waiting = own.find((s) => s.status === "waiting");
      const working = own.find((s) => s.status === "working");
      const main = waiting ?? working ?? own[0] ?? null;
      return { agent, session: main, rank: waiting ? 0 : working ? 1 : main ? 2 : 3 };
    })
    .sort((a, b) => a.rank - b.rank || a.agent.name.localeCompare(b.agent.name, "pt-BR"));
  const active = team.filter((t) => t.session);
  const resting = team.filter((t) => !t.session);

  const projectColor = (project: Project, index: number) => {
    const value = props.sidebar.cores[project.id];
    if (value && /^#[0-9a-f]{6}$/i.test(value)) return value;
    if (value && OBSIDIAN[value]) return OBSIDIAN[value];
    return PROJECT_COLORS[index % PROJECT_COLORS.length];
  };
  const sessionsIn = (project: Project) =>
    sessions.filter((s) => s.status !== "exited" && (s.cwd === project.path || s.cwd.startsWith(project.path + "/") || s.cwd.includes(`/${project.name}/`))).length;

  return (
    <aside className="app-sidebar" data-collapsed={collapsed ? "true" : undefined} aria-label="Barra lateral">
      <div className="as-top" data-tauri-drag-region>
        {inTauri() && !fullscreen && <div className="as-traffic" data-tauri-drag-region aria-hidden="true" />}
        {!collapsed && (
          <span className="as-brand" data-tauri-drag-region>
            <MetisMark size={17} />
            MÊTIS
          </span>
        )}
        <span className="grow" data-tauri-drag-region />
        {!collapsed && <Bell {...props.bell} />}
        <button type="button" className="as-icon" onClick={toggle} aria-label={collapsed ? "Abrir a barra lateral" : "Recolher a barra lateral"} title={collapsed ? "Abrir a barra" : "Recolher a barra"}>
          <Icon d={ICON.sidebar} size={18} />
        </button>
      </div>

      <div className="as-pad">
        <button type="button" className="as-search" onClick={props.onPalette} title="Buscar ou comandar (⌘K)" aria-label="Buscar ou comandar (⌘K)">
          <Icon d={ICON.search} size={16} />
          {!collapsed && (
            <>
              <span className="grow">Buscar ou comandar</span>
              <kbd>⌘K</kbd>
            </>
          )}
        </button>
        {props.pomodoro && (
          <button type="button" className="as-pomodoro" data-phase={props.pomodoro.phase} onClick={props.onPomodoro} title="Pomodoro (abre o Estudo)">
            <Icon d={ICON.clock} size={15} />
            {!collapsed && <span className="mono">{props.pomodoro.label}</span>}
          </button>
        )}
      </div>

      <nav className="as-nav" aria-label="Telas">
        {NAV.map((item) => {
          const on = view === item.view;
          const badge = item.view === "today" ? props.badges.inicio : item.view === "connectors" ? props.badges.conectores : 0;
          return (
            <button
              key={item.key}
              type="button"
              className="as-item"
              data-view={item.view}
              aria-current={on ? "page" : undefined}
              title={collapsed ? item.label : undefined}
              aria-label={collapsed ? item.label : undefined}
              onClick={() => props.onView(item.view)}
            >
              <Icon d={on ? (ICON_FILL[item.key] ?? ICON[item.key]) : ICON[item.key]} size={19} />
              {!collapsed && <span className="grow">{item.label}</span>}
              {badge > 0 && <span className="as-badge">{badge > 99 ? "99+" : badge}</span>}
            </button>
          );
        })}
      </nav>

      <div className="as-scroll">
        <div className="as-section">
          <button type="button" className="as-section-title" onClick={() => props.onView("agents")} title="Casa dos agentes">
            {collapsed ? "·" : `Equipe · ${agents.length}`}
          </button>
          {!collapsed && (
            <button type="button" className="as-icon small" onClick={props.onNewAgent} aria-label="Novo agente" title="Novo agente">
              <Icon d={ICON.plus} size={14} />
            </button>
          )}
        </div>
        <div className="as-team">
          {active.map(({ agent, session }) => {
            const s = session!;
            const waiting = s.status === "waiting";
            const working = s.status === "working";
            const sub = waiting ? "pede você" : working ? (s.title || "trabalhando") : "parado";
            const on = view === "term" && props.focusedId === s.id;
            return (
              <button
                key={agent.id}
                type="button"
                className="as-agent"
                aria-current={on ? "true" : undefined}
                title={`${agent.name} · ${sub}`}
                onClick={() => props.onOpenSession(s.id)}
              >
                <span className="as-av">
                  <AgentAvatar agent={agent} client={client} size={collapsed ? 32 : 36} />
                  <span className={`as-dot${waiting || working ? " pulse" : ""}`} data-status={s.status} />
                </span>
                {!collapsed && (
                  <span className="as-agent-text">
                    <span className="as-agent-name">{agent.name}</span>
                    <span className="as-agent-sub mono" data-status={s.status}>
                      {sub}
                    </span>
                  </span>
                )}
              </button>
            );
          })}
          {resting.length > 0 && (
            <button type="button" className="as-resting" onClick={() => props.onView("agents")} title={resting.map((r) => r.agent.name).join(", ")}>
              <span className="as-resting-faces">
                {resting.slice(0, collapsed ? 1 : 4).map(({ agent }) => (
                  <AgentAvatar key={agent.id} agent={agent} client={client} size={24} radius={8} dim />
                ))}
              </span>
              {!collapsed && <span>{resting.length === 1 ? "1 descansando" : `${resting.length} descansando`}</span>}
            </button>
          )}
          {agents.length === 0 && !collapsed && (
            <button type="button" className="as-resting" onClick={props.onNewAgent}>
              Nenhum agente ainda · criar
            </button>
          )}
        </div>

        <div className="as-section">
          <button type="button" className="as-section-title" data-view="term" onClick={() => props.onProject(null)} title="Terminais e worktrees">
            {collapsed ? "·" : "Projetos"}
          </button>
        </div>
        <div className="as-projects">
          {props.projects.map((project, index) => {
            const on = view === "term" && props.currentProject === project.id;
            const n = sessionsIn(project);
            return (
              <button
                key={project.id}
                type="button"
                className="as-project"
                aria-current={on ? "true" : undefined}
                title={collapsed ? project.name : project.path}
                onClick={() => props.onProject(project)}
              >
                <span className="as-swatch" style={{ background: projectColor(project, index) }} />
                {!collapsed && <span className="grow as-ellipsis">{project.name}</span>}
                {!collapsed && n > 0 && <span className="mono as-count">{n}</span>}
              </button>
            );
          })}
        </div>
      </div>

      <div className="as-foot">
        {!collapsed && <UsageCard usage={props.usage} accounts={props.accounts} onOpen={props.onOpenAccounts} />}
        <div className="as-me">
          <button type="button" className="as-profile" onClick={props.onProfile} title="Perfis e backup">
            <span className="as-initials" data-connection={props.connection}>
              {(props.profile ?? "Pedro").slice(0, 2).toUpperCase()}
            </span>
            {!collapsed && (
              <span className="as-me-text">
                <span>{props.profile ?? "Pedro"}</span>
                <span className="mono as-version" title={CONNECTION_LABEL[props.connection]}>
                  v{__APP_VERSION__} · {CONNECTION_LABEL[props.connection]}
                </span>
              </span>
            )}
          </button>
          {!collapsed && (
            <button type="button" className="as-icon" onClick={props.onCycleTheme} aria-label={`Tema: ${themeLabel(props.theme)}. Trocar`} title={`Tema: ${themeLabel(props.theme)} (clique troca)`}>
              <Icon d={ICON.palette} size={18} />
            </button>
          )}
          <button
            type="button"
            className="as-icon"
            aria-current={view === "settings" ? "page" : undefined}
            onClick={() => props.onView(view === "settings" ? "today" : "settings")}
            aria-label="Ajustes (⌘,)"
            data-view="settings"
            title="Ajustes (⌘,)"
          >
            <Icon d={view === "settings" ? ICON_FILL.gear! : ICON.gear} size={18} />
          </button>
        </div>
      </div>
    </aside>
  );
}

const CONNECTION_LABEL: Record<Connection, string> = { connecting: "conectando", online: "núcleo no ar", offline: "núcleo fora do ar" };
const PROVIDER_NAME: Record<Provider, string> = { claude: "Claude", codex: "Codex" };

/** Uso dos planos na janela de 5 horas, da conta em uso de cada CLI. Clique abre Contas e uso. */
function UsageCard({ usage, accounts, onOpen }: { usage: Usage; accounts: Accounts; onOpen: () => void }) {
  const rows = (["claude", "codex"] as Provider[]).map((provider) => {
    const window = usage[provider]?.[accounts[provider]?.active]?.five_hour;
    return { provider, window };
  });
  const soonest = rows
    .map((r) => r.window?.resets_at ?? null)
    .filter((v): v is number => !!v)
    .sort((a, b) => a - b)[0];
  return (
    <button type="button" className="as-usage" onClick={onOpen} title="Uso dos planos (Ajustes → Contas e uso)">
      {rows.map(({ provider, window }) => {
        const used = window?.used_pct ?? null;
        const hot = used != null && used >= 80;
        return (
          <span key={provider} className="as-usage-row">
            <span className="as-usage-label">{PROVIDER_NAME[provider]}</span>
            <span className="as-usage-track">
              <span style={{ width: `${Math.min(100, used ?? 0)}%`, background: hot ? "var(--warn)" : provider === "claude" ? "var(--acc)" : "var(--run)" }} />
            </span>
            <span className="mono as-usage-pct" style={hot ? { color: "var(--warn)" } : undefined}>
              {pct(used)}
            </span>
          </span>
        );
      })}
      <span className="mono as-usage-foot">{soonest ? `janela de 5 h renova em ${resetIn(soonest)}` : "uso aparece na primeira resposta"}</span>
    </button>
  );
}
