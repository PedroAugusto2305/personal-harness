import { useEffect, useState, type CSSProperties, type MouseEvent as ReactMouseEvent } from "react";
import { ICON, Icon } from "../icons";
import { openExternal } from "../lib/browser";
import { copyText, openMenuAt, type MenuEntry } from "../lib/contextMenu";
import type { CoreClient } from "../lib/core";
import { findStored, storedPlace, storedTitle, storedWhen, type StoredArtifact } from "../lib/artifacts";
import { refreshArtifacts, useArtifacts } from "../lib/useArtifacts";
import "./artifact.css";

/** Pedido de recarregar vindo do ⌘R (App): o detalhe é a chave da aba. */
export const ARTIFACT_RELOAD = "metis:artefato-recarregar";

/**
 * O artefato em si (v1.15.0): a cópia que o núcleo guardou, num iframe dentro da tela da MÊTIS.
 *
 * Isolamento: a página vem do núcleo pela chave do artefato (sem o token) com o cabeçalho
 * `Content-Security-Policy: sandbox …` sem allow-same-origin, e o iframe repete o sandbox. A
 * página roda numa origem opaca: não lê a tela da MÊTIS, os cookies nem o núcleo.
 */
export function ArtifactFrame({ client, artifact, reload }: { client: CoreClient; artifact: StoredArtifact; reload: number }) {
  return (
    <iframe
      key={`${artifact.chave}:${artifact.versao}:${artifact.atualizado}:${reload}`}
      className="artifact-frame"
      src={client.artifactPageUrl(artifact)}
      title={storedTitle(artifact)}
      sandbox="allow-scripts allow-forms allow-popups allow-modals allow-downloads"
      referrerPolicy="no-referrer"
    />
  );
}

/** Avisos em cima do artefato: cópia mais velha que a do claude.ai, ou arquivos que faltaram. */
export function ArtifactNotes({ artifact }: { artifact: StoredArtifact }) {
  if (!artifact.desatualizado && artifact.faltando.length === 0) return null;
  return (
    <div className="artifact-banner small" role="status">
      <span>
        {artifact.desatualizado
          ? "Esta cópia pode estar atrás da versão do claude.ai: uma edição do agente não casou com ela."
          : `Faltou ${artifact.faltando.length === 1 ? "um arquivo" : `${artifact.faltando.length} arquivos`} que o agente publicou do disco (${artifact.faltando.join(", ")}).`}
      </span>
      {artifact.url && (
        <button type="button" className="link-btn" onClick={() => void openExternal(artifact.url)}>
          Ver no claude.ai
        </button>
      )}
    </div>
  );
}

