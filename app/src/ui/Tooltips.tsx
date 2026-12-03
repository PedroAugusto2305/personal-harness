import { useEffect, useLayoutEffect, useRef, useState } from "react";

/** Tempo parado em cima até a dica aparecer, e a janela em que a próxima já vem na hora. */
const DELAY = 450;
const WARM = 600;
const GAP = 6;

interface Tip {
  text: string;
  x: number;
  y: number;
  below: boolean;
}

/** Quem está com a dica (o title saiu dele enquanto o ponteiro está em cima). */
interface Held {
  el: HTMLElement;
  text: string;
  /** O aria-label posto só enquanto a dica aparece (botão só de ícone, sem nome). */
  ariaAdded: boolean;
  /** A dica veio do title (volta para ele ao sair); senão, do data-tip, que fica. */
  fromTitle: boolean;
  observer: MutationObserver;
}

function anchorOf(target: EventTarget | null): HTMLElement | null {
  if (!(target instanceof Element)) return null;
  const el = target.closest<HTMLElement>("[title], [data-tip]");
  if (!el || !(el instanceof HTMLElement)) return null;
  // Perto do navegador embutido a página dele (uma janela do macOS) cobriria a dica: fica a nativa.
  if (el.closest("[data-native-title]")) return null;
  // Campo de texto: a dica atrapalharia a digitação e o title costuma ser o valor inteiro.
  if (el.matches("input, textarea, [contenteditable='true']")) return null;
  return el;
}

/**
 * Dicas da base da MÊTIS (v1.9.0). Montada uma vez no App, troca a dica nativa do `title` (que
 * no WebKit demora mais de um segundo, sai no visual do sistema e ignora o tema) por uma no tema,
 * em todas as telas, sem mexer em cada botão: quem tem `title` ganha a dica.
 *
 * Enquanto o ponteiro está em cima, o `title` sai do elemento (senão a nativa aparece junto) e
 * volta ao sair; se o React trocar o texto nesse meio-tempo, a dica acompanha. Fecha ao clicar,
 * rolar, teclar e ao trocar de janela. Fora: campos de texto e o que está dentro de
 * [data-native-title] (a barra do navegador embutido). Quem não aceita title (o botão da React
 * Aria) usa data-tip, que funciona igual.
 */
