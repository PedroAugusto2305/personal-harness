import { useEffect, useMemo, useState, type CSSProperties, type ReactNode } from "react";
import { browser } from "../lib/browser";
import { CoreError, type CoreClient } from "../lib/core";
import {
  BUILTIN_THEMES,
  fontInstalled,
  MONO_FONTS,
  themeKey,
  themeLabel,
  UI_FONTS,
  ZOOM_STEPS,
  type Appearance,
  type Density,
} from "../lib/appearance";
import { ICON, Icon } from "../icons";
import { AJ_ICON } from "./settingsIcons";
import type { AppTheme, AppThemeSource, BrowserProfile, CookieSource, ThemeName } from "../types";
import { Select } from "../ui/Select";

const errorText = (cause: unknown) => (cause instanceof Error ? cause.message : String(cause));

/** Miniatura de um tema (v1.9.0, do protótipo): a barra lateral, um título, um cartão e o botão no
 *  acento, nas cores do próprio tema (os tokens do tema do núcleo por cima do de base). */
function Preview({ name, theme }: { name: ThemeName; theme?: AppTheme }) {
  const style = theme ? (Object.fromEntries(Object.entries(theme.cores).map(([k, v]) => [`--${k}`, v])) as CSSProperties) : undefined;
  return (
    <span className="aj-tp" data-theme={theme ? (theme.base === "claro" ? "claro" : "dracula") : name} style={style} aria-hidden="true">
      <span className="aj-tp-side">
        <span className="aj-tp-line strong" />
        <span className="aj-tp-line" />
        <span className="aj-tp-line short" />
      </span>
      <span className="aj-tp-main">
        <span className="aj-tp-title" />
        <span className="aj-tp-card" />
        <span className="aj-tp-acc" />
      </span>
    </span>
  );
}

const ORIGIN: Record<AppTheme["origem"], string> = { prompt: "por prompt", vscode: "do VS Code", obsidian: "do Obsidian" };

interface AppearanceProps {
  client: CoreClient | null;
  theme: ThemeName;
  onTheme: (theme: ThemeName) => void;
  themes: AppTheme[];
  appearance: Appearance;
  onAppearance: (value: Appearance) => void;
  children?: ReactNode;
}

/**
 * Aparência (v0.9.8): os três temas da MÊTIS, os feitos por prompt e os importados do VS Code
 * e do Obsidian, com fontes, densidade e zoom.
 */
