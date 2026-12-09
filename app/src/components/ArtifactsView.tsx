import { useEffect, useMemo, useState } from "react";
import { ICON, Icon } from "../icons";
import { openExternal } from "../lib/browser";
import { copyText } from "../lib/contextMenu";
import type { CoreClient } from "../lib/core";
import { storedPlace, storedTitle, storedWhen, type StoredArtifact } from "../lib/artifacts";
import { refreshArtifacts, useArtifacts } from "../lib/useArtifacts";
import { ArtifactFrame, ArtifactNotes } from "./ArtifactView";
import "./artifact.css";

interface Props {
  client: CoreClient | null;
  /** Abre o artefato numa aba ao lado da conversa (o painel dos terminais). */
  onOpenBeside: (url: string) => void;
  onToast: (message: string) => void;
}

/**
 * Tela Artefatos (v1.15.0): todos os artefatos que os agentes publicaram, com o escolhido aberto
 * ao lado, rodando dentro da MÊTIS. É o /artifacts do Claude Code com o visualizador junto.
 */
export function ArtifactsView({ client, onOpenBeside, onToast }: Props) {
  const { items, loaded, error } = useArtifacts(client);
  const [query, setQuery] = useState("");
  const [chosen, setChosen] = useState<string | null>(null);
  const [reload, setReload] = useState(0);
  const [busy, setBusy] = useState(false);

  const shown = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return items;
    return items.filter((a) => `${storedTitle(a)} ${storedPlace(a)} ${a.url}`.toLowerCase().includes(q));
  }, [items, query]);
  const current: StoredArtifact | null = items.find((a) => a.id === chosen) ?? shown[0] ?? null;

  useEffect(() => {
    if (!chosen && shown[0]) setChosen(shown[0].id);
  }, [chosen, shown]);

  const search = () => {
    setBusy(true);
    void refreshArtifacts().finally(() => setBusy(false));
  };

  const forget = (artifact: StoredArtifact) => {
    if (!client) return;
    void client
      .forgetArtifact(artifact.id)
      .then(() => (setChosen(null), onToast("Cópia tirada da MÊTIS. O artefato continua no claude.ai."), refreshArtifacts()))
      .catch((cause) => onToast(String(cause)));
  };

  return (
    <div className="arts">
      <aside className="arts-list" aria-label="Artefatos">
        <header className="arts-head">
          <h1>Artefatos</h1>
          <button type="button" className="icon-btn" title="Procurar artefatos novos nas conversas" aria-label="Procurar artefatos novos" disabled={busy} onClick={search}>
            <Icon d={ICON.refresh} size={15} />
          </button>
        </header>
        <label className="arts-search">
          <Icon d={ICON.search} size={14} />
          <input value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Buscar por título ou projeto" aria-label="Buscar artefato" />
        </label>
        <div className="arts-items" role="listbox" aria-label="Artefatos publicados">
          {shown.map((a) => (
            <button
              key={a.id}
              type="button"
              role="option"
              aria-selected={current?.id === a.id}
              className="arts-item"
              onClick={() => setChosen(a.id)}
              onDoubleClick={() => a.url && onOpenBeside(a.url)}
            >
              <span className="arts-item-icon" aria-hidden>
                <Icon d={ICON.squaresFour} size={15} />
              </span>
              <span className="arts-item-text">
                <span className="arts-item-title">{storedTitle(a)}</span>
                <span className="arts-item-meta small">
                  {[storedPlace(a), storedWhen(a.atualizado)].filter(Boolean).join(" · ") || "Artefato"}
                  {(!a.pronto || a.desatualizado || a.faltando.length > 0) && <span className="arts-flag"> · incompleto</span>}
                </span>
              </span>
            </button>
          ))}
          {loaded && shown.length === 0 && (
            <p className="arts-empty small">
              {query ? "Nenhum artefato com esse nome." : "Nenhum artefato ainda. Quando um agente publicar um artefato do Claude por aqui, ele aparece nesta lista."}
            </p>
          )}
          {error && <p className="arts-empty small">Não deu para ler os artefatos: {error}</p>}
        </div>
      </aside>

      <section className="arts-view" aria-label={current ? `Artefato: ${storedTitle(current)}` : "Artefato"}>
        {current && client ? (
          <>
            <header className="artifact-bar">
              <span className="artifact-glyph" aria-hidden>
                <Icon d={ICON.squaresFour} size={15} />
              </span>
              <span className="artifact-title-text arts-title">{storedTitle(current)}</span>
              <span className="artifact-status small">{[storedPlace(current), storedWhen(current.atualizado)].filter(Boolean).join(" · ")}</span>
              <span className="artifact-gap" />
              <div className="artifact-actions">
                <button type="button" className="icon-btn" title="Recarregar" aria-label="Recarregar o artefato" onClick={() => setReload((n) => n + 1)}>
                  <Icon d={ICON.refresh} size={15} />
                </button>
                {current.url && (
                  <button type="button" className="icon-btn" title="Copiar o link" aria-label="Copiar o link do artefato" onClick={() => void copyText(current.url).then(() => onToast("Link do artefato copiado."))}>
                    <Icon d={ICON.link} size={15} />
                  </button>
                )}
                {current.url && (
                  <button type="button" className="icon-btn" title="Abrir ao lado da conversa" aria-label="Abrir ao lado da conversa" onClick={() => onOpenBeside(current.url)}>
                    <Icon d={ICON.split} size={15} />
                  </button>
                )}
                {current.url && (
                  <button type="button" className="btn artifact-share" onClick={() => void openExternal(current.url)}>
                    Abrir no claude.ai
                  </button>
                )}
                <button type="button" className="icon-btn" title="Tirar a cópia da MÊTIS (o artefato continua no claude.ai)" aria-label="Tirar a cópia da MÊTIS" onClick={() => forget(current)}>
                  <Icon d={ICON.trash} size={15} />
                </button>
              </div>
            </header>
            <ArtifactNotes artifact={current} />
            <div className="artifact-area">
              {current.pronto ? (
                <ArtifactFrame client={client} artifact={current} reload={reload} />
              ) : (
                <div className="artifact-state" role="alert">
                  <strong>A página deste artefato não chegou à MÊTIS</strong>
                  <p className="small">O agente publicou os arquivos do disco e eles já não estavam lá quando a MÊTIS leu. Ele continua no claude.ai.</p>
                </div>
              )}
            </div>
          </>
        ) : (
          <div className="artifact-area">
            <div className="artifact-state">
              {loaded ? (
                <>
                  <span className="artifact-state-icon" aria-hidden>
                    <Icon d={ICON.squaresFour} size={22} />
                  </span>
                  <strong>Os artefatos dos agentes aparecem aqui</strong>
                  <p className="small">
                    Quando um agente publica um artefato do Claude (uma página, um painel, um protótipo), a MÊTIS guarda uma cópia e mostra ele aqui
                    dentro, isolado do resto do app. Os links de artefato na conversa abrem ao lado dela.
                  </p>
                </>
              ) : (
                <>
                  <span className="artifact-spinner" aria-hidden />
                  <strong>Procurando os artefatos…</strong>
                </>
              )}
            </div>
          </div>
        )}
      </section>
    </div>
  );
}
