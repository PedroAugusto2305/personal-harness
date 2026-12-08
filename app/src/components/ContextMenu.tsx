import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { fallbackMenu, onMenuRequest, placeMenu, type MenuAction, type MenuRequest } from "../lib/contextMenu";
import "./contextmenu.css";

/**
 * O menu de contexto da MÊTIS (v1.8.0), montado uma vez no App. Abre no ponto do clique e vira
 * para dentro perto das bordas; fecha no clique fora, no Esc, ao trocar de janela, ao rolar fora
 * dele e depois de escolher. Pelo teclado: ↑↓ andam (pulando as desabilitadas), Início e Fim,
 * ⏎ ou espaço escolhem, uma letra pula para a opção que começa com ela, Tab fecha.
 */
export function ContextMenuHost() {
  const [menu, setMenu] = useState<MenuRequest | null>(null);
  const [active, setActive] = useState(-1);
  const [pos, setPos] = useState<{ left: number; top: number } | null>(null);
  const box = useRef<HTMLDivElement>(null);

  useEffect(
    () =>
      onMenuRequest((request) => {
        setMenu(request);
        setActive(-1);
        setPos(null);
      }),
    [],
  );

  // O que nenhuma área pegou: campo de texto, texto selecionado ou nada (sem o menu do WebKit).
  useEffect(() => {
    window.addEventListener("contextmenu", fallbackMenu);
    return () => window.removeEventListener("contextmenu", fallbackMenu);
  }, []);

  // Quem abriu fica sabendo quando o menu fecha (ou quando outro toma o lugar dele).
  useEffect(() => {
    if (!menu?.onClose) return;
    const done = menu.onClose;
    return () => done();
  }, [menu]);

  // Mede depois de desenhar (escondido) e só então mostra, já no lugar certo.
  useLayoutEffect(() => {
    const el = box.current;
    if (!menu || !el) return;
    const { width, height } = el.getBoundingClientRect();
    setPos(placeMenu(menu.x, menu.y, width, height, window.innerWidth, window.innerHeight));
  }, [menu]);

  const live = useRef({ menu, active });
  live.current = { menu, active };

  // O menu não pega o foco: o campo onde se clicou continua com ele (e com a seleção), e um
  // campo que salva ao perder o foco (o apelido da worktree) não fecha antes de colar.
  const close = () => {
    setMenu(null);
    setPos(null);
  };

  const choose = (item: MenuAction | "-" | undefined) => {
    if (!item || item === "-" || item.disabled) return;
    close();
    try {
      const result = item.run();
      if (result instanceof Promise) result.catch(() => undefined);
    } catch {
      // a ação mostra o erro dela; o menu só fecha
    }
  };

  useEffect(() => {
    if (!menu) return;
    const enabled = () => menu.items.map((item, index) => (item !== "-" && !item.disabled ? index : -1)).filter((i) => i >= 0);
    const step = (dir: 1 | -1) => {
      const list = enabled();
      if (!list.length) return;
      const at = list.indexOf(live.current.active);
      setActive(at < 0 ? (dir === 1 ? list[0] : list[list.length - 1]) : list[(at + dir + list.length) % list.length]);
    };
    const onKey = (event: KeyboardEvent) => {
      const stop = () => {
        event.preventDefault();
        event.stopPropagation();
      };
      switch (event.key) {
        case "Escape":
          stop();
          close();
          return;
        case "ArrowDown":
          stop();
          step(1);
          return;
        case "ArrowUp":
          stop();
          step(-1);
          return;
        case "Home":
        case "End": {
          stop();
          const list = enabled();
          if (list.length) setActive(event.key === "Home" ? list[0] : list[list.length - 1]);
          return;
        }
        case "Enter":
        case " ":
          stop();
          choose(menu.items[live.current.active]);
          return;
        case "Tab":
          stop();
          close();
          return;
      }
      if (event.key.length === 1 && !event.metaKey && !event.ctrlKey && !event.altKey) {
        stop();
        const letter = event.key.toLocaleLowerCase("pt-BR");
        const list = enabled();
        const from = list.indexOf(live.current.active);
        const order = [...list.slice(from + 1), ...list.slice(0, from + 1)];
        const hit = order.find((i) => (menu.items[i] as MenuAction).label.toLocaleLowerCase("pt-BR").startsWith(letter));
        if (hit !== undefined) setActive(hit);
        return;
      }
      // Outro atalho (⌘C, ⌘K…): fecha o menu e deixa o atalho seguir.
      if (!["Shift", "Meta", "Control", "Alt", "CapsLock"].includes(event.key)) close();
    };
    const away = (event: Event) => {
      if (box.current && !box.current.contains(event.target as Node)) close();
    };
    const gone = () => close();
    window.addEventListener("keydown", onKey, true);
    window.addEventListener("mousedown", away, true);
    window.addEventListener("wheel", away, { capture: true, passive: true });
    window.addEventListener("resize", gone);
    window.addEventListener("blur", gone);
    return () => {
      window.removeEventListener("keydown", onKey, true);
      window.removeEventListener("mousedown", away, true);
      window.removeEventListener("wheel", away, true);
      window.removeEventListener("resize", gone);
      window.removeEventListener("blur", gone);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [menu]);

  if (!menu) return null;
  return createPortal(
    <div
      ref={box}
      className="ctx-menu"
      role="menu"
      aria-orientation="vertical"
      aria-activedescendant={active >= 0 ? `ctx-item-${active}` : undefined}
      data-ready={pos ? "true" : undefined}
      style={pos ? { left: pos.left, top: pos.top } : { left: 0, top: 0 }}
      onContextMenu={(event) => event.preventDefault()}
      // Clique no menu (na opção, na linha, na borda) não tira o foco do campo onde se clicou.
      onMouseDown={(event) => event.preventDefault()}
      onMouseLeave={() => setActive(-1)}
    >
      {menu.items.map((item, index) =>
        item === "-" ? (
          <div key={`sep-${index}`} className="ctx-sep" role="separator" />
        ) : (
          <div
            key={`${index}-${item.label}`}
            id={`ctx-item-${index}`}
            className="ctx-item"
            role="menuitem"
            aria-disabled={item.disabled ? "true" : undefined}
            data-active={index === active ? "true" : undefined}
            data-danger={item.danger ? "true" : undefined}
            onMouseEnter={() => setActive(item.disabled ? -1 : index)}
            onClick={() => choose(item)}
          >
            <span className="ctx-label">{item.label}</span>
            {item.hint && <span className="ctx-hint">{item.hint}</span>}
          </div>
        ),
      )}
    </div>,
    document.body,
  );
}
