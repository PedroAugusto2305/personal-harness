import { Children, Fragment, isValidElement, useState, type CSSProperties, type ReactElement, type ReactNode } from "react";
import { Button, Header, ListBox, ListBoxItem, ListBoxSection, Popover, Select as AriaSelect, SelectValue } from "react-aria-components";

interface Option {
  key: string;
  value: string;
  text: string;
  label: ReactNode;
  disabled: boolean;
  style?: CSSProperties;
}

interface Group {
  key: string;
  label: string;
  options: Option[];
}

interface Props {
  value: string | number | null | undefined;
  onChange: (value: string) => void;
  /** As opções como no <select>: <option value>…</option>, inclusive dentro de <optgroup label>. */
  children: ReactNode;
  className?: string;
  style?: CSSProperties;
  disabled?: boolean;
  title?: string;
  id?: string;
  "aria-label"?: string;
  /** Texto quando o valor não está entre as opções. */
  placeholder?: string;
  /** Classe extra da lista aberta. */
  popoverClassName?: string;
  /** data-* vão para o botão (o visual de alguns depende deles, como o modo do conector). */
  [data: `data-${string}`]: string | undefined;
}

/** O texto de um nó (para a busca por letra e para o leitor de tela). */
function textOf(node: ReactNode): string {
  if (node == null || typeof node === "boolean") return "";
  if (typeof node === "string" || typeof node === "number") return String(node);
  if (Array.isArray(node)) return node.map(textOf).join("");
  if (isValidElement<{ children?: ReactNode }>(node)) return textOf(node.props.children);
  return "";
}

// A chave da React Aria não pode ser vazia; o valor "" (o "nenhum" de muitos selects) é comum.
const keyOf = (value: string) => `v:${value}`;

type OptionProps = { value?: string | number; children?: ReactNode; disabled?: boolean; style?: CSSProperties };

function toOption(el: ReactElement<OptionProps>): Option {
  const text = textOf(el.props.children);
  const value = el.props.value != null ? String(el.props.value) : text;
  return { key: keyOf(value), value, text, label: el.props.children, disabled: !!el.props.disabled, style: el.props.style };
}

/** Lê os <option> e <optgroup> do jeito que o <select> leria, com listas e fragmentos. */
function parse(children: ReactNode): (Option | Group)[] {
  const out: (Option | Group)[] = [];
  const walk = (nodes: ReactNode) => {
    Children.forEach(nodes, (child) => {
      if (!isValidElement(child)) return;
      if (child.type === Fragment) return walk((child.props as { children?: ReactNode }).children);
      if (child.type === "option") return void out.push(toOption(child as ReactElement<OptionProps>));
      if (child.type === "optgroup") {
        const props = child.props as { label?: string; children?: ReactNode };
        const options: Option[] = [];
        Children.forEach(props.children, (opt) => {
          if (isValidElement(opt) && opt.type === "option") options.push(toOption(opt as ReactElement<OptionProps>));
          else if (isValidElement(opt) && opt.type === Fragment)
            Children.forEach((opt.props as { children?: ReactNode }).children, (inner) => {
              if (isValidElement(inner) && inner.type === "option") options.push(toOption(inner as ReactElement<OptionProps>));
            });
        });
        out.push({ key: `g:${props.label ?? out.length}`, label: props.label ?? "", options });
      }
    });
  };
  walk(children);
  return out;
}

const isGroup = (item: Option | Group): item is Group => "options" in item;

function Item({ option }: { option: Option }) {
  return (
    <ListBoxItem id={option.key} textValue={option.text} isDisabled={option.disabled} className="ui-option" style={option.style}>
      {option.label}
    </ListBoxItem>
  );
}

/**
 * Seleção da base da MÊTIS (v1.9.0), sobre o Select da React Aria, no lugar do <select> nativo
 * (o menu do macOS não segue o tema). Mesmo jeito de escrever: as opções são <option> e
 * <optgroup>; o onChange recebe o valor. Teclado: setas, Enter, Esc e letra para pular.
 *
 * Fica o <select> nativo onde a lista abriria sobre o navegador embutido (a página dele é uma
 * janela do macOS por cima da tela e cobriria a lista).
 *
 * Desempenho: o Select da React Aria custa caro para montar (coleção, <select> escondido,
 * portal). Até o primeiro uso, a tela mostra um botão leve no mesmo visual; no primeiro clique ou
 * tecla (Enter, espaço, setas), ele vira o Select de verdade, já aberto. Uma tela com muitas
 * seleções (os cartões do kanban) abre tão rápido quanto com o <select> nativo.
 */
