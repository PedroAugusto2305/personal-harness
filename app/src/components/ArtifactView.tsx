import { useEffect, useRef, useState, type CSSProperties } from "react";
import { ICON, Icon } from "../icons";
import { browser, openExternal, type OpenOptions } from "../lib/browser";
import { copyText } from "../lib/contextMenu";
import {
  artifactTitle,
  classifyArtifact,
  parseArtifactUrl,
  PROBE,
  PROBLEM_TEXT,
  readProbe,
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
  onFocus: () => void;
  onClose: () => void;
  /** Abre o mesmo endereço numa aba do navegador da MÊTIS. */
  onOpenInBrowser: (url: string) => void;
  onToast: (message: string) => void;
  /** Ajustes → Navegador, para importar os cookies do Chrome (o login do claude.ai vem junto). */
  onImportLogin: () => void;
}

const native = browser.available();
/** Sem resposta clara da página neste prazo, mostra a página como está (ou o erro, se não veio nada). */
const DEADLINE_MS = 25000;
/** Depois deste tempo carregando, o aviso oferece abrir no navegador do Mac. */
const SLOW_MS = 8000;

/**
 * Visualizador de artefatos (v1.15.0). O visualizador do Claude Code é a página do artefato no
 * claude.ai, com o título, o Share, as versões e o conteúdo isolado numa origem própria; aqui
 * ela roda igual, numa página nativa com rótulo "artifact-…" que não tem o script do navegador
 * da MÊTIS nem acesso ao app. O React desenha a barra e as telas de carregando e de erro: a página
 * nativa só some quando a leitura diz qual é o problema.
 */
export function ArtifactView(props: Props) {
  const { label, info } = props;
  const area = useRef<HTMLDivElement>(null);
  const artifact = parseArtifactUrl(props.url);
  const [state, setState] = useState<ArtifactState>(() => (typeof navigator !== "undefined" && navigator.onLine === false ? { kind: "offline" } : { kind: "loading" }));
  /** Mostrar a página mesmo com o problema (entrar na conta, ou conferir o que ela diz). */
  const [reveal, setReveal] = useState(false);
  const [created, setCreated] = useState(false);
  const [started, setStarted] = useState(() => Date.now());
  const [now, setNow] = useState(() => Date.now());

  const live = useRef(props);
  live.current = props;

  const waiting = state.kind === "loading" || state.kind === "offline";
  // A página aparece enquanto carrega (escondida, o WebKit não monta o React do claude.ai: precedente
  // do Brain) e só some quando o problema fica claro, para a explicação aparecer no lugar dela.
  const cover = !(state.kind === "ready" || state.kind === "loading" || reveal);

  useNativePage(
    {
      label,
      shown: props.shown,
      cover,
      url: () => live.current.info?.url && live.current.info.url !== "about:blank" ? live.current.info.url : live.current.url,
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
    if (state.kind === "ready" && native) void browser.go(label, "reload").catch((cause) => props.onToast(String(cause)));
    else retry();
  };

  const title = artifactTitle(info?.title);
  const problem: ArtifactProblem | null = state.kind === "loading" || state.kind === "ready" ? null : state.kind;
  const slow = state.kind === "loading" && now - started > SLOW_MS;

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
      <header className="artifact-bar">
        <span className="artifact-glyph" aria-hidden>
          <Icon d={ICON.squaresFour} size={16} />
        </span>
        <div className="artifact-head">
          <span className="artifact-title" title={title}>
            {title}
          </span>
          <span className="artifact-sub mono" title={props.url}>
            {waiting ? "abrindo…" : problem ? PROBLEM_TEXT[problem].title.toLowerCase() : "artefato"} · claude.ai
            {artifact ? ` · ${artifact.id.slice(0, 8)}` : ""}
          </span>
        </div>
        <div className="artifact-actions">
          <button type="button" className="icon-btn" title="Recarregar (⌘R)" aria-label="Recarregar o artefato" onClick={reload}>
            <Icon d={ICON.refresh} size={15} />
          </button>
          <button
            type="button"
            className="icon-btn"
            title="Copiar o link"
            aria-label="Copiar o link do artefato"
            onClick={() => {
              void copyText(props.url).then(() => props.onToast("Link do artefato copiado."));
            }}
          >
            <Icon d={ICON.link} size={15} />
          </button>
          <button type="button" className="icon-btn" title="Abrir numa aba do navegador da MÊTIS" aria-label="Abrir no navegador da MÊTIS" onClick={() => props.onOpenInBrowser(props.url)}>
            <Icon d={ICON.globe} size={15} />
          </button>
          <button type="button" className="icon-btn" title="Abrir no navegador do Mac" aria-label="Abrir no navegador do Mac" onClick={() => void openExternal(props.url)}>
            <Icon d={ICON.external} size={15} strokeWidth={1.9} />
          </button>
          <span className="artifact-sep" aria-hidden />
          <button type="button" className="icon-btn" title="Fechar" aria-label="Fechar o artefato" onClick={props.onClose}>
            <Icon d={ICON.close} size={14} strokeWidth={2} />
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
        {!native && <iframe className="frame" src={props.url} title={title} sandbox="allow-scripts allow-same-origin allow-popups allow-forms" />}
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
