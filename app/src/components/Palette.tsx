import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { fold } from "../lib/format";
import { ICON, Icon } from "../icons";
import { Modal } from "../ui/Modal";
import "./palette.css";

export interface PaletteItem {
  id: string;
  label: string;
  group: string;
  hint?: string;
  glyph?: ReactNode;
  run: () => void;
}

/** v1.9.0: o ícone de cada item que não traz o seu, pelo grupo (o protótipo tem ícone em todos). */
const GROUP_ICON: Record<string, string> = {
  Abas: ICON.squaresFour,
  Abrir: ICON.terminal,
  Agentes: ICON.agents,
  Worktrees: ICON.branch,
  Navegador: ICON.globe,
  "Histórico do navegador": ICON.history,
  Tela: ICON.panel,
  Divisão: ICON.split,
  "Comandos salvos": ICON.code,
  Contas: ICON.user,
  Aparência: ICON.palette,
  Hoje: ICON.home,
  Estudo: ICON.study,
  Conectores: ICON.plug,
  Kanban: ICON.kanban,
  Automações: ICON.flow,
  Brain: ICON.brain,
  Ajustes: ICON.gear,
};
const iconOf = (group: string) => GROUP_ICON[group] ?? (group.startsWith("Arquivos") ? ICON.file : ICON.chevron);

/** A dica que começa por um atalho (⌘1, ⌥Espaço…) vira a tecla à parte e o resto do texto. */
function splitHint(hint: string | undefined): { keys: string; text: string } {
  const value = (hint ?? "").trim();
  const match = /^([⌘⌥⌃⇧][^\s·]*)\s*[·]?\s*(.*)$/.exec(value);
  return match ? { keys: match[1], text: match[2] } : { keys: "", text: value };
}

/** Salto rápido (⌘K): pula para um terminal ou roda uma ação, só com o teclado. */
export function Palette({
  items,
  onClose,
  placeholder,
  extra,
}: {
  items: PaletteItem[];
  onClose: () => void;
  placeholder?: string;
  /** v0.9.8: itens que dependem do texto (endereço digitado, histórico do navegador), na frente. */
  extra?: (query: string) => Promise<PaletteItem[]>;
}) {
  const [query, setQuery] = useState("");
  const [index, setIndex] = useState(0);
  const [found, setFound] = useState<PaletteItem[]>([]);
  const input = useRef<HTMLInputElement>(null);
  const list = useRef<HTMLUListElement>(null);
  // O App passa uma função nova a cada render (e ele renderiza várias vezes por segundo com
  // agentes trabalhando): a busca só recomeça quando o texto muda, com a função mais recente.
  const extraRef = useRef(extra);
  extraRef.current = extra;
  const hasExtra = !!extra;

  useEffect(() => {
    if (!hasExtra) return;
    let stale = false;
    const timer = window.setTimeout(() => {
      const run = extraRef.current;
      if (!run) return;
      void run(query)
        .then((list) => !stale && setFound(list))
        .catch(() => !stale && setFound([]));
    }, 120);
    return () => {
      stale = true;
      window.clearTimeout(timer);
    };
  }, [hasExtra, query]);

  const shown = useMemo(() => {
    const words = fold(query).split(/\s+/).filter(Boolean);
    const matching = items.filter((item) => {
      const haystack = fold(`${item.label} ${item.group} ${item.hint ?? ""}`);
      return words.every((word) => haystack.includes(word));
    });
    return [...found, ...matching].slice(0, 200);
  }, [items, query, found]);

  useEffect(() => input.current?.focus(), []);
  useEffect(() => setIndex(0), [query]);
  useEffect(() => {
    list.current?.querySelector(`[data-index="${index}"]`)?.scrollIntoView({ block: "nearest" });
  }, [index]);

  const choose = (item: PaletteItem | undefined) => {
    if (!item) return;
    onClose();
    item.run();
  };

  let lastGroup = "";
  return (
    <Modal label="Salto rápido" className="palette cmdk" placement="top" onClose={onClose}>
      <div className="cmdk-head">
        <Icon d={ICON.search} size={20} />
        <input
          ref={input}
          className="cmdk-input"
          value={query}
          placeholder={placeholder ?? "Pular para um terminal ou fazer algo…"}
          spellCheck={false}
          aria-label="Buscar ou comandar"
          onChange={(event) => setQuery(event.target.value)}
          onKeyDown={(event) => {
            if (event.key === "ArrowDown") {
              event.preventDefault();
              setIndex((i) => Math.min(shown.length - 1, i + 1));
            } else if (event.key === "ArrowUp") {
              event.preventDefault();
              setIndex((i) => Math.max(0, i - 1));
            } else if (event.key === "Enter") {
              event.preventDefault();
              choose(shown[index]);
            } else if (event.key === "Escape") {
              event.preventDefault();
              onClose();
            }
          }}
        />
        <kbd className="cmdk-kbd mono">esc</kbd>
      </div>
      <ul ref={list} className="cmdk-list" role="listbox" aria-label="Resultados">
        {shown.length === 0 && <li className="palette-empty">Nada com “{query}”.</li>}
        {shown.map((item, i) => {
          const header = item.group !== lastGroup ? item.group : null;
          lastGroup = item.group;
          const hint = splitHint(item.hint);
          return (
            <li key={item.id} role="presentation">
              {header && <div className="cmdk-group mono">{header}</div>}
              <button
                type="button"
                role="option"
                className="cmdk-item"
                data-index={i}
                aria-selected={i === index}
                onMouseEnter={() => setIndex(i)}
                onClick={() => choose(item)}
              >
                <span className="cmdk-glyph">{item.glyph ?? <Icon d={iconOf(item.group)} size={16} />}</span>
                <span className="cmdk-label">{item.label}</span>
                {hint.text && <span className="cmdk-hint">{hint.text}</span>}
                {hint.keys && <kbd className="cmdk-kbd mono">{hint.keys}</kbd>}
                {i === index && !hint.keys && (
                  <kbd className="cmdk-kbd mono" aria-hidden="true">
                    ⏎
                  </kbd>
                )}
              </button>
            </li>
          );
        })}
      </ul>
      <div className="cmdk-foot mono" aria-hidden="true">
        <span>↑↓ navega</span>
        <span>⏎ abre</span>
        <span>esc fecha</span>
        <span className="grow" />
        <span>{shown.length === 200 ? "200+ resultados" : `${shown.length} ${shown.length === 1 ? "resultado" : "resultados"}`}</span>
      </div>
    </Modal>
  );
}
