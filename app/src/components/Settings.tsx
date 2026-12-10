import { useEffect, useMemo, useRef, useState } from "react";
import { KindIcon } from "./KindIcon";
import { appIdentity, type CoreClient } from "../lib/core";
import { blockersText } from "../lib/aplicar";
import { PROVIDERS, ago, fold, pct, resetIn, shortPath } from "../lib/format";
import { ACTIONS, formatCombo, hintFor, type Overrides } from "../lib/keymap";
import { ICON, Icon } from "../icons";
import type { Accounts, AppTheme, BrowserProfile, Prefs, Preparo, Project, Provider, RateWindow, SavedCommand, Session, TerminalTheme, ThemeName, Usage, VersionInfo, VoiceStatus } from "../types";
import type { Appearance } from "../lib/appearance";
import { AppearanceSection, BrowserSection, type LinkTarget } from "./SettingsLook";
import { ProfilesSection } from "./SettingsProfiles";
import { AgentsPrefsSection, ResourcesSection, SkillsSection } from "./SettingsSystem";
import { CommandsSection, KeymapSection, TerminalThemeCard, type FindEntry } from "./SettingsTerminal";
import { GitSection } from "./SettingsGit";
import { ModelUsagePanel } from "./ModelUsagePanel";
import { Select } from "../ui/Select";
import { SECTION_ICON } from "./settingsIcons";
import "./settings.css";

export type SettingsSection = "contas" | "agentes" | "git" | "skills" | "recursos" | "aparencia" | "navegador" | "atalhos" | "comandos" | "voz" | "perfis" | "sobre";

const SECTIONS: { key: SettingsSection; label: string; icon: keyof typeof SECTION_ICON }[] = [
  { key: "contas", label: "Contas e uso", icon: "chartBar" },
  { key: "agentes", label: "Agentes e avisos", icon: "bell" },
  { key: "git", label: "Git", icon: "gitBranch" },
  { key: "skills", label: "Skills", icon: "stack" },
  { key: "recursos", label: "Recursos", icon: "cpu" },
  { key: "aparencia", label: "Aparência", icon: "palette" },
  { key: "navegador", label: "Navegador", icon: "globe" },
  { key: "atalhos", label: "Atalhos", icon: "command" },
  { key: "comandos", label: "Comandos salvos", icon: "bookmark" },
  { key: "voz", label: "Voz", icon: "mic" },
  { key: "perfis", label: "Perfis e backup", icon: "userCircle" },
  { key: "sobre", label: "Sobre", icon: "info" },
];

/**
 * O que a busca dos ajustes acha (⌘,): cada linha leva à seção e acende o texto na tela.
 * Os termos trazem sinônimos e o mesmo em inglês e espanhol, para achar como lembrar.
 */
