// A4 (tarefa 1ca2397d): a tela que cobre a janela enquanto a versão nova entra, com o passo atual e
// "O que há de novo". Durante a troca o núcleo sai do ar, então os passos vêm do arquivo do ajudante
// (`<dados>/aplicar.json`, pela casca). No passo "abrindo" a janela fecha sozinha e o ajudante abre a
// nova, que mostra o fim (as novidades) até o Pedro fechar. Se o núcleo novo não sobe, a troca volta
// e esta mesma janela se religa ao núcleo da versão anterior e mostra o aviso.
import { Fragment, useCallback, useEffect, useRef, useState } from "react";
import { appIdentity, quitForUpdate, reconnectCore, updateProgress, type CoreClient } from "../lib/core";
import { STEPS, blocks, coverMode, coverText, coverTitle, stepStates, triggerText, type Inline } from "../lib/aplicar";
import type { Aplicar, Novidade } from "../types";
import "./update.css";

function Parts({ parts }: { parts: Inline[] }) {
  return (
    <>
      {parts.map((part, index) =>
        part.codigo ? (
          <code key={index}>{part.texto}</code>
        ) : part.negrito ? (
          <b key={index}>{part.texto}</b>
        ) : (
          <Fragment key={index}>{part.texto}</Fragment>
        ),
      )}
    </>
  );
}

function Entry({ item, open }: { item: Novidade; open: boolean }) {
  const [shown, setShown] = useState(open);
  const list = blocks(item.texto);
  return (
    <section className="upd-entry">
      <button type="button" className="upd-entry-head" aria-expanded={shown} onClick={() => setShown((v) => !v)}>
        <span className="mono upd-entry-tag">{item.versao}</span>
        <span className="upd-entry-title">{item.titulo || "sem título"}</span>
        <span className="upd-entry-caret" aria-hidden="true">
          {shown ? "−" : "+"}
        </span>
      </button>
      {shown && (
        <div className="upd-entry-body">
          {list.map((block, index) =>
            block.tipo === "titulo" ? (
              <h4 key={index}>
                <Parts parts={block.partes} />
              </h4>
            ) : block.tipo === "item" ? (
              <p key={index} className="upd-item" data-nivel={block.nivel}>
                <Parts parts={block.partes} />
              </p>
            ) : (
              <p key={index}>
                <Parts parts={block.partes} />
              </p>
            ),
          )}
        </div>
      )}
    </section>
  );
}

export function UpdateCover({ client }: { client: CoreClient | null }) {
  const [state, setState] = useState<Aplicar | null>(null);
  const [error, setError] = useState<string | null>(null);
  /** Esta janela viu a troca andando: no fim ela fecha (abrindo) ou se religa (voltou). */
  const watching = useRef(false);
  const leaving = useRef(false);

  useEffect(() => {
    if (!client) return;
    void client
      .applyState()
      .then((value) => setState(value))
      .catch(() => undefined); // núcleo de antes da A4: nada a mostrar
  }, [client]);

  useEffect(() => {
    const onApply = (event: Event) => setState((event as CustomEvent<Aplicar>).detail);
    window.addEventListener("metis:aplicar", onApply);
    return () => window.removeEventListener("metis:aplicar", onApply);
  }, []);

  const mode = coverMode(state);

  // A troca andando: o passo vem do arquivo do ajudante (o núcleo cai no meio); fora do app, do núcleo.
  useEffect(() => {
    if (mode !== "passos") return;
    watching.current = true;
    let stop = false;
    const tick = async () => {
      let next = await updateProgress();
      if (!next && client) next = await client.applyState().catch(() => null);
      if (stop || !next) return;
      setState(next);
    };
    const timer = window.setInterval(() => void tick(), 500);
    return () => {
      stop = true;
      window.clearInterval(timer);
    };
  }, [mode, client]);

  // Abrindo: a janela fecha sozinha e o ajudante abre a nova. Voltou: esta janela se religa ao núcleo.
  useEffect(() => {
    if (!state || !watching.current || leaving.current) return;
    if (state.estado === "aplicando" && state.passo === "abrindo") {
      leaving.current = true;
      // Só a janela que o ajudante espera fecha (a do app que está sendo trocado).
      void appIdentity().then((me) => {
        if (state.janela && me && me.pid !== state.janela) return;
        window.setTimeout(() => void quitForUpdate().catch((cause) => setError(String(cause))), 600);
      });
    } else if (state.estado === "voltou" || state.estado === "parou") {
      leaving.current = true;
      void reconnectCore()
        .then((ok) => ok && window.location.reload())
        .catch((cause) => setError(`Não consegui me religar ao núcleo: ${cause instanceof Error ? cause.message : String(cause)}`));
    }
  }, [state]);

  const close = useCallback(() => {
    setState((old) => (old ? { ...old, visto: true } : old));
    void client?.applySeen().catch(() => undefined);
  }, [client]);

  useEffect(() => {
    if (mode !== "fim") return;
    const onKey = (event: KeyboardEvent) => event.key === "Escape" && close();
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [mode, close]);

  if (!state || mode === "nada") return null;
  const states = stepStates(state.passo);
  const failed = state.estado === "voltou" || state.estado === "parou" || state.passo === "voltando";
  const news = state.novidades ?? [];
  return (
    <div className="upd-cover" role="dialog" aria-modal="true" aria-labelledby="upd-title" data-fim={mode === "fim" ? "true" : undefined}>
      <div className="upd-card" data-erro={failed ? "true" : undefined}>
        <div className="upd-brand">MÊTIS</div>
        <h1 id="upd-title">{coverTitle(state)}</h1>
        <p className="upd-text">{coverText(state)}</p>
        {mode === "passos" && state.passo !== "voltando" && (
          <ol className="upd-steps">
            {STEPS.map((step, index) => (
              <li key={step.id} data-estado={states[index]}>
                <span className="upd-dot" aria-hidden="true" />
                {step.label}
                {states[index] === "agora" && <span className="upd-now">agora</span>}
              </li>
            ))}
          </ol>
        )}
        {news.length > 0 && !failed && (
          <div className="upd-news">
            <h2>O que há de novo</h2>
            <div className="upd-news-list">
              {news.map((item, index) => (
                <Entry key={item.versao} item={item} open={index === 0 && news.length === 1} />
              ))}
            </div>
          </div>
        )}
        <div className="upd-foot">
          <span className="small">{triggerText(state.gatilho)}</span>
          {mode === "fim" && (
            <button type="button" className="btn primary" autoFocus onClick={close}>
              Continuar
            </button>
          )}
        </div>
        {error && <div className="error-box">{error}</div>}
      </div>
    </div>
  );
}
