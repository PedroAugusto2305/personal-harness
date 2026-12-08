import { useEffect, useRef, useState, type CSSProperties, type MouseEvent as ReactMouseEvent } from "react";
import { ICON, Icon } from "../icons";
import { browser, openExternal, type OpenOptions } from "../lib/browser";
import { copyText, openMenuAt, type MenuEntry } from "../lib/contextMenu";
import {
  artifactTitle,
  classifyArtifact,
  PROBE,
  PROBLEM_TEXT,
  pressScript,
  readProbe,
  readSync,
  shareSummary,
  syncScript,
  type ArtifactButton,
  type ArtifactProblem,
  type ArtifactState,
} from "../lib/artifacts";
import type { WebInfo } from "./BrowserView";
import { rectOf, useNativePage } from "./useNativePage";
import "./artifact.css";

interface Props {
  label: string;
  /** Link do artefato (claude.ai/…/artifact/<id>). */
  url: string;
  info: WebInfo | undefined;
  /** Cofre do perfil Padrão do navegador (o login do claude.ai fica nele). */
  store: string | null;
  shown: boolean;
  slot: "tile" | "hidden";
  box?: CSSProperties;
  focused: boolean;
  /** O artefato ocupa a tela toda da worktree (sem painel ao lado). */
  expanded: boolean;
  onFocus: () => void;
  onClose: () => void;
  /** Ampliar (painel único) ou voltar para o lado da conversa. */
  onExpand: () => void;
  /** Abre o mesmo endereço numa aba do navegador da MÊTIS. */
  onOpenInBrowser: (url: string) => void;
  onToast: (message: string) => void;
  /** Título lido da página (o aviso de título trocado se perde quando a interface recarrega). */
  onTitle: (title: string) => void;
  /** Ajustes → Navegador, para importar os cookies do Chrome (o login do claude.ai vem junto). */
  onImportLogin: () => void;
}

const native = browser.available();
/** Sem resposta clara da página neste prazo, mostra a página como está (ou o erro, se não veio nada). */
const DEADLINE_MS = 25000;
/** Depois deste tempo carregando, o aviso oferece abrir no navegador do Mac. */
const SLOW_MS = 8000;
/** Com o artefato aberto, a barra relê a página neste intervalo (compartilhamento e modo de comentar). */
const SYNC_MS = 2500;

/**
 * Visualizador de artefatos (v1.15.0), no jeito do painel do Claude para Mac: uma barra fina da
 * MÊTIS (ícone, título, ⋯; comentários, Compartilhar, ampliar e fechar) e, embaixo, só o
 * artefato. A página é a do claude.ai, numa página nativa "artifact-…" sem o script do navegador
 * da MÊTIS nem acesso ao app; o artifact.js esconde a barra do claude.ai e os botões daqui
 * apertam os dele, então os menus e o Compartilhar são os do Claude. O React desenha também as
 * telas de carregando e de erro: a página nativa só some quando a leitura diz qual é o problema
 * (ou enquanto um menu da MÊTIS está aberto, porque ela fica por cima de tudo).
 */