const FIND: FindEntry[] = [
  { section: "contas", label: "Contas e uso", find: "Uso dos modelos", terms: "account accounts login usage limits plan plano cuenta uso limites" },
  { section: "contas", label: "Adicionar conta", terms: "add account new login nova conta agregar cuenta" },
  { section: "contas", label: "Trocar a conta em uso", find: "Usar esta", terms: "switch account activate ativa trocar cambiar cuenta" },
  { section: "contas", label: "Atualizar uso do Codex", find: "Atualizar uso", terms: "refresh usage codex limites" },
  { section: "agentes", label: "Modo de permissão das sessões novas", terms: "permission mode yolo auto manual permisos skip permissions aprovar" },
  { section: "agentes", label: "Confiar nas pastas dos projetos e worktrees da MÊTIS", terms: "trust folder trusted confiar pasta carpeta confianza" },
  { section: "agentes", label: "Manter o Mac acordado", terms: "awake sleep caffeinate dormir despierto energia" },
  { section: "agentes", label: "Avisos", terms: "notifications alerts notificações notificaciones sino bell terminou espera" },
  { section: "agentes", label: "Som", terms: "sound sonido volume beep" },
  { section: "agentes", label: "Silenciar tudo", terms: "mute silence do not disturb silenciar no molestar" },
  { section: "agentes", label: "Hibernar agente parado", terms: "hibernate sleep pause pausar hibernar parado idle memoria cpu" },
  { section: "agentes", label: "Desligar a MÊTIS", terms: "quit shutdown stop core nucleo desligar apagar reiniciar restart" },
  { section: "git", label: "Agente do git", terms: "git commit pr pull request agente receita recipe codex claude" },
  { section: "git", label: "Commit (nada marcado)", find: "Receitas", terms: "receitas recipes prompt commit mensagem message" },
  { section: "git", label: "Pull request", terms: "pr pull request receita github" },
  { section: "git", label: "Assinar os commits", terms: "sign signing gpg ssh assinatura assinar firma commits" },
  { section: "git", label: "Editor externo", terms: "editor vscode visual studio code cursor zed sublime xcode abrir em open in" },
  { section: "skills", label: "Skills", terms: "skills habilidades plugins claude" },
  { section: "recursos", label: "Recursos", terms: "resources memory cpu memoria processos procesos sessões" },
  { section: "aparencia", label: "Aparência", find: "Tema", terms: "appearance theme colors dark light tema cores escuro claro dracula grafite apariencia" },
  { section: "aparencia", label: "Tema do terminal", terms: "terminal theme colors palette paleta cores xterm" },
  { section: "aparencia", label: "Importar do Ghostty", terms: "ghostty import theme importar tema" },
  { section: "aparencia", label: "Colar um tema", terms: "paste theme pegar tema ghostty" },
  { section: "aparencia", label: "Criar tema com prompt", terms: "prompt theme generate gerar tema ia ai cores colors crear" },
  { section: "aparencia", label: "Importar do VS Code ou do Obsidian", terms: "vscode visual studio code cursor obsidian import theme importar tema" },
  { section: "aparencia", label: "Fonte da interface", terms: "font fonte letra tipografia typography interface inter sf pro fuente" },
  { section: "aparencia", label: "Fonte do terminal e do código", terms: "font mono monospace fira code jetbrains menlo terminal editor fonte" },
  { section: "aparencia", label: "Tamanho da letra do terminal", terms: "font size tamanho letra terminal tamaño" },
  { section: "aparencia", label: "Densidade", terms: "density compact comfortable densidade compacta confortavel espaçamento spacing" },
  { section: "aparencia", label: "Zoom da janela", terms: "zoom scale escala aumentar diminuir maior menor" },
  { section: "navegador", label: "Perfis", terms: "browser profiles perfil perfis navegador cookies login contas partition partição" },
  { section: "navegador", label: "Importar cookies do Chrome", terms: "chrome cookies import importar brave edge arc login sessão" },
  { section: "navegador", label: "⌘ + clique num link do terminal abre", find: "clique num link", terms: "links terminal open abrir navegador mac safari chrome routing roteamento" },
  { section: "navegador", label: "Histórico do navegador", terms: "history historico apagar limpar clear navegador" },
  { section: "perfis", label: "Perfis", terms: "profiles perfil perfis pessoal trabalho seller pro separar dados workspace" },
  { section: "perfis", label: "Exportar a configuração", terms: "backup export exportar copia de seguranca zip salvar configuração" },
  { section: "perfis", label: "Importar um backup", find: "Conferir", terms: "backup import importar restaurar restore zip" },
  { section: "atalhos", label: "Atalhos", terms: "shortcuts keybindings hotkeys keyboard teclado atajos remapear" },
  { section: "comandos", label: "Comandos salvos", terms: "saved commands snippets prompts scripts comandos guardados" },
  { section: "voz", label: "Voz", terms: "voice dictation whisper ditado microfone microphone dictado" },
  { section: "voz", label: "Idioma do ditado", terms: "language idioma lingua" },
  { section: "sobre", label: "Sobre", find: "Versão", terms: "about version versao version nucleo core codigo github" },
];

const PROVIDER_INFO: Record<Provider, { title: string; env: string; home: string; usageHint: string }> = {
  claude: {
    title: "Claude Code",
    env: "CLAUDE_CONFIG_DIR",
    home: "~/.claude",
    usageHint: "O uso do Claude aparece depois da primeira resposta numa sessão da conta.",
  },
  codex: {
    title: "Codex",
    env: "CODEX_HOME",
    home: "~/.codex",
    usageHint: "O uso do Codex é lido da própria CLI a cada 3 minutos.",
  },
};

interface Props {
  section: SettingsSection;
  onSection: (section: SettingsSection) => void;
  client: CoreClient | null;
  accounts: Accounts;
  usage: Usage;
  theme: ThemeName;
  onTheme: (theme: ThemeName) => void;
  language: string;
  onLanguage: (language: string) => void;
  run: <T>(action: (core: CoreClient) => Promise<T>) => Promise<T | null>;
  onOpenSession: (provider: Provider, accountId: string, title: string) => void;
  // v0.9.2: agentes e avisos, skills e recursos
  prefs: Prefs | null;
  onSavePrefs: (changes: Partial<Omit<Prefs, "avisos">> & { avisos?: Partial<Prefs["avisos"]> }) => Promise<void>;
  /** Terminais que não saíram (o que desligar ou reiniciar o núcleo fecha). */
  openSessions: number;
  /** Pasta da worktree em foco, para as skills do projeto ("" = só as do usuário). */
  skillsCwd: string;
  skillsCwdLabel: string | null;
  onCloseSession: (id: string) => Promise<void>;
  onGoToSession: (id: string) => void;
  // v0.9.3: atalhos, comandos salvos e tema do terminal
  keymap: Overrides;
  keymapFile: string | null;
  onSaveKeymap: (overrides: Overrides) => Promise<void>;
  onReloadKeymap: () => void;
  commands: SavedCommand[];
  projects: Project[];
  currentProject: string | null;
  onRunCommand: (command: SavedCommand) => void;
  termTheme: TerminalTheme | null;
  onTermTheme: (theme: TerminalTheme | null) => void;
  /** v0.9.4: o terminal da atualização nasceu; a tela vai para ele. */
  onUpdateStarted: (session: Session) => void;
  // v0.9.8: aparência e navegador
  appThemes: AppTheme[];
  appearance: Appearance;
  onAppearance: (value: Appearance) => void;
  profiles: BrowserProfile[];
  defaultProfile: string;
  onDefaultProfile: (id: string) => void;
  linkTarget: LinkTarget;
  onLinkTarget: (value: LinkTarget) => void;
  openTabs: (profileId: string) => number;
  onCloseProfileTabs: (profileId: string) => void;
}