export function AppearanceSection({ client, theme, onTheme, themes, appearance, onAppearance, children }: AppearanceProps) {
  const [prompt, setPrompt] = useState("");
  const [making, setMaking] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [notes, setNotes] = useState<string[]>([]);
  const [sources, setSources] = useState<AppThemeSource[] | null>(null);
  const [source, setSource] = useState("");
  const [importing, setImporting] = useState(false);
  /** O zoom escolhido no controle deslizante, enquanto ele não é solto. */
  const [zoomDraft, setZoomDraft] = useState<number | null>(null);

  const created = (made: AppTheme) => {
    onTheme(themeKey(made));
    setNotes(made.ajustes);
  };

  const make = async () => {
    if (!client || prompt.trim().length < 3) return;
    setMaking(true);
    setProblem(null);
    setNotes([]);
    try {
      created(await client.promptAppTheme(prompt.trim()));
      setPrompt("");
    } catch (cause) {
      setProblem(errorText(cause));
    } finally {
      setMaking(false);
    }
  };

  const loadSources = async () => {
    if (!client) return;
    try {
      const answer = await client.appThemeSources();
      setSources(answer.fontes);
      setSource(answer.fontes.find((f) => f.em_uso)?.id ?? answer.fontes[0]?.id ?? "");
    } catch (cause) {
      setProblem(errorText(cause));
    }
  };

  const importOne = async () => {
    if (!client || !source) return;
    setImporting(true);
    setProblem(null);
    setNotes([]);
    try {
      created(await client.importAppTheme(source));
    } catch (cause) {
      setProblem(errorText(cause));
    } finally {
      setImporting(false);
    }
  };

  const remove = async (item: AppTheme) => {
    if (!client) return;
    if (theme === themeKey(item)) onTheme("dracula");
    await client.deleteAppTheme(item.id).catch((cause) => setProblem(errorText(cause)));
  };

  const fonts = useMemo(
    () => ({
      ui: UI_FONTS.filter((f) => f.embutida || f.valor === appearance.ui || fontInstalled(f.valor)),
      mono: MONO_FONTS.filter((f) => f.embutida || f.valor === appearance.mono || fontInstalled(f.valor)),
    }),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [],
  );
  const set = (change: Partial<Appearance>) => onAppearance({ ...appearance, ...change });
  const grouped = (origin: AppThemeSource["origem"]) => (sources ?? []).filter((s) => s.origem === origin);

  const termSizes = [11, 12, 13, 14, 15, 16];
  const termSize = Math.min(16, Math.max(11, appearance.termSize));
  const zoomIndex = (value: number) => {
    const i = ZOOM_STEPS.findIndex((step) => Math.abs(step - value) < 0.001);
    return i >= 0 ? i : ZOOM_STEPS.indexOf(1);
  };
  const shownZoom = zoomDraft ?? appearance.zoom;
  const commitZoom = () => {
    if (zoomDraft != null && Math.abs(zoomDraft - appearance.zoom) > 0.001) set({ zoom: zoomDraft });
    setZoomDraft(null);
  };
  const fill = (index: number, count: number) => ({ "--p": `${(index / Math.max(1, count - 1)) * 100}%` }) as CSSProperties;
  const check = <Icon d={AJ_ICON.checkCircle} size={16} />;

  return (
    <section className="settings-page aj-look">
      <div className="aj-block">
        <div className="aj-block-head">
          <h2>Tema</h2>
          <p className="lead">As cores saem do tema. Trocar aqui muda o app inteiro na hora, da barra lateral aos terminais.</p>
        </div>
        <div className="aj-themes">
          {BUILTIN_THEMES.map((name) => (
            <button key={name} type="button" className="aj-theme" aria-pressed={theme === name} onClick={() => onTheme(name)}>
              <Preview name={name} />
              <span className="aj-theme-label">
                <span className="theme-name">{themeLabel(name)}</span>
                {theme === name && check}
              </span>
            </button>
          ))}
          {themes.map((item) => (
            <div key={item.id} className="aj-theme custom" data-on={theme === themeKey(item) ? "true" : undefined}>
              <button type="button" className="aj-theme-pick" aria-pressed={theme === themeKey(item)} onClick={() => onTheme(themeKey(item))} title={item.fonte}>
                <Preview name={themeKey(item)} theme={item} />
                <span className="aj-theme-label">
                  <span className="theme-name">{item.nome}</span>
                  {theme === themeKey(item) && check}
                </span>
                <span className="small aj-theme-origin">{ORIGIN[item.origem]}</span>
              </button>
              <button type="button" className="icon-btn aj-theme-remove" title="Apagar este tema" aria-label={`Apagar o tema ${item.nome}`} onClick={() => void remove(item)}>
                <Icon d={ICON.trash} size={13} />
              </button>
            </div>
          ))}
        </div>

        <form
          className="aj-prompt"
          data-find="Criar tema com prompt"
          onSubmit={(event) => {
            event.preventDefault();
            void make();
          }}
        >
          <span className="aj-prompt-icon">
            <Icon d={AJ_ICON.magicWand} size={18} />
          </span>
          <input
            value={prompt}
            onChange={(event) => setPrompt(event.target.value)}
            placeholder="Criar tema com prompt: “noite em Atenas, mármore escuro com dourado e azul do Egeu”"
            aria-label="Criar tema com prompt"
            maxLength={400}
            disabled={making}
          />
          <button type="submit" className="btn primary" disabled={!client || making || prompt.trim().length < 3}>
            {making ? "Gerando…" : "Gerar"}
          </button>
        </form>
        <div className="aj-prompt-foot">
          <Icon d={AJ_ICON.shieldCheck} size={15} />
          <span>O Claude gera o tema e a MÊTIS confere o contraste do texto (e corrige o que precisar).</span>
          <span className="grow" />
          {sources === null && (
            <button type="button" className="aj-link" data-find="Importar do VS Code ou do Obsidian" disabled={!client} onClick={() => void loadSources()}>
              Importar do VS Code ou do Obsidian
            </button>
          )}
        </div>
        {sources !== null && (
          <div className="card aj-import">
            <div className="setting-row">
              <span className="setting-label">
                Importar do VS Code ou do Obsidian
                <span className="small">Os temas instalados no VS Code (e no Cursor) e os dos cofres do Obsidian, convertidos para as cores da MÊTIS.</span>
              </span>
              <div className="theme-import">
                <Select value={source} onChange={(choice) => setSource(choice)} aria-label="Tema para importar">
                  {(["vscode", "obsidian"] as const).map((origin) =>
                    grouped(origin).length ? (
                      <optgroup key={origin} label={origin === "vscode" ? "VS Code" : "Obsidian"}>
                        {grouped(origin).map((item) => (
                          <option key={item.id} value={item.id}>
                            {item.nome} · {item.base}
                            {item.em_uso ? " (em uso)" : ""}
                          </option>
                        ))}
                      </optgroup>
                    ) : null,
                  )}
                </Select>
                <button type="button" className="btn" disabled={!source || importing} onClick={() => void importOne()}>
                  {importing ? "Importando…" : "Importar"}
                </button>
              </div>
            </div>
          </div>
        )}
        {problem && <div className="error-box">{problem}</div>}
        {notes.length > 0 && <p className="small theme-notes">Ajustes de contraste: {notes.join("; ")}.</p>}
      </div>

      <div className="aj-block">
        <h2>Letras e tamanho</h2>
        <div className="aj-rows">
          <div className="setting-row">
            <span className="setting-label">
              Fonte da interface
              <span className="small">Menus, cartões e conversa. Só aparecem as instaladas neste Mac.</span>
            </span>
            <Select className="aj-select" value={appearance.ui} onChange={(choice) => set({ ui: choice })} aria-label="Fonte da interface">
              {fonts.ui.map((f) => (
                <option key={f.valor} value={f.valor}>
                  {f.nome}
                </option>
              ))}
            </Select>
          </div>
          <div className="setting-row">
            <span className="setting-label">
              Fonte do terminal e do código
              <span className="small">Monoespaçada: terminais, editores e comparações.</span>
            </span>
            <Select
              className="aj-select"
              value={appearance.mono}
              onChange={(choice) => set({ mono: choice })}
              aria-label="Fonte mono"
              style={{ fontFamily: `"${appearance.mono}", var(--mono)` }}
            >
              {fonts.mono.map((f) => (
                <option key={f.valor} value={f.valor}>
                  {f.nome}
                </option>
              ))}
            </Select>
          </div>
          <div className="setting-row">
            <span className="setting-label">
              Tamanho da letra do terminal
              <span className="small">De 11 a 16.</span>
            </span>
            <span className="aj-range">
              <input
                type="range"
                min={11}
                max={16}
                step={1}
                value={termSize}
                style={fill(termSizes.indexOf(termSize), termSizes.length)}
                aria-label="Tamanho da letra do terminal"
                onChange={(event) => set({ termSize: Number(event.target.value) })}
              />
              <span className="mono aj-range-value">{termSize}</span>
            </span>
          </div>
          <div className="setting-row">
            <span className="setting-label">
              Densidade
              <span className="small">Quanto espaço entre as linhas das listas, das abas e da barra lateral.</span>
            </span>
            <div className="segmented" role="radiogroup" aria-label="Densidade">
              {(
                [
                  ["compacta", "Compacta"],
                  ["normal", "Normal"],
                  ["confortavel", "Confortável"],
                ] as [Density, string][]
              ).map(([value, label]) => (
                <button key={value} type="button" role="radio" aria-checked={appearance.density === value} onClick={() => set({ density: value })}>
                  {label}
                </button>
              ))}
            </div>
          </div>
          <div className="setting-row">
            <span className="setting-label">
              Zoom da janela
              <span className="small">
                De {Math.round(ZOOM_STEPS[0] * 100)}% a {Math.round(ZOOM_STEPS[ZOOM_STEPS.length - 1] * 100)}%. ⌘+ e ⌘- também mudam; ⌘0 volta a 100%.
              </span>
            </span>
            <span className="aj-range">
              {/* O zoom só vale ao soltar: mudar a escala no meio do arrasto tiraria o controle de baixo do ponteiro. */}
              <input
                type="range"
                min={0}
                max={ZOOM_STEPS.length - 1}
                step={1}
                value={zoomIndex(shownZoom)}
                style={fill(zoomIndex(shownZoom), ZOOM_STEPS.length)}
                aria-label="Zoom da janela"
                aria-valuetext={`${Math.round(shownZoom * 100)}%`}
                onChange={(event) => setZoomDraft(ZOOM_STEPS[Number(event.target.value)] ?? 1)}
                onPointerUp={commitZoom}
                onKeyUp={commitZoom}
                onBlur={commitZoom}
              />
              <span className="mono aj-range-value">{Math.round(shownZoom * 100)}%</span>
            </span>
          </div>
        </div>
      </div>
      {children}
    </section>
  );
}