export function ArtifactView(props: Props) {
  const { label, info } = props;
  const area = useRef<HTMLDivElement>(null);
  const [state, setState] = useState<ArtifactState>(() => (typeof navigator !== "undefined" && navigator.onLine === false ? { kind: "offline" } : { kind: "loading" }));
  /** Mostrar a página mesmo com o problema (entrar na conta, ou conferir o que ela diz). */
  const [reveal, setReveal] = useState(false);
  const [created, setCreated] = useState(false);
  const [started, setStarted] = useState(() => Date.now());
  const [now, setNow] = useState(() => Date.now());
  /** Menu da MÊTIS aberto: a página nativa sai da frente dele. */
  const [menuOpen, setMenuOpen] = useState(false);
  /** A barra do claude.ai à mostra (desligado = só o artefato, o normal). */
  const [claudeBar, setClaudeBar] = useState(false);
  const [share, setShare] = useState("");
  const [commenting, setCommenting] = useState<boolean | null>(null);

  const live = useRef(props);
  live.current = props;

  const waiting = state.kind === "loading" || state.kind === "offline";
  const ready = state.kind === "ready";
  // A página aparece enquanto carrega (escondida, o WebKit não monta o React do claude.ai: precedente
  // do Brain) e só some quando o problema fica claro, para a explicação aparecer no lugar dela.
  const hidden = !(ready || state.kind === "loading" || reveal);
  const cover = menuOpen || hidden;

  useNativePage(
    {
      label,
      shown: props.shown,
      cover,
      url: () => (live.current.info?.url && live.current.info.url !== "about:blank" ? live.current.info.url : live.current.url),
      geometry: () => {
        const rect = rectOf(area.current);
        return rect ? { rect, zoom: 1 } : null;
      },
      options: (): OpenOptions => ({ profile: live.current.store }),
      onCreated: () => setCreated(true),
      onError: (message) => live.current.onToast(message),
    },
    [props.store],
  );

  // Lê a página até saber se o artefato abriu ou qual é o problema. Continua lendo no login
  // (com a página à mostra, você entra e o artefato abre sozinho em seguida).
  const probing = native && created && props.shown && (state.kind === "loading" || state.kind === "login");
  useEffect(() => {
    if (!probing) return;
    let alive = true;
    const read = async () => {
      const raw = await browser.eval(label, PROBE).catch(() => null);
      if (!alive) return;
      const probe = readProbe(raw);
      if (probe?.title && probe.title !== live.current.info?.title) live.current.onTitle(probe.title);
      const found = probe ? classifyArtifact(probe) : null;
      if (found && found.kind !== state.kind) {
        setState(found);
        if (found.kind === "ready") setReveal(false);
        return;
      }
      if (found || state.kind !== "loading" || Date.now() - started < DEADLINE_MS) return;
      // No prazo e sem resposta clara: com algo na página, ela aparece como está; sem nada, o erro.
      if (probe && probe.nodes > 0 && probe.href !== "about:blank") setState({ kind: "ready" });
      else setState({ kind: live.current.info?.loading ? "timeout" : "blank" });
    };
    void read();
    const timer = window.setInterval(() => void read(), 800);
    return () => {
      alive = false;
      window.clearInterval(timer);
    };
  }, [probing, label, state.kind, started]);

  // Com o artefato aberto: mantém o modo só o artefato (ou a barra do claude.ai, se pediu) e lê
  // com quem está compartilhado e se o modo de comentar está ligado.
  const sync = useRef<() => void>(() => undefined);
  const syncing = native && created && props.shown && (ready || reveal);
  useEffect(() => {
    if (!syncing) return;
    let alive = true;
    const read = async () => {
      const raw = await browser.eval(label, syncScript(!claudeBar)).catch(() => null);
      if (!alive) return;
      const found = readSync(raw);
      if (!found) return;
      setShare(found.share);
      setCommenting(found.commenting);
      if (found.title && found.title !== live.current.info?.title) live.current.onTitle(found.title);
    };
    sync.current = () => void read();
    void read();
    const timer = window.setInterval(() => void read(), SYNC_MS);
    return () => {
      alive = false;
      sync.current = () => undefined;
      window.clearInterval(timer);
    };
  }, [syncing, label, claudeBar]);

  // Sem conexão: espera a volta e abre sozinho.
  useEffect(() => {
    const online = () => {
      if (state.kind === "offline" || state.kind === "timeout") retryRef.current();
    };
    const offline = () => {
      if (state.kind === "loading") setState({ kind: "offline" });
    };
    window.addEventListener("online", online);
    window.addEventListener("offline", offline);
    return () => {
      window.removeEventListener("online", online);
      window.removeEventListener("offline", offline);
    };
  }, [state.kind]);

  // Voltou para a aba depois de pedir login (importou os cookies do Chrome em Ajustes, por
  // exemplo): tenta de novo sozinho.
  const wasShown = useRef(props.shown);
  useEffect(() => {
    const back = props.shown && !wasShown.current;
    wasShown.current = props.shown;
    if (back && state.kind === "login" && !reveal) retryRef.current();
  }, [props.shown, state.kind, reveal]);

  // Relógio do "está demorando".
  useEffect(() => {
    if (state.kind !== "loading") return;
    const timer = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(timer);
  }, [state.kind]);

  const retry = () => {
    setReveal(false);
    setStarted(Date.now());
    setNow(Date.now());
    if (typeof navigator !== "undefined" && navigator.onLine === false) {
      setState({ kind: "offline" });
      return;
    }
    setState({ kind: "loading" });
    if (native && created) void browser.navigate(label, props.url).catch((cause) => props.onToast(String(cause)));
  };

  const retryRef = useRef(retry);
  retryRef.current = retry;

  const reload = () => {
    if (ready && native) void browser.go(label, "reload").catch((cause) => props.onToast(String(cause)));
    else retry();
  };

  const title = artifactTitle(info?.title);
  const problem: ArtifactProblem | null = state.kind === "loading" || state.kind === "ready" ? null : state.kind;
  const slow = native && state.kind === "loading" && now - started > SLOW_MS;
  /** Os botões do claude.ai só valem com a página dele à mostra. */
  const pageUp = native && created && (ready || reveal) && !hidden;

  /** Aperta o botão do claude.ai; o menu ou o painel dele abre dentro da página, logo abaixo da barra. */
  const press = (button: ArtifactButton) => {
    if (!pageUp) return;
    void browser
      .eval(label, pressScript(button))
      .then((raw) => {
        if (!/true/.test(String(raw))) {
          props.onToast("O claude.ai não mostrou esse botão nesta página. Abra pelo ⋯ ou no navegador do Mac.");
          return;
        }
        // O foco vai para a página: Esc fecha o menu e as setas andam nele.
        void browser.go(label, "focus").catch(() => undefined);
        window.setTimeout(() => sync.current(), 400);
      })
      .catch((cause) => props.onToast(String(cause)));
  };

  const metisMenu = (): MenuEntry[] => [
    { label: "Recarregar", hint: "⌘R", run: reload },
    {
      label: "Copiar o link",
      run: () => void copyText(props.url).then(() => props.onToast("Link do artefato copiado.")),
    },
    "-",
    { label: "Abrir no navegador da MÊTIS", run: () => props.onOpenInBrowser(props.url) },
    { label: "Abrir no navegador do Mac", run: () => void openExternal(props.url) },
    "-",
    pageUp || claudeBar ? { label: claudeBar ? "Esconder a barra do claude.ai" : "Mostrar a barra do claude.ai", run: () => setClaudeBar((v) => !v) } : null,
    { label: props.expanded ? "Voltar para o lado" : "Ampliar", run: props.onExpand },
    { label: "Fechar o artefato", danger: true, run: props.onClose },
  ];

  const openMetisMenu = (x: number, y: number) => {
    setMenuOpen(true);
    openMenuAt(x, y, metisMenu(), () => setMenuOpen(false));
  };

  const menuFromButton = (event: ReactMouseEvent<HTMLElement>) => {
    const rect = event.currentTarget.getBoundingClientRect();
    openMetisMenu(rect.left, rect.bottom + 4);
  };

  const status = !native ? "fora do app" : waiting ? (state.kind === "offline" ? "sem conexão" : "abrindo…") : problem ? PROBLEM_TEXT[problem].title : "";
  const shared = shareSummary(share);

  return (
    <section
      className="pane artifact-pane"
      data-slot={props.slot}
      style={props.slot === "tile" ? props.box : undefined}
      data-focused={props.focused ? "true" : undefined}
      hidden={props.slot === "hidden"}
      onMouseDown={props.onFocus}
      aria-label={`Artefato: ${title}`}
    >
      <header
        className="artifact-bar"
        onContextMenu={(event) => {
          event.preventDefault();
          openMetisMenu(event.clientX, event.clientY);
        }}
      >
        <span className="artifact-glyph" aria-hidden>
          <Icon d={ICON.squaresFour} size={15} />
        </span>
        <button
          type="button"
          className="artifact-title"
          title={`${title}: recarregar, copiar o link, abrir fora`}
          aria-label={`${title}: mais opções da MÊTIS`}
          aria-haspopup="menu"
          onClick={menuFromButton}
        >
          <span className="artifact-title-text">{title}</span>
          <Icon d={ICON.chevron} size={11} strokeWidth={2.2} />
        </button>
        <button
          type="button"
          className="icon-btn artifact-more"
          title={pageUp ? "Opções do artefato (claude.ai)" : "Opções"}
          aria-label="Opções do artefato"
          aria-haspopup="menu"
          onClick={(event) => (pageUp ? press("opcoes") : menuFromButton(event))}
        >
          <Icon d={ICON.more} size={16} />
        </button>
        {status && <span className="artifact-status small">{status}</span>}
        <span className="artifact-gap" />
        <div className="artifact-actions">
          <div className="artifact-comments" data-on={commenting || undefined} data-off={!pageUp || undefined}>
            <button
              type="button"
              className="icon-btn"
              disabled={!pageUp}
              aria-pressed={!!commenting}
              title={commenting ? "Concluir comentários" : "Comentar: clique no artefato para deixar um comentário"}
              aria-label={commenting ? "Concluir comentários" : "Comentar"}
              onClick={() => press("comentar")}
            >
              <Icon d={ICON.chat} size={15} />
            </button>
            <button type="button" className="icon-btn artifact-caret" disabled={!pageUp} title="Mais opções de comentário" aria-label="Mais opções de comentário" aria-haspopup="menu" onClick={() => press("comentarios")}>
              <Icon d={ICON.chevron} size={11} strokeWidth={2.2} />
            </button>
          </div>
          <button
            type="button"
            className="btn artifact-share"
            disabled={!pageUp}
            title={shared ? `Compartilhar · ${shared}` : "Compartilhar"}
            aria-label={share || "Compartilhar"}
            onClick={() => press("compartilhar")}
          >
            Compartilhar
          </button>
          <button
            type="button"
            className="icon-btn"
            title={props.expanded ? "Voltar para o lado da conversa" : "Ampliar"}
            aria-label={props.expanded ? "Voltar para o lado da conversa" : "Ampliar o artefato"}
            onClick={props.onExpand}
          >
            <Icon d={props.expanded ? ICON.arrowsIn : ICON.arrowsOut} size={15} />
          </button>
          <button type="button" className="icon-btn artifact-close" title="Fechar o artefato" aria-label="Fechar o artefato" onClick={props.onClose}>
            <Icon d={ICON.sidebar} size={15} />
          </button>
        </div>
      </header>
      {slow && (
        <div className="artifact-banner small" role="status">
          <span>Está demorando mais que o normal. Ele continua carregando aqui.</span>
          <button type="button" className="link-btn" onClick={() => void openExternal(props.url)}>
            Abrir no navegador do Mac
          </button>
        </div>
      )}
      {reveal && problem && (
        <div className="artifact-banner small">
          <span>{problem === "login" ? "Entre na conta do Claude aqui embaixo; o artefato abre em seguida." : PROBLEM_TEXT[problem].title}</span>
          <button type="button" className="link-btn" onClick={retry}>
            Tentar de novo
          </button>
        </div>
      )}
      <div className="artifact-area" ref={area}>
        {/* Fora do app (a tela da MÊTIS aberta no navegador, em localhost) não há página nativa, e o
            claude.ai não deixa o artefato aparecer dentro de outro site (frame-ancestors só claude.ai,
            conferido em 2026-12-08): em vez de um quadro quebrado, a explicação e o artefato numa aba. */}
        {!native && (
          <div className="artifact-state">
            <span className="artifact-state-icon" aria-hidden>
              <Icon d={ICON.squaresFour} size={22} />
            </span>
            <strong>{title === "Artefato" ? "Prévia no navegador" : title}</strong>
            <p className="small">
              O claude.ai só deixa o conteúdo do artefato aparecer dentro do próprio claude.ai, então fora do app da MÊTIS ele não
              aparece aqui. No app, o artefato ocupa este painel.
            </p>
            <div className="artifact-state-actions">
              <button type="button" className="btn primary" onClick={() => void openExternal(props.url)}>
                Abrir o artefato numa aba
              </button>
            </div>
            <span className="artifact-url mono small" title={props.url}>
              {props.url.replace(/^https?:\/\//, "")}
            </span>
          </div>
        )}
        {/* Antes de a página nascer (e sem conexão, quando ela fica coberta) aparece o carregando;
            depois, a página nativa fica por cima dele e mostra o carregando do próprio claude.ai. */}
        {native && waiting && (
          <div className="artifact-state" role="status" aria-live="polite">
            <span className="artifact-spinner" aria-hidden />
            <strong>{state.kind === "offline" ? PROBLEM_TEXT.offline.title : "Abrindo o artefato…"}</strong>
            <p className="small">{state.kind === "offline" ? PROBLEM_TEXT.offline.body : "O artefato vem do claude.ai e roda isolado, sem acesso à MÊTIS."}</p>
            {state.kind === "offline" && (
              <div className="artifact-state-actions">
                <button type="button" className="btn" onClick={retry}>
                  Tentar de novo
                </button>
                <button type="button" className="btn" onClick={() => void openExternal(props.url)}>
                  Abrir no navegador do Mac
                </button>
              </div>
            )}
          </div>
        )}
        {native && cover && problem && problem !== "offline" && (
          <div className="artifact-state" role="alert">
            <span className="artifact-state-icon" data-kind={problem} aria-hidden>
              <Icon d={problem === "login" ? ICON.user : problem === "forbidden" ? ICON.shield : ICON.warning} size={22} />
            </span>
            <strong>{PROBLEM_TEXT[problem].title}</strong>
            <p className="small">{PROBLEM_TEXT[problem].body}</p>
            <div className="artifact-state-actions">
              {problem === "login" ? (
                <>
                  <button type="button" className="btn primary" onClick={() => setReveal(true)}>
                    Entrar aqui
                  </button>
                  <button type="button" className="btn" onClick={props.onImportLogin}>
                    Trazer o login do Chrome
                  </button>
                </>
              ) : (
                <button type="button" className="btn primary" onClick={retry}>
                  Tentar de novo
                </button>
              )}
              <button type="button" className="btn" onClick={() => void openExternal(props.url)}>
                Abrir no navegador do Mac
              </button>
              {problem !== "login" && (
                <button type="button" className="link-btn" onClick={() => setReveal(true)}>
                  Ver a página mesmo assim
                </button>
              )}
            </div>
            <span className="artifact-url mono small" title={props.url}>
              {props.url.replace(/^https?:\/\//, "")}
            </span>
          </div>
        )}
      </div>
    </section>
  );
}