/**
 * Busca nos ajustes: campo no topo da lista de seções (já com o foco ao abrir com ⌘,).
 * Escolher um resultado abre a seção e acende a linha achada.
 */
function SettingsFind({ entries, onPick }: { entries: FindEntry[]; onPick: (entry: FindEntry) => void }) {
  const [query, setQuery] = useState("");
  const [index, setIndex] = useState(0);
  const sectionLabel = (key: string) => SECTIONS.find((s) => s.key === key)?.label ?? key;
  const results = useMemo(() => {
    const words = fold(query).split(/\s+/).filter(Boolean);
    if (!words.length) return [];
    return entries
      .filter((e) => {
        const hay = fold(`${e.label} ${e.terms} ${sectionLabel(e.section)}`);
        return words.every((w) => hay.includes(w));
      })
      .slice(0, 12);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [entries, query]);
  useEffect(() => setIndex(0), [query]);

  const pick = (entry: FindEntry | undefined) => {
    if (!entry) return;
    setQuery("");
    onPick(entry);
  };

  return (
    <div className="settings-find">
      <span className="settings-find-input">
        <Icon d={ICON.search} size={15} />
        <input
          autoFocus
          value={query}
          placeholder="Buscar nos ajustes"
          spellCheck={false}
          aria-label="Buscar nos ajustes"
          onChange={(event) => setQuery(event.target.value)}
          onKeyDown={(event) => {
            if (event.key === "ArrowDown") {
              event.preventDefault();
              setIndex((i) => Math.min(results.length - 1, i + 1));
            } else if (event.key === "ArrowUp") {
              event.preventDefault();
              setIndex((i) => Math.max(0, i - 1));
            } else if (event.key === "Enter") {
              event.preventDefault();
              pick(results[index]);
            } else if (event.key === "Escape" && query) {
              event.preventDefault();
              setQuery("");
            }
          }}
        />
      </span>
      {query && (
        <ul className="settings-find-results" role="listbox" aria-label="Resultados da busca">
          {results.length === 0 && <li className="small settings-find-empty">Nada com “{query}”.</li>}
          {results.map((entry, i) => (
            <li key={`${entry.section}-${entry.label}`} role="presentation">
              <button type="button" role="option" aria-selected={i === index} onMouseEnter={() => setIndex(i)} onClick={() => pick(entry)}>
                <span>{entry.label}</span>
                <span className="small">{sectionLabel(entry.section)}</span>
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

export function Settings(props: Props) {
  const body = useRef<HTMLDivElement>(null);
  const [flash, setFlash] = useState<{ text: string; n: number } | null>(null);

  const entries = useMemo<FindEntry[]>(
    () => [
      ...FIND,
      ...ACTIONS.map((a) => ({
        section: "atalhos",
        label: a.label,
        terms: `atalho shortcut keybinding ${a.group} ${formatCombo((a.id in props.keymap ? props.keymap[a.id] : a.combo) || "")}`,
      })),
      ...props.commands.map((c) => ({ section: "comandos", label: c.nome, terms: `comando command ${c.tipo} ${c.texto.slice(0, 200)}` })),
    ],
    [props.keymap, props.commands],
  );

  // Acende o que a busca achou: a seção pode demorar a carregar, então procura por até 1,5 s.
  useEffect(() => {
    if (!flash) return;
    const wanted = fold(flash.text);
    let tries = 0;
    let lit: Element | null = null;
    const timer = window.setInterval(() => {
      tries += 1;
      // data-find: o nome de um controle que não tem rótulo em texto (o campo do tema por prompt).
      const candidates = body.current?.querySelectorAll("h1, h2, .setting-label, .theme-name, .skill-name, button.pill, [data-find]") ?? [];
      const textOf = (el: Element) => fold(el.getAttribute("data-find") ?? el.textContent ?? "");
      const hit = [...candidates].find((el) => textOf(el).startsWith(wanted)) ?? [...candidates].find((el) => textOf(el).includes(wanted));
      if (hit || tries > 15) {
        window.clearInterval(timer);
        if (!hit) return;
        lit = hit.closest(".setting-row, .card-head, h1, h2") ?? hit;
        lit.scrollIntoView({ block: "center", behavior: "smooth" });
        lit.classList.add("find-flash");
        window.setTimeout(() => lit?.classList.remove("find-flash"), 1800);
      }
    }, 100);
    return () => {
      window.clearInterval(timer);
      lit?.classList.remove("find-flash");
    };
  }, [flash]);

  return (
    <div className="settings">
      <nav className="settings-nav" aria-label="Seções dos ajustes">
        <div className="aj-nav-head">
          <h1 className="screen-title">Ajustes</h1>
          <SettingsFind
            entries={entries}
            onPick={(entry) => {
              props.onSection(entry.section as SettingsSection);
              setFlash((last) => ({ text: entry.find ?? entry.label, n: (last?.n ?? 0) + 1 }));
            }}
          />
        </div>
        <div className="aj-nav-list">
          {SECTIONS.map((item) => {
            const on = props.section === item.key;
            return (
              <button key={item.key} type="button" aria-current={on ? "page" : undefined} onClick={() => props.onSection(item.key)}>
                <Icon d={on ? SECTION_ICON[item.icon].fill : SECTION_ICON[item.icon].regular} size={17} />
                {item.label}
              </button>
            );
          })}
        </div>
        <div className="aj-nav-foot">
          MÊTIS v{__APP_VERSION__} · {props.client ? "núcleo conectado" : "núcleo fora do ar"}
        </div>
      </nav>
      <div className="settings-body" ref={body}>
        {props.section === "contas" && <AccountsSection {...props} />}
        {props.section === "agentes" && (
          <AgentsPrefsSection client={props.client} prefs={props.prefs} onSave={props.onSavePrefs} openSessions={props.openSessions} />
        )}
        {props.section === "git" && <GitSection client={props.client} prefs={props.prefs} onSave={props.onSavePrefs} />}
        {props.section === "skills" && <SkillsSection client={props.client} cwd={props.skillsCwd} cwdLabel={props.skillsCwdLabel} />}
        {props.section === "recursos" && <ResourcesSection client={props.client} onClose={props.onCloseSession} onOpen={props.onGoToSession} />}
        {props.section === "aparencia" && (
          <AppearanceSection
            client={props.client}
            theme={props.theme}
            onTheme={props.onTheme}
            themes={props.appThemes}
            appearance={props.appearance}
            onAppearance={props.onAppearance}
          >
            <TerminalThemeCard client={props.client} value={props.termTheme} onChange={props.onTermTheme} />
          </AppearanceSection>
        )}
        {props.section === "perfis" && <ProfilesSection client={props.client} openSessions={props.openSessions} />}
        {props.section === "navegador" && (
          <BrowserSection
            client={props.client}
            profiles={props.profiles}
            defaultProfile={props.defaultProfile}
            onDefaultProfile={props.onDefaultProfile}
            linkTarget={props.linkTarget}
            onLinkTarget={props.onLinkTarget}
            openTabs={props.openTabs}
            onCloseProfileTabs={props.onCloseProfileTabs}
          />
        )}
        {props.section === "atalhos" && (
          <KeymapSection keymap={props.keymap} file={props.keymapFile} onSave={props.onSaveKeymap} onReload={props.onReloadKeymap} />
        )}
        {props.section === "comandos" && (
          <CommandsSection
            client={props.client}
            commands={props.commands}
            projects={props.projects}
            currentProject={props.currentProject}
            onRun={props.onRunCommand}
            shortcut={hintFor(props.keymap, "comandos")}
          />
        )}
        {props.section === "voz" && <VoiceSection {...props} />}
        {props.section === "sobre" && <AboutSection client={props.client} onUpdateStarted={props.onUpdateStarted} />}
      </div>
    </div>
  );
}

/** Quando a janela do plano zera, em hora local: "zera às 02:10", "zera amanhã às 09:00" ou "zera em 4d6h". */
function resetText(epochSeconds: number | null | undefined): string {
  if (!epochSeconds) return "";
  const at = new Date(epochSeconds * 1000);
  const now = new Date();
  const hour = at.toLocaleTimeString("pt-BR", { hour: "2-digit", minute: "2-digit" });
  if (at.toDateString() === now.toDateString()) return `zera às ${hour}`;
  const tomorrow = new Date(now);
  tomorrow.setDate(now.getDate() + 1);
  if (at.toDateString() === tomorrow.toDateString()) return `zera amanhã às ${hour}`;
  const left = resetIn(epochSeconds);
  return left ? `zera em ${left}` : "";
}

/** Uma janela do plano (5 h ou 7 dias): a barra no acento, que passa à cor de alerta a partir de 80%. */
function LimitBar({ label, window }: { label: string; window?: RateWindow }) {
  const hot = !!window && window.used_pct >= 80;
  const reset = window ? resetText(window.resets_at) : "";
  return (
    <div
      className="aj-limit"
      data-hot={hot ? "true" : undefined}
      title={window ? `Janela de ${label} do plano: ${pct(window.used_pct)} usado${reset ? `, ${reset}` : ""}` : `Janela de ${label}: ainda sem leitura`}
    >
      <span className="aj-limit-k">{label}</span>
      <span className="aj-limit-bar" aria-hidden="true">
        <span style={{ width: `${window ? Math.min(100, Math.max(0, window.used_pct)) : 0}%` }} />
      </span>
      <span className="aj-limit-v mono">
        {window ? `${pct(window.used_pct)}${hot ? " · acima de 80%" : ""}${reset ? ` · ${reset}` : ""}` : "—"}
      </span>
    </div>
  );
}

function AccountsSection({ client, accounts, usage, run, onOpenSession }: Props) {
  const [adding, setAdding] = useState<Provider | null>(null);
  const [name, setName] = useState("");
  const [refreshing, setRefreshing] = useState(false);

  const create = async (provider: Provider) => {
    const account = await run((core) => core.addAccount(provider, name.trim()));
    if (!account) return;
    setAdding(null);
    setName("");
    onOpenSession(provider, account.id, `Login · ${account.name}`);
  };

  const cards = (
    <>
      <div className="aj-accounts">
        {PROVIDERS.map((provider) => {
          const info = PROVIDER_INFO[provider];
          const entry = accounts[provider];
          const active = entry.accounts.find((a) => a.active) ?? entry.accounts.find((a) => a.id === entry.active);
          const activePlan = active ? usage[provider][active.id]?.plan : undefined;
          return (
            <div className="aj-account-card" key={provider}>
              <header className="card-head aj-acc-head">
                <span className="aj-acc-glyph">
                  <KindIcon kind={provider} size={18} />
                </span>
                <span className="aj-acc-title">
                  <h2>{info.title}</h2>
                  <span className="small">
                    {active ? `conta ${active.name}` : "sem conta"}
                    {activePlan ? ` · plano ${activePlan}` : ""}
                    {entry.accounts.length > 1 ? ` · ${entry.accounts.length} contas` : ""}
                  </span>
                </span>
                <span className="path-chip" title="A variável que aponta a pasta da conta">
                  {info.env}
                </span>
              </header>
              <ul className="aj-acc-list">
                {entry.accounts.map((account) => {
                  const limits = usage[provider][account.id];
                  return (
                    <li key={account.id} className="aj-acc" data-active={account.active ? "true" : undefined}>
                      <div className="aj-acc-row">
                        <span className="aj-acc-main">
                          <span className="aj-acc-name">
                            {account.name}
                            {limits?.plan && <span className="chip plan-chip">{limits.plan}</span>}
                          </span>
                          <span className="small mono">{account.dir ? shortPath(account.dir) : `${info.home} (pasta de sempre)`}</span>
                        </span>
                        {account.active ? (
                          <span className="aj-on">em uso</span>
                        ) : (
                          <button type="button" className="pill" onClick={() => run((core) => core.activateAccount(provider, account.id))}>
                            Usar esta
                          </button>
                        )}
                      </div>
                      <LimitBar label="5 h" window={limits?.five_hour} />
                      <LimitBar label="7 dias" window={limits?.seven_day} />
                      <div className="aj-acc-row aj-acc-foot">
                        {limits?.updated_at ? (
                          <span className="small" title="O limite do Claude chega pela statusline das sessões abertas pela MÊTIS">
                            visto {ago(limits.updated_at * 1000)}
                          </span>
                        ) : (
                          <span className="small">{provider === "claude" ? "aparece na primeira resposta de uma sessão da MÊTIS" : ""}</span>
                        )}
                        <button
                          type="button"
                          className="pill ghost"
                          title="Abre um terminal desta conta (faz o login se for a primeira vez)"
                          onClick={() => onOpenSession(provider, account.id, `${info.title} · ${account.name}`)}
                        >
                          Abrir sessão
                        </button>
                      </div>
                    </li>
                  );
                })}
              </ul>
              {adding === provider && (
                <form
                  className="aj-add-account"
                  onSubmit={(event) => {
                    event.preventDefault();
                    if (name.trim()) void create(provider);
                  }}
                >
                  <input
                    autoFocus
                    value={name}
                    maxLength={60}
                    placeholder="Nome da conta, ex.: Trabalho"
                    aria-label={`Nome da conta nova do ${info.title}`}
                    onChange={(event) => setName(event.target.value)}
                  />
                  <button type="submit" className="btn primary" disabled={!name.trim()}>
                    Criar e entrar
                  </button>
                  <button type="button" className="btn" onClick={() => setAdding(null)}>
                    Cancelar
                  </button>
                  <span className="small">Abre um terminal com o login oficial do {info.title} para essa conta.</span>
                </form>
              )}
              <div className="aj-acc-actions">
                <button
                  type="button"
                  className="pill"
                  onClick={() => {
                    setAdding(adding === provider ? null : provider);
                    setName("");
                  }}
                >
                  <Icon d={ICON.plus} size={13} />
                  Adicionar conta
                </button>
                {provider === "codex" && (
                  <button
                    type="button"
                    className="pill ghost"
                    disabled={refreshing}
                    onClick={async () => {
                      setRefreshing(true);
                      await run((core) => core.refreshUsage());
                      setRefreshing(false);
                    }}
                  >
                    <Icon d={ICON.refresh} size={13} />
                    {refreshing ? "Lendo…" : "Atualizar uso"}
                  </button>
                )}
              </div>
              <p className="small aj-acc-hint">
                {info.usageHint} No terminal: <span className="mono">metis switch {provider} &lt;conta&gt;</span>. A troca vale para as sessões novas.
              </p>
            </div>
          );
        })}
      </div>
      <p className="small aj-accounts-note">
        Cada conta é uma pasta de configuração com o próprio login, e o Claude Code e o Codex rodam aqui como no seu terminal. A MÊTIS não lê nem guarda
        token: o login acontece na própria CLI, na primeira vez que você abre uma sessão da conta.
      </p>
    </>
  );

  return (
    <section className="settings-page aj-contas">
      <ModelUsagePanel client={client} accounts={cards} />
    </section>
  );
}

function VoiceSection({ client, language, onLanguage, run }: Props) {
  const [status, setStatus] = useState<VoiceStatus | null>(null);

  useEffect(() => {
    if (!client) return;
    let alive = true;
    const read = () => client.voiceStatus().then((value) => alive && setStatus(value), () => undefined);
    read();
    const timer = window.setInterval(read, 1500);
    return () => {
      alive = false;
      window.clearInterval(timer);
    };
  }, [client]);

  const STATE_LABEL: Record<VoiceStatus["state"], string> = {
    idle: "carrega no primeiro ditado",
    loading: "carregando…",
    ready: "pronto",
    error: "com erro",
  };

  return (
    <section className="settings-page">
      <h1>Voz</h1>
      <p className="lead">
        Aperte <b>Ditar</b> na barra de entrada (ou ⌘⇧M), fale e aperte <b>Parar</b>. O áudio é transcrito no seu Mac pelo
        Whisper, sem internet e sem custo, e o texto cai na barra para você revisar antes de enviar.
      </p>
      <div className="card">
        <div className="setting-row">
          <span className="setting-label">
            Modelo
            <span className="small">Whisper “{status?.model ?? "small"}”, em ~/.harness/modelos</span>
          </span>
          <span className="chip">{status ? STATE_LABEL[status.state] : "…"}</span>
          <button
            type="button"
            className="pill"
            disabled={!status || status.state === "loading" || status.state === "ready"}
            onClick={() => run((core) => core.prepareVoice())}
          >
            Carregar agora
          </button>
        </div>
        {status?.error && <div className="error-box">{status.error}</div>}
        <div className="setting-row">
          <span className="setting-label">
            Idioma do ditado
            <span className="small">Termos técnicos em inglês no meio da frase são esperados.</span>
          </span>
          <Select value={language} onChange={(choice) => onLanguage(choice)}>
            <option value="pt">Português</option>
            <option value="en">Inglês</option>
            <option value="es">Espanhol</option>
          </Select>
        </div>
      </div>
    </section>
  );
}

/** v1.18.0 (A3): o que a linha Atualização diz, pelo estado da preparação da versão nova. */
function updateText(info: VersionInfo): string {
  const prep = info.preparo;
  if (!info.nova) return `Esta é a mais nova${info.ultima ? ` (${info.ultima})` : ""}. A MÊTIS procura sozinha a cada 2 horas e logo depois de lançar.`;
  if (prep?.estado === "pronta") {
    const when = info.ocioso_min ? `depois de ${info.ocioso_min} min sem ninguém trabalhando ou ` : "";
    return `A ${info.nova} está pronta: montada e testada em segundo plano. Ela entra sozinha ${when}ao abrir a MÊTIS, com os terminais vivos; Atualizar agora não espera.`;
  }
  if (prep?.estado === "erro")
    return `A ${info.nova} ficou com erro na preparação e não é oferecida: ${prep.erro || "a montagem parou"}. A versão em uso segue igual.`;
  if (prep?.estado === "preparando" || info.preparando)
    return `A ${info.nova} está sendo preparada em segundo plano (${prep?.passo || "montando"}). Ela aparece aqui pronta para atualizar, sem esperar build.`;
  return `A ${info.nova} está no repositório e ainda não foi preparada. Atualizar abre um terminal que monta a versão nova (a primeira compilação demora alguns minutos); depois é fechar e abrir a MÊTIS.`;
}

/**
 * Sobre (v0.9.4): a versão em uso e de onde ela roda. A MÊTIS instalada (scripts/instalar.sh)
 * procura versão nova no repositório e atualiza num terminal à vista; a de desenvolvimento
 * (scripts/dev.sh) só mostra de onde roda.
 */
function AboutSection({ client, onUpdateStarted }: { client: CoreClient | null; onUpdateStarted: (session: Session) => void }) {
  const [info, setInfo] = useState<VersionInfo | null>(null);
  const [busy, setBusy] = useState<"buscar" | "atualizar" | "preparar" | "aplicar" | "voltar" | null>(null);
  const [error, setError] = useState<string | null>(null);
  /** A4: o que segurou o Atualizar agora (ou o Voltar), com a opção de passar por cima. */
  const [held, setHeld] = useState<{ gatilho: "agora" | "voltar"; versao?: string; motivos: string[] } | null>(null);

  const load = async (buscar: boolean) => {
    if (!client) return;
    setBusy(buscar ? "buscar" : null);
    setError(null);
    try {
      setInfo(await client.systemVersion(buscar));
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : String(cause));
    } finally {
      setBusy(null);
    }
  };

  useEffect(() => {
    void load(false);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [client]);

  // v1.18.0 (A3): a preparação em segundo plano anda enquanto a tela está aberta.
  useEffect(() => {
    const onPrep = (event: Event) => {
      const preparo = (event as CustomEvent<Preparo>).detail;
      setInfo((old) =>
        old && preparo?.versao && preparo.versao === old.nova ? { ...old, preparo, preparando: preparo.estado === "preparando" } : old,
      );
    };
    window.addEventListener("metis:preparo", onPrep);
    return () => window.removeEventListener("metis:preparo", onPrep);
  }, []);

  const prepare = async () => {
    if (!client) return;
    setBusy("preparar");
    setError(null);
    try {
      await client.systemPrepare();
      // Do núcleo, não um "preparando" de mentira: um erro rápido pode ter chegado antes da resposta.
      setInfo(await client.systemVersion(false));
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : String(cause));
    } finally {
      setBusy(null);
    }
  };

  const update = async () => {
    if (!client || !info?.nova) return;
    setBusy("atualizar");
    setError(null);
    try {
      onUpdateStarted(await client.systemUpdate(info.nova));
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : String(cause));
    } finally {
      setBusy(null);
    }
  };

  /** A4: a versão pronta entra agora (a tela cobre a janela) ou volta para a anterior guardada. */
  const apply = async (gatilho: "agora" | "voltar", versao?: string, forcar = false) => {
    if (!client) return;
    setBusy(gatilho === "voltar" ? "voltar" : "aplicar");
    setError(null);
    setHeld(null);
    try {
      const me = await appIdentity();
      const answer = await client.applyNow({ gatilho, versao, forcar, pid: me?.pid, exe: me?.exe });
      if (answer.aplicando) {
        if (answer.aplicar) window.dispatchEvent(new CustomEvent("metis:aplicar", { detail: answer.aplicar }));
      } else setHeld({ gatilho, versao, motivos: answer.motivos });
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : String(cause));
    } finally {
      setBusy(null);
    }
  };

  const goBack = async () => {
    const back = info?.anterior;
    if (!client || !back) return;
    if (back.pronta) return apply("voltar", back.versao);
    // Cópia de antes da A4, sem o app guardado: volta pelo terminal, como antes (o instalar.sh monta).
    setBusy("voltar");
    setError(null);
    try {
      onUpdateStarted(await client.systemUpdate(back.versao));
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : String(cause));
    } finally {
      setBusy(null);
    }
  };

  const saveIdle = async (minutes: number) => {
    if (!client) return;
    try {
      await client.savePrefs({ atualizar_ocioso_min: minutes });
      setInfo((old) => (old ? { ...old, ocioso_min: minutes } : old));
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : String(cause));
    }
  };

  const coreOld = info && info.versao !== __APP_VERSION__;
  const prep = info?.preparo ?? null;
  return (
    <section className="settings-page">
      <h1>Sobre</h1>
      <div className="card">
        <div className="setting-row">
          <span className="setting-label">
            Versão
            <span className="small">
              {!info
                ? "…"
                : info.instalada
                  ? `A MÊTIS de uso, instalada da versão ${info.tag}.`
                  : `A MÊTIS de desenvolvimento, rodando do repositório.`}
              {coreOld ? ` O núcleo em execução é a v${info!.versao}.` : ""}
            </span>
          </span>
          <span className="mono">v{__APP_VERSION__}</span>
        </div>
        {info?.instalada ? (
          <div className="setting-row">
            <span className="setting-label">
              Atualização
              <span className="small">
                {updateText(info)}
                {prep?.estado === "erro" && prep.log ? <span className="mono"> Registro: {prep.log}</span> : null}
              </span>
            </span>
            {info.nova && prep?.estado === "erro" ? (
              <button type="button" className="pill ghost" disabled={!!busy || info.preparando} onClick={() => void prepare()}>
                {busy === "preparar" ? "Começando…" : "Tentar de novo"}
              </button>
            ) : info.nova && prep?.estado === "pronta" ? (
              <button type="button" className="pill" disabled={!!busy} onClick={() => void apply("agora")}>
                {busy === "aplicar" ? "Começando…" : "Atualizar agora"}
              </button>
            ) : info.nova && !prep && !info.preparando ? (
              <button type="button" className="pill" disabled={!!busy} onClick={() => void update()}>
                {busy === "atualizar" ? "Abrindo…" : `Atualizar para ${info.nova}`}
              </button>
            ) : info.nova ? null : (
              <button type="button" className="pill ghost" disabled={!!busy} onClick={() => void load(true)}>
                {busy === "buscar" ? "Procurando…" : "Procurar agora"}
              </button>
            )}
          </div>
        ) : (
          info && (
            <div className="setting-row">
              <span className="setting-label">
                Instalar a de uso
                <span className="small">
                  Esta janela recompila quando o código muda. Para o dia a dia, instale a versão marcada mais nova
                  {info.ultima ? ` (${info.ultima})` : ""} com <span className="mono">scripts/instalar.sh</span>: ela vai para
                  /Applications e usa os seus dados em ~/.harness.
                </span>
              </span>
            </div>
          )
        )}
        {held && (
          <div className="error-box">
            Ainda não deu: {blockersText(held.motivos)}.{" "}
            {!held.motivos.some((m) => /não há|já é a versão|não está pronta|não tem o app|desenvolvimento|andamento|com erro/.test(m)) && (
              <button type="button" className="link-btn" disabled={!!busy} onClick={() => void apply(held.gatilho, held.versao, true)}>
                {held.gatilho === "voltar" ? "Voltar mesmo assim" : "Atualizar mesmo assim"}
              </button>
            )}
          </div>
        )}
        {info?.instalada && (
          <div className="setting-row">
            <span className="setting-label">
              Entrar sozinha
              <span className="small">
                A versão pronta entra sozinha quando ninguém trabalha há esse tempo (nenhum agente trabalhando, nenhum lote, tarefa da coluna Auto
                ou automação rodando e nada digitado), com uma tela mostrando as novidades. Ao abrir a MÊTIS ela entra sempre.
              </span>
            </span>
            <div className="segmented" role="radiogroup" aria-label="Entrar sozinha depois de">
              {[5, 10, 15, 30, 0].map((minutes) => (
                <button key={minutes} type="button" role="radio" aria-checked={(info.ocioso_min ?? 5) === minutes} onClick={() => void saveIdle(minutes)}>
                  {minutes ? `${minutes} min` : "Só ao abrir"}
                </button>
              ))}
            </div>
          </div>
        )}
        {info?.instalada && info.anterior && (
          <div className="setting-row">
            <span className="setting-label">
              Voltar
              <span className="small">
                {info.anterior.pronta
                  ? `O app da ${info.anterior.versao} ficou guardado: voltar é a mesma troca, sem build, com os terminais vivos.`
                  : `A ${info.anterior.versao} ficou guardada sem o app pronto: voltar abre um terminal que monta e instala ela; depois é fechar e abrir a MÊTIS.`}
              </span>
            </span>
            <button type="button" className="pill ghost" disabled={!!busy} onClick={() => void goBack()}>
              {busy === "voltar" ? "Começando…" : `Voltar para ${info.anterior.versao}`}
            </button>
          </div>
        )}
        {error && <div className="error-box">{error}</div>}
        <div className="setting-row">
          <span className="setting-label">
            Pasta
            <span className="small mono">{info?.pasta ?? "—"}</span>
          </span>
        </div>
        <div className="setting-row">
          <span className="setting-label">Núcleo</span>
          <span className="mono small">{client?.info.url ?? "—"}</span>
        </div>
        <div className="setting-row">
          <span className="setting-label">Código</span>
          <span className="mono small">github.com/PedroAugusto2305/personal-harness</span>
        </div>
      </div>
      <p className="small">Os atalhos estão em Ajustes → Atalhos, onde dá para mudar qualquer um. A lista de mudanças de cada versão está no CHANGELOG.md.</p>
    </section>
  );
}