// --- Navegador ------------------------------------------------------------------------------

export type LinkTarget = "metis" | "mac";

interface BrowserProps {
  client: CoreClient | null;
  profiles: BrowserProfile[];
  defaultProfile: string;
  onDefaultProfile: (id: string) => void;
  linkTarget: LinkTarget;
  onLinkTarget: (value: LinkTarget) => void;
  /** Abas abertas por perfil (apagar um perfil fecha as dele antes). */
  openTabs: (profileId: string) => number;
  onCloseProfileTabs: (profileId: string) => void;
}

/** Navegador (v0.9.8): perfis com cofres separados, cookies do Chrome, histórico e links. */
export function BrowserSection(props: BrowserProps) {
  const { client, profiles } = props;
  const [name, setName] = useState("");
  const [renaming, setRenaming] = useState<{ id: string; nome: string } | null>(null);
  const [problem, setProblem] = useState<string | null>(null);
  const [done, setDone] = useState<string | null>(null);
  const [sources, setSources] = useState<CookieSource[] | null>(null);
  const [source, setSource] = useState("");
  const [target, setTarget] = useState("padrao");
  const [domains, setDomains] = useState("");
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (!done) return;
    const timer = window.setTimeout(() => setDone(null), 6000);
    return () => window.clearTimeout(timer);
  }, [done]);

  const fail = (cause: unknown) => setProblem(cause instanceof CoreError ? cause.message : errorText(cause));

  const create = async () => {
    if (!client || !name.trim()) return;
    setProblem(null);
    try {
      await client.createBrowserProfile(name.trim());
      setName("");
    } catch (cause) {
      fail(cause);
    }
  };

  const rename = async () => {
    if (!client || !renaming?.nome.trim()) return;
    try {
      await client.renameBrowserProfile(renaming.id, renaming.nome.trim());
      setRenaming(null);
    } catch (cause) {
      fail(cause);
    }
  };

  const remove = async (profile: BrowserProfile) => {
    if (!client || !profile.identificador) return;
    setProblem(null);
    props.onCloseProfileTabs(profile.id);
    try {
      // As abas dele precisam sumir antes de o WebKit apagar o cofre, e fechar a página nativa
      // termina depois (o WebKit solta o cofre aos poucos). Enquanto ele recusa por o cofre
      // ainda estar em uso, tenta de novo, por até 15 s; o perfil só sai da lista depois disso.
      if (browser.available()) {
        const started = Date.now();
        for (let wait = 400; ; wait = Math.min(wait * 2, 2000)) {
          await new Promise((done) => window.setTimeout(done, wait));
          try {
            await browser.removeProfile(profile.identificador);
            break;
          } catch (cause) {
            if (Date.now() - started > 15000) throw cause;
          }
        }
      }
      await client.deleteBrowserProfile(profile.id);
      if (props.defaultProfile === profile.id) props.onDefaultProfile("padrao");
      setDone(`Perfil ${profile.nome} apagado, com os cookies e os dados dele.`);
    } catch (cause) {
      fail(cause);
    }
  };

  const loadSources = async () => {
    if (!client) return;
    try {
      const answer = await client.cookieSources();
      setSources(answer.fontes);
      setSource(answer.fontes[0]?.id ?? "");
    } catch (cause) {
      fail(cause);
    }
  };

  const importCookies = async () => {
    if (!client || !source) return;
    setBusy(true);
    setProblem(null);
    try {
      const list = domains
        .split(/[\s,]+/)
        .map((d) => d.trim())
        .filter(Boolean);
      const answer = await client.readCookies(source, list);
      // Os de localhost ficam de fora (a não ser que você peça): o Chrome junta cookies de
      // todo projeto local, e o servidor de dev responde 431 com o cabeçalho grande demais.
      const local = (domain: string) => ["localhost", "127.0.0.1", "[::1]"].includes(domain.replace(/^\./, ""));
      const wantsLocal = list.some(local);
      const cookies = answer.cookies.filter((c) => wantsLocal || !local(c.dominio));
      const skipped = answer.cookies.length - cookies.length;
      const profile = profiles.find((p) => p.id === target);
      if (!browser.available()) throw new Error("importar cookies só funciona no app");
      const count = await browser.importCookies(profile?.identificador ?? null, cookies);
      const from = sources?.find((s) => s.id === source);
      setDone(
        `${count} cookie(s) do ${from?.navegador ?? "Chrome"} (${from?.perfil ?? source}) no perfil ${profile?.nome ?? "Padrão"}` +
          (answer.ignorados ? `; ${answer.ignorados} não decifraram` : "") +
          (skipped ? `; ${skipped} de localhost ficaram de fora` : "") +
          ". Recarregue as abas desse perfil.",
      );
    } catch (cause) {
      fail(cause);
    } finally {
      setBusy(false);
    }
  };

  const clearHistory = async () => {
    if (!client) return;
    await client.clearWebHistory().then(
      () => setDone("Histórico do navegador apagado."),
      (cause) => fail(cause),
    );
  };

  return (
    <section className="settings-page">
      <h1>Navegador</h1>
      <p className="lead">
        Cada perfil tem os próprios cookies, logins e armazenamento: uma conta de trabalho e outra pessoal no mesmo site, sem uma ver a outra.
      </p>

      <h2 className="sub">Perfis</h2>
      <div className="card">
        {profiles.map((profile) => (
          <div className="setting-row" key={profile.id}>
            {renaming?.id === profile.id ? (
              <form
                className="inline-form profile-rename"
                onSubmit={(event) => {
                  event.preventDefault();
                  void rename();
                }}
              >
                <input autoFocus value={renaming.nome} maxLength={40} onChange={(event) => setRenaming({ id: profile.id, nome: event.target.value })} />
                <button type="submit" className="btn primary">
                  Salvar
                </button>
                <button type="button" className="btn" onClick={() => setRenaming(null)}>
                  Cancelar
                </button>
              </form>
            ) : (
              <span className="setting-label">
                {profile.nome}
                <span className="small">
                  {profile.identificador ? `${props.openTabs(profile.id)} aba(s) aberta(s)` : "o cofre de sempre do navegador da MÊTIS"}
                  {props.defaultProfile === profile.id ? " · abas novas abrem nele" : ""}
                </span>
              </span>
            )}
            {renaming?.id !== profile.id && (
              <div className="row-buttons">
                {props.defaultProfile !== profile.id && (
                  <button type="button" className="btn" onClick={() => props.onDefaultProfile(profile.id)}>
                    Usar nas abas novas
                  </button>
                )}
                {profile.identificador && (
                  <>
                    <button type="button" className="btn" onClick={() => setRenaming({ id: profile.id, nome: profile.nome })}>
                      Renomear
                    </button>
                    <button type="button" className="icon-btn" title="Apagar o perfil e os dados dele" aria-label={`Apagar o perfil ${profile.nome}`} onClick={() => void remove(profile)}>
                      <Icon d={ICON.trash} size={13} />
                    </button>
                  </>
                )}
              </div>
            )}
          </div>
        ))}
        <form
          className="setting-row inline-form"
          onSubmit={(event) => {
            event.preventDefault();
            void create();
          }}
        >
          <input value={name} maxLength={40} onChange={(event) => setName(event.target.value)} placeholder="Nome do perfil novo (ex.: Seller Pro)" />
          <button type="submit" className="btn primary" disabled={!client || !name.trim()}>
            Criar perfil
          </button>
        </form>
      </div>

      <h2 className="sub">Importar cookies do Chrome</h2>
      <div className="card">
        <div className="setting-row">
          <span className="setting-label">
            Entrar nos sites como no Chrome
            <span className="small">
              Lê os cookies de um perfil do Chrome (ou Brave, Edge, Arc) e grava num perfil da MÊTIS. O macOS pede licença para a MÊTIS ler a chave
              do Chrome no Keychain; os cookies não saem do Mac.
            </span>
          </span>
          {sources === null && (
            <button type="button" className="btn" disabled={!client} onClick={() => void loadSources()}>
              Procurar navegadores
            </button>
          )}
        </div>
        {sources !== null && sources.length === 0 && <p className="small doc-empty">Nenhum Chrome, Brave, Edge ou Arc com cookies neste Mac.</p>}
        {sources !== null && sources.length > 0 && (
          <div className="cookie-import">
            <label>
              <span className="small">De</span>
              <Select value={source} onChange={(choice) => setSource(choice)}>
                {sources.map((item) => (
                  <option key={item.id} value={item.id}>
                    {item.navegador} · {item.perfil}
                  </option>
                ))}
              </Select>
            </label>
            <label>
              <span className="small">Para o perfil</span>
              <Select value={target} onChange={(choice) => setTarget(choice)}>
                {profiles.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.nome}
                  </option>
                ))}
              </Select>
            </label>
            <label className="grow">
              <span className="small">Só destes sites (opcional)</span>
              <input value={domains} onChange={(event) => setDomains(event.target.value)} placeholder="ex.: github.com, google.com" />
            </label>
            <button type="button" className="btn primary" disabled={busy || !source} onClick={() => void importCookies()}>
              {busy ? "Importando…" : "Importar"}
            </button>
          </div>
        )}
      </div>

      <h2 className="sub">Links e histórico</h2>
      <div className="card">
        <div className="setting-row">
          <span className="setting-label">
            ⌘ + clique num link do terminal abre
            <span className="small">Com ⇧ junto, abre no outro.</span>
          </span>
          <div className="segmented" role="radiogroup" aria-label="Onde abrem os links do terminal">
            {(
              [
                ["metis", "Na MÊTIS"],
                ["mac", "No navegador do Mac"],
              ] as [LinkTarget, string][]
            ).map(([value, label]) => (
              <button key={value} type="button" role="radio" aria-checked={props.linkTarget === value} onClick={() => props.onLinkTarget(value)}>
                {label}
              </button>
            ))}
          </div>
        </div>
        <div className="setting-row">
          <span className="setting-label">
            Histórico do navegador
            <span className="small">As páginas abertas (menos as abas anônimas) aparecem no ⌘K ao digitar.</span>
          </span>
          <button type="button" className="btn danger" disabled={!client} onClick={() => void clearHistory()}>
            Apagar o histórico
          </button>
        </div>
      </div>
      {problem && <div className="error-box">{problem}</div>}
      {done && <p className="small settings-done">{done}</p>}
    </section>
  );
}
