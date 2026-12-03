import { lazy, Suspense, useEffect, useState, type ComponentType, type ReactNode } from "react";
import { markViewReady } from "../lib/perf";

type Loader<P> = () => Promise<ComponentType<P>>;

/** Avisa a régua (lib/perf.ts) quando a tela montou com o próprio código. */
function Ready({ tela }: { tela: string }) {
  useEffect(() => markViewReady(tela), [tela]);
  return null;
}

/**
 * Tela carregada sob demanda (v1.9.0). O código dela sai do pacote inicial (a janela abre mais
 * rápido) e é baixado na primeira vez que ela aparece, ou antes, no `preload()` que o App chama
 * quando fica ocioso depois de abrir. Já carregada, a tela monta direto, sem passar pelo
 * "carregando" (o React.lazy sozinho suspenderia uma vez mesmo com o código pronto).
 *
 * `tela`: o nome na régua de desempenho (a troca de tela só termina quando ela monta de verdade).
 */
export function lazyView<P extends object>(load: Loader<P>, options: { tela?: string; fallback?: ReactNode } = {}) {
  let loaded: ComponentType<P> | null = null;
  let pending: Promise<ComponentType<P>> | null = null;
  const preload = () =>
    (pending ??= load().then(
      (component) => (loaded = component),
      (cause) => {
        // Falhou (arquivo trocado no meio de uma atualização): a próxima tentativa baixa de novo.
        pending = null;
        throw cause;
      },
    ));
  const Lazy = lazy(async () => ({ default: await preload() }));
  const fallback = options.fallback === undefined ? <div className="ui-view-loading">Abrindo…</div> : options.fallback;

  function View(props: P) {
    // Fixo por montagem: trocar de Lazy para o componente no meio remontaria a tela.
    const [Component] = useState<ComponentType<P>>(() => loaded ?? Lazy);
    return (
      <Suspense fallback={fallback}>
        <Component {...props} />
        {options.tela && <Ready tela={options.tela} />}
      </Suspense>
    );
  }
  return Object.assign(View, { preload });
}

/** Baixa as telas uma a uma, sem disputar a abertura (chamado com a janela ociosa). */
export function preloadInIdle(loaders: (() => Promise<unknown>)[], startAfterMs = 1200) {
  let cancelled = false;
  const idle = (run: () => void) => {
    const w = window as Window & { requestIdleCallback?: (cb: () => void, opts?: { timeout: number }) => number };
    if (w.requestIdleCallback) w.requestIdleCallback(run, { timeout: 2000 });
    else window.setTimeout(run, 60);
  };
  const next = (i: number) => {
    if (cancelled || i >= loaders.length) return;
    idle(() => {
      if (cancelled) return;
      void loaders[i]()
        .catch(() => undefined)
        .finally(() => next(i + 1));
    });
  };
  const timer = window.setTimeout(() => next(0), startAfterMs);
  return () => {
    cancelled = true;
    window.clearTimeout(timer);
  };
}