/** Sem cópia deste artefato: diz por quê e o que dá para fazer. */
export function ArtifactMissing({ url, loaded }: { url: string; loaded: boolean }) {
  const [busy, setBusy] = useState(false);
  if (!loaded) {
    return (
      <div className="artifact-state" role="status" aria-live="polite">
        <span className="artifact-spinner" aria-hidden />
        <strong>Procurando o artefato…</strong>
      </div>
    );
  }
  return (
    <div className="artifact-state" role="alert">
      <span className="artifact-state-icon" aria-hidden>
        <Icon d={ICON.squaresFour} size={22} />
      </span>
      <strong>A MÊTIS ainda não tem este artefato</strong>
      <p className="small">
        A MÊTIS guarda uma cópia de cada artefato que um agente publica (ou lê inteiro) por aqui. Este foi feito fora disso, no claude.ai ou
        antes desta versão, então por enquanto só dá para vê-lo no claude.ai. Se um agente publicá-lo ou lê-lo de novo, ele aparece aqui.
      </p>
      <div className="artifact-state-actions">
        <button type="button" className="btn primary" onClick={() => void openExternal(url)}>
          Abrir no claude.ai
        </button>
        <button type="button" className="btn" disabled={busy} onClick={() => (setBusy(true), void refreshArtifacts().finally(() => setBusy(false)))}>
          {busy ? "Procurando…" : "Procurar de novo"}
        </button>
      </div>
      <span className="artifact-url mono small" title={url}>
        {url.replace(/^https?:\/\//, "")}
      </span>
    </div>
  );
}

interface Props {
  /** Chave da aba (o ⌘R chega por ela). */
  tabKey: string;
  /** Link do artefato (claude.ai/…/artifact/<id>). */
  url: string;
  client: CoreClient;
  slot: "tile" | "hidden";
  box?: CSSProperties;
  focused: boolean;
  /** O artefato ocupa a tela toda da worktree (sem painel ao lado). */
  expanded: boolean;
  onFocus: () => void;
  onClose: () => void;
  /** Ampliar (painel único) ou voltar para o lado da conversa. */
  onExpand: () => void;
  onToast: (message: string) => void;
  /** O título da cópia vira o nome da aba. */
  onTitle: (title: string) => void;
}

/**
 * Painel do artefato (v1.15.0): uma aba ao lado da conversa, com uma barra fina (título, quando
 * foi publicado, recarregar, abrir no claude.ai, ampliar, fechar) e, embaixo, o artefato rodando
 * dentro da própria MÊTIS. Nada de claude.ai nem de navegador: o conteúdo é a cópia local.
 */
export function ArtifactView(props: Props) {
  const { items, loaded } = useArtifacts(props.client);
  const artifact = findStored(items, props.url);
  const [reload, setReload] = useState(0);
  const title = artifact ? storedTitle(artifact) : "Artefato";
  const { onTitle } = props;

  useEffect(() => {
    if (artifact) onTitle(storedTitle(artifact));
  }, [artifact?.titulo]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    const handler = (event: Event) => {
      if ((event as CustomEvent<string>).detail === props.tabKey) setReload((n) => n + 1);
    };
    window.addEventListener(ARTIFACT_RELOAD, handler);
    return () => window.removeEventListener(ARTIFACT_RELOAD, handler);
  }, [props.tabKey]);

  const link = artifact?.url || props.url;
  const menu = (): MenuEntry[] => [
    { label: "Recarregar", hint: "⌘R", run: () => setReload((n) => n + 1) },
    { label: "Abrir no claude.ai", run: () => void openExternal(link) },
    { label: "Copiar o link", run: () => void copyText(link).then(() => props.onToast("Link do artefato copiado.")) },
    "-",
    { label: props.expanded ? "Voltar para o lado" : "Ampliar", run: props.onExpand },
    { label: "Fechar o artefato", danger: true, run: props.onClose },
  ];
  const menuFromButton = (event: ReactMouseEvent<HTMLElement>) => {
    const rect = event.currentTarget.getBoundingClientRect();
    openMenuAt(rect.left, rect.bottom + 4, menu());
  };

  const when = artifact ? storedWhen(artifact.atualizado) : "";
  const place = artifact ? storedPlace(artifact) : "";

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
          openMenuAt(event.clientX, event.clientY, menu());
        }}
      >
        <span className="artifact-glyph" aria-hidden>
          <Icon d={ICON.squaresFour} size={15} />
        </span>
        <button type="button" className="artifact-title" title={`${title}: mais opções`} aria-haspopup="menu" onClick={menuFromButton}>
          <span className="artifact-title-text">{title}</span>
          <Icon d={ICON.chevron} size={11} strokeWidth={2.2} />
        </button>
        {(when || place) && <span className="artifact-status small">{[place, when].filter(Boolean).join(" · ")}</span>}
        <span className="artifact-gap" />
        <div className="artifact-actions">
          <button type="button" className="icon-btn" title="Recarregar (⌘R)" aria-label="Recarregar o artefato" disabled={!artifact} onClick={() => setReload((n) => n + 1)}>
            <Icon d={ICON.refresh} size={15} />
          </button>
          <button type="button" className="btn artifact-share" title={link} onClick={() => void openExternal(link)}>
            Abrir no claude.ai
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
      {artifact && <ArtifactNotes artifact={artifact} />}
      <div className="artifact-area">
        {artifact?.pronto ? <ArtifactFrame client={props.client} artifact={artifact} reload={reload} /> : <ArtifactMissing url={link} loaded={loaded} />}
      </div>
    </section>
  );
}