export function TooltipHost() {
  const [tip, setTip] = useState<Tip | null>(null);
  const held = useRef<Held | null>(null);
  const timer = useRef<number | null>(null);
  const lastHide = useRef(0);
  const box = useRef<HTMLDivElement>(null);
  /** Devolve a dica à nativa até o ponteiro sair (a nossa cairia sob a página do navegador). */
  const toNative = useRef<() => void>(() => {});
  const nativeUntilLeave = useRef<HTMLElement | null>(null);

  useEffect(() => {
    const clearTimer = () => {
      if (timer.current != null) window.clearTimeout(timer.current);
      timer.current = null;
    };

    const release = () => {
      clearTimer();
      const h = held.current;
      held.current = null;
      if (h) {
        h.observer.disconnect();
        // Se o React pôs outro title enquanto isso, fica o dele.
        if (h.fromTitle) {
          if (!h.el.hasAttribute("title")) h.el.setAttribute("title", h.text);
          h.el.removeAttribute("data-tip");
        }
        if (h.ariaAdded) h.el.removeAttribute("aria-label");
      }
      setTip((current) => {
        if (current) lastHide.current = performance.now();
        return null;
      });
    };

    const place = (el: HTMLElement, text: string) => {
      const r = el.getBoundingClientRect();
      if (!r.width && !r.height) return;
      // Embaixo por padrão; em cima quando não cabe (barra de status, barra da conversa).
      const below = r.bottom + 40 < window.innerHeight;
      setTip({ text, x: r.left + r.width / 2, y: below ? r.bottom + GAP : r.top - GAP, below });
    };

    const hold = (el: HTMLElement) => {
      const fromTitle = el.hasAttribute("title");
      const text = el.getAttribute("title") ?? el.dataset.tip ?? "";
      if (!text.trim()) return;
      if (fromTitle) {
        el.removeAttribute("title");
        el.dataset.tip = text;
      }
      const named = el.hasAttribute("aria-label") || el.hasAttribute("aria-labelledby") || !!el.textContent?.trim();
      if (!named) el.setAttribute("aria-label", text);
      const observer = new MutationObserver(() => {
        // O React trocou o title com o ponteiro em cima: a dica passa a mostrar o novo.
        const fresh = el.getAttribute("title");
        if (fresh == null || !held.current || held.current.el !== el) return;
        el.removeAttribute("title");
        el.dataset.tip = fresh;
        held.current.text = fresh;
        if (!fresh.trim()) return setTip(null);
        setTip((current) => (current ? { ...current, text: fresh } : current));
      });
      observer.observe(el, { attributes: true, attributeFilter: ["title"] });
      held.current = { el, text, ariaAdded: !named, fromTitle, observer };
      clearTimer();
      const warm = performance.now() - lastHide.current < WARM;
      timer.current = window.setTimeout(() => {
        timer.current = null;
        if (held.current?.el === el && el.isConnected) place(el, held.current.text);
      }, warm ? 0 : DELAY);
    };

    toNative.current = () => {
      const h = held.current;
      if (!h) return;
      nativeUntilLeave.current = h.el;
      release();
    };

    const onOver = (event: PointerEvent) => {
      if (event.pointerType === "touch") return;
      const el = anchorOf(event.target);
      if (el && el === nativeUntilLeave.current) return;
      if (held.current?.el === el) return;
      if (held.current) release();
      if (el) hold(el);
    };
    const onOut = (event: PointerEvent) => {
      const native = nativeUntilLeave.current;
      if (native && !(event.relatedTarget instanceof Node && native.contains(event.relatedTarget))) nativeUntilLeave.current = null;
      const h = held.current;
      if (!h) return;
      const to = event.relatedTarget;
      if (to instanceof Node && h.el.contains(to)) return;
      release();
    };
    const close = () => {
      if (held.current) release();
    };
    // O elemento sumiu da tela (a lista mudou) com o ponteiro parado em cima.
    const watchdog = window.setInterval(() => {
      if (held.current && !held.current.el.isConnected) release();
    }, 500);

    document.addEventListener("pointerover", onOver, true);
    document.addEventListener("pointerout", onOut, true);
    document.addEventListener("pointerdown", close, true);
    document.addEventListener("keydown", close, true);
    document.addEventListener("wheel", close, { capture: true, passive: true });
    window.addEventListener("blur", close);
    return () => {
      release();
      window.clearInterval(watchdog);
      document.removeEventListener("pointerover", onOver, true);
      document.removeEventListener("pointerout", onOut, true);
      document.removeEventListener("pointerdown", close, true);
      document.removeEventListener("keydown", close, true);
      document.removeEventListener("wheel", close, true);
      window.removeEventListener("blur", close);
    };
  }, []);

  // Depois de medir a dica, mantém ela inteira dentro da janela (antes de pintar).
  useLayoutEffect(() => {
    const el = box.current;
    if (!tip || !el) return;
    el.style.left = `${tip.x}px`;
    const r = el.getBoundingClientRect();
    const margin = 8;
    if (r.left < margin) el.style.left = `${tip.x + margin - r.left}px`;
    else if (r.right > window.innerWidth - margin) el.style.left = `${tip.x - (r.right - (window.innerWidth - margin))}px`;
    // A página do navegador embutido é uma janela do macOS por cima da tela: a dica que cair
    // sobre ela some. Tenta do outro lado; se ainda cair, fica a dica nativa.
    const areas = [...document.querySelectorAll<HTMLElement>(".web-area")].map((a) => a.getBoundingClientRect()).filter((a) => a.width && a.height);
    const hits = (t: DOMRect) => areas.some((a) => t.left < a.right && t.right > a.left && t.top < a.bottom && t.bottom > a.top);
    if (!areas.length || !hits(el.getBoundingClientRect())) return;
    const anchor = held.current?.el.getBoundingClientRect();
    if (anchor) {
      el.classList.toggle("below", !tip.below);
      el.classList.toggle("above", tip.below);
      el.style.top = `${tip.below ? anchor.top - GAP : anchor.bottom + GAP}px`;
      if (!hits(el.getBoundingClientRect())) return;
    }
    toNative.current();
  }, [tip]);

  if (!tip) return null;
  return (
    <div
      ref={box}
      className={`ui-tooltip ${tip.below ? "below" : "above"}`}
      role="tooltip"
      style={{ left: tip.x, top: tip.y }}
    >
      {tip.text}
    </div>
  );
}
