import { useEffect, useRef } from "react";
import { browser, type OpenOptions, type Rect } from "../lib/browser";

/** Fechamentos em andamento: reabrir a mesma aba com outro perfil espera o fechamento terminar. */
const closing = new Map<string, Promise<void>>();
/**
 * Quem cuida de cada página agora. Quando o React desmonta e monta de novo (StrictMode no
 * desenvolvimento, troca de código a quente), o laço velho pode terminar de abrir a página depois
 * que o novo já assumiu: aí ele não fecha a página, que agora é do novo.
 */
const owners = new Map<string, object>();

export interface NativePageInput {
  /** Rótulo da página nativa ("browser-…" no navegador, "artifact-…" no visualizador de artefatos). */
  label: string;
  /** Deve aparecer agora (na tela e sem nada da interface por cima). */
  shown: boolean;
  /** A área está na tela, mas a interface mostra outra coisa nela (o visualizador de artefatos
   *  carregando ou com erro): a página nasce, escondida, e só aparece quando isto cai. */
  cover?: boolean;
  /** Mesmo escondida, a página precisa existir (o agente está usando). */
  keepAlive?: boolean;
  /** Endereço com que a página nasce (ou renasce, depois de sumir). */
  url: () => string;
  /** Onde a página fica e com que zoom; null quando a área ainda não tem tamanho. */
  geometry: () => { rect: Rect; zoom: number } | null;
  options: () => OpenOptions;
  onCreated?: () => void;
  onError: (message: string) => void;
}

/**
 * Laço que mantém uma página nativa (WebKit) sobre a área que o React reserva para ela.
 *
 * A página nativa é desenhada por cima da interface e não sabe do layout do React. Um laço
 * por quadro cria a página quando a aba aparece, mostra ou esconde e a põe sobre a área.
 * Uma chamada nativa por vez: nada de reposicionar uma página que ainda está nascendo.
 * A posição só conta como aplicada depois que a chamada deu certo, e é reaplicada a cada
 * segundo e quando a janela volta ao foco ou muda de tamanho, para a página nunca ficar
 * presa num lugar velho (ela chegou a cobrir a janela inteira).
 *
 * Vem do BrowserView (v0.9.3 a v1.14); desde a v1.15.0 o visualizador de artefatos usa o mesmo.
 * `deps` refaz a página (trocar de perfil fecha uma e abre outra, no cofre certo).
 */
export function useNativePage(input: NativePageInput, deps: unknown[]): void {
  const live = useRef(input);
  live.current = input;
  const { label } = input;

  useEffect(() => {
    if (!browser.available()) return;
    let alive = true;
    let frame = 0;
    const me = {};
    owners.set(label, me);
    const s = { created: false, opening: false, busy: false, visible: true, applied: "", stale: true, warned: "", zoom: 1, last: null as Rect | null };
    const fail = (cause: unknown) => {
      const message = cause instanceof Error ? cause.message : String(cause);
      if (message.includes("não existe")) {
        // A página sumiu (recarga do código, por exemplo): nasce de novo no próximo quadro.
        s.created = false;
        s.applied = "";
        return;
      }
      if (s.warned !== message) {
        s.warned = message;
        live.current.onError(message);
      }
    };
    const call = (run: () => Promise<void>, done: () => void, failed?: () => void) => {
      s.busy = true;
      run()
        .then(() => alive && done())
        .catch((cause) => {
          failed?.();
          if (alive) fail(cause);
        })
        .finally(() => {
          s.busy = false;
        });
    };
    const tick = () => {
      if (!alive) return;
      frame = requestAnimationFrame(tick);
      if (s.opening || s.busy) return;
      const onScreen = live.current.shown;
      const want = onScreen && !live.current.cover;
      if (!s.created) {
        // Escondida, a página só nasce se o agente precisa dela (no último lugar, ou num
        // tamanho de tela comum, e logo some). Coberta, nasce com 1 ponto no canto da área
        // (para não piscar por cima do que a interface mostra) e some no quadro seguinte.
        let g = onScreen ? live.current.geometry() : live.current.keepAlive ? { rect: s.last ?? { x: 0, y: 0, width: 1200, height: 800 }, zoom: 1 } : null;
        if (!g) return;
        if (onScreen && !want) g = { ...g, rect: { ...g.rect, width: 1, height: 1 } };
        s.opening = true;
        (closing.get(label) ?? Promise.resolve())
          .then(() => browser.open(label, live.current.url(), g.rect, live.current.options()))
          .then(() => {
            if (!alive) {
              if (!owners.has(label)) void browser.close(label).catch(() => undefined);
              return;
            }
            s.created = true;
            s.visible = true;
            s.stale = true;
            s.warned = "";
            // A página nova nasce com zoom 1; sem isto, a que renasce depois de sumir ficava em
            // 100% num retângulo feito para o zoom do aparelho emulado.
            s.zoom = 1;
            live.current.onCreated?.();
          })
          .catch((cause) => alive && fail(cause))
          .finally(() => {
            s.opening = false;
          });
        return;
      }
      if (s.visible !== want) {
        call(
          () => browser.visible(label, want),
          () => {
            s.visible = want;
            s.stale = true;
          },
        );
        return;
      }
      if (!want) return;
      const g = live.current.geometry();
      if (!g) return;
      const r = g.rect;
      s.last = r;
      if (g.zoom !== s.zoom) {
        call(
          () => browser.pageZoom(label, g.zoom),
          () => {
            s.zoom = g.zoom;
          },
        );
        return;
      }
      const key = `${r.x},${r.y},${r.width},${r.height}`;
      if (key === s.applied && !s.stale) return;
      s.stale = false;
      call(
        () => browser.bounds(label, r),
        () => {
          s.applied = key;
        },
        () => {
          s.applied = "";
        },
      );
    };
    const nudge = () => {
      s.stale = true;
    };
    window.addEventListener("resize", nudge);
    window.addEventListener("focus", nudge);
    document.addEventListener("visibilitychange", nudge);
    const timer = window.setInterval(nudge, 1000);
    tick();
    return () => {
      alive = false;
      if (owners.get(label) === me) owners.delete(label);
      cancelAnimationFrame(frame);
      window.clearInterval(timer);
      window.removeEventListener("resize", nudge);
      window.removeEventListener("focus", nudge);
      document.removeEventListener("visibilitychange", nudge);
      // Fechar a aba fecha a página nativa (se ainda estiver nascendo, o open fecha ao terminar).
      if (s.created) {
        const done = browser.close(label).catch(() => undefined);
        closing.set(label, done);
        void done.then(() => closing.get(label) === done && closing.delete(label));
      }
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [label, ...deps]);
}

/** Retângulo de um elemento em pontos da janela (null enquanto ele não tem tamanho). */
export function rectOf(el: HTMLElement | null): Rect | null {
  if (!el) return null;
  const r = el.getBoundingClientRect();
  if (r.width < 2 || r.height < 2) return null;
  return { x: Math.round(r.left), y: Math.round(r.top), width: Math.round(r.width), height: Math.round(r.height) };
}