export function Select(props: Props) {
  const [active, setActive] = useState(false);
  const [open, setOpen] = useState(false);
  if (!active) {
    return (
      <LightSelect
        {...props}
        onActivate={() => {
          setActive(true);
          setOpen(true);
        }}
      />
    );
  }
  return <FullSelect {...props} open={open} onOpenChange={setOpen} />;
}

const Chevron = () => (
  <svg className="ui-select-chevron" width="10" height="10" viewBox="0 0 10 10" aria-hidden="true">
    <path d="M2.5 3.75 5 6.25l2.5-2.5" fill="none" stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" strokeLinejoin="round" />
  </svg>
);

/** O valor mostrado e as opções, do jeito do <select>. */
function useOptions({ value, children, placeholder }: Props) {
  const items = parse(children);
  const all = items.flatMap((item) => (isGroup(item) ? item.options : [item]));
  // Como no <select>: valor fora das opções mostra a primeira (e escolhê-la não muda nada),
  // a não ser que haja um placeholder para mostrar.
  const match = value == null ? undefined : all.find((option) => option.value === String(value));
  const current = match ?? (placeholder == null ? all.find((option) => !option.disabled) : undefined);
  return { items, all, current };
}

const dataOf = (rest: object) => Object.fromEntries(Object.entries(rest).filter(([key]) => key.startsWith("data-")));

const OPEN_KEYS = new Set(["Enter", " ", "ArrowDown", "ArrowUp"]);

function LightSelect(props: Props & { onActivate: () => void }) {
  const { className, style, disabled, title, id, placeholder, onActivate, ...rest } = props;
  const { current } = useOptions(props);
  return (
    <button
      type="button"
      {...dataOf(rest)}
      id={id}
      className={`ui-select${className ? ` ${className}` : ""}`}
      style={style}
      data-tip={title}
      disabled={disabled}
      aria-label={rest["aria-label"] ?? title}
      aria-haspopup="listbox"
      aria-expanded={false}
      onPointerDown={(event) => {
        if (event.button !== 0 || event.ctrlKey) return;
        event.preventDefault();
        onActivate();
      }}
      onKeyDown={(event) => {
        if (!OPEN_KEYS.has(event.key)) return;
        event.preventDefault();
        onActivate();
      }}
      // Clique sem ponteiro: o <label> em volta, o leitor de tela.
      onClick={onActivate}
    >
      <span className="ui-select-value" data-placeholder={current ? undefined : true}>
        {current ? current.label : placeholder}
      </span>
      <Chevron />
    </button>
  );
}

function FullSelect(props: Props & { open: boolean; onOpenChange: (open: boolean) => void }) {
  const { onChange, className, style, disabled, title, id, placeholder, popoverClassName, open, onOpenChange, ...rest } = props;
  const { items, all, current } = useOptions(props);
  return (
    <AriaSelect
      id={id}
      aria-label={rest["aria-label"] ?? title}
      selectedKey={current ? current.key : null}
      onSelectionChange={(key) => {
        const picked = all.find((option) => option.key === key);
        if (picked && picked.value !== current?.value) onChange(picked.value);
      }}
      isOpen={open}
      onOpenChange={onOpenChange}
      isDisabled={disabled}
      placeholder={placeholder ?? ""}
      className="ui-select-root"
    >
      <Button {...dataOf(rest)} autoFocus className={`ui-select${className ? ` ${className}` : ""}`} style={style} data-tip={title}>
        <SelectValue className="ui-select-value" />
        <Chevron />
      </Button>
      <Popover className={`ui-popover ui-select-popover${popoverClassName ? ` ${popoverClassName}` : ""}`} offset={4}>
        <ListBox className="ui-listbox">
          {items.map((item) =>
            isGroup(item) ? (
              <ListBoxSection key={item.key} id={item.key} className="ui-listbox-section">
                <Header className="ui-listbox-header">{item.label}</Header>
                {item.options.map((option) => (
                  <Item key={option.key} option={option} />
                ))}
              </ListBoxSection>
            ) : (
              <Item key={item.key} option={item} />
            ),
          )}
        </ListBox>
      </Popover>
    </AriaSelect>
  );
}
