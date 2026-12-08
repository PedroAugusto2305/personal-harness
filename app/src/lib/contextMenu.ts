/**
 * Menu de contexto da MÊTIS (v1.8.0): o clique com o botão direito abre o menu da própria
 * MÊTIS no lugar do menu do WebKit (que trazia "Recarregar" e recarregava a janela inteira).
 *
 * Cada área monta as opções dela e chama `openContextMenu` no `onContextMenu`; o menu aparece
 * pelo `ContextMenuHost`, que fica montado uma vez no App. O que nenhuma área pegou cai no
 * menu geral do host: num campo de texto, Recortar, Copiar, Colar e Selecionar tudo; num
 * texto selecionado, Copiar; no resto, nada. Com ⌥ apertado, passa o menu do WebKit
 * (Inspecionar elemento, para quem depura a tela).
 *
 * Cada opção mostra o atalho que já faz a mesma coisa, quando há um (o menu não o escuta,
 * só ensina). Os atalhos remapeáveis vêm do App, que registra o mapa com `setMenuActions`.
 */
import type { MouseEvent as ReactMouseEvent } from "react";
import type { EditorView } from "@codemirror/view";
import { inTauri } from "./core";

export interface MenuAction {
  label: string;
  /** Atalho que faz o mesmo (⌘C); só rótulo. */
  hint?: string;
  disabled?: boolean;
  /** Apaga ou fecha algo: fica em vermelho. */
  danger?: boolean;
  run: () => unknown;
}

/** "-" é a linha que separa grupos; null, undefined, false e "" somem (opção que não vale aqui). */
export type MenuEntry = MenuAction | "-" | null | undefined | false | "";

export interface MenuRequest {
  x: number;
  y: number;
  items: (MenuAction | "-")[];
  /** Chamado quando o menu fecha (escolheu, clicou fora, Esc ou outro menu abriu). */
  onClose?: () => void;
}

type Listener = (request: MenuRequest | null) => void;
let listener: Listener | null = null;

/** O host (ContextMenu.tsx) recebe os pedidos de abrir. */
export function onMenuRequest(fn: Listener): () => void {
  listener = fn;
  return () => {
    if (listener === fn) listener = null;
  };
}

/** Tira as vazias e as linhas sobrando (no começo, no fim e repetidas). */
export function tidy(entries: MenuEntry[]): (MenuAction | "-")[] {
  const out: (MenuAction | "-")[] = [];
  for (const entry of entries) {
    if (!entry) continue;
    if (entry === "-") {
      if (out.length && out[out.length - 1] !== "-") out.push("-");
    } else out.push(entry);
  }
  while (out[out.length - 1] === "-") out.pop();
  return out;
}

type AnyMouse = MouseEvent | ReactMouseEvent;
const nativeOf = (event: AnyMouse): MouseEvent => ("nativeEvent" in event ? event.nativeEvent : event);

/**
 * Abre o menu no ponto do clique. A área de dentro ganha da de fora (a primeira que chama
 * leva o evento); num campo de texto quem responde é o menu geral de edição, e com ⌥ passa
 * o menu do WebKit.
 */
export function openContextMenu(event: AnyMouse, entries: MenuEntry[] | (() => MenuEntry[])): void {
  const native = nativeOf(event);
  if (native.defaultPrevented || native.altKey) return;
  if (textFieldOf(native.target)) return;
  event.preventDefault();
  const items = tidy(typeof entries === "function" ? entries() : entries);
  if (items.length) show(native.clientX, native.clientY, items);
}

function show(x: number, y: number, items: (MenuAction | "-")[], onClose?: () => void) {
  if (listener) listener({ x, y, items, onClose });
  else onClose?.();
}

/**
 * Abre o menu num ponto da janela, sem clique de botão direito (o ⋯ de uma barra). `onClose`
 * avisa quando ele fecha: o visualizador de artefatos esconde a página nativa enquanto o menu
 * está aberto, porque ela fica por cima de tudo da interface.
 */
export function openMenuAt(x: number, y: number, entries: MenuEntry[], onClose?: () => void): void {
  const items = tidy(entries);
  if (items.length) show(x, y, items, onClose);
  else onClose?.();
}

// --- atalhos do App ----------------------------------------------------------------------------

interface AppActions {
  run: (id: string) => boolean;
  hint: (id: string) => string;
}
let app: AppActions | null = null;

export function setMenuActions(actions: AppActions | null) {
  app = actions;
}

/** Rótulo do atalho de uma ação do App (segue o que o Pedro remapeou). */
export const actionHint = (id: string) => app?.hint(id) ?? "";

/** Roda uma ação do App como se fosse o atalho dela. */
export const runAction = (id: string) => app?.run(id) ?? false;

// --- área de transferência e edição ------------------------------------------------------------

export function copyText(text: string): Promise<void> {
  try {
    return navigator.clipboard.writeText(text).catch(() => undefined);
  } catch {
    return Promise.resolve();
  }
}

export type EditCommand = "cut" | "copy" | "paste" | "selectAll";

/**
 * Manda o comando de edição para o campo em foco, pelo mesmo caminho do ⌘X ⌘C ⌘V ⌘A no app
 * (src-tauri: app_edit). Fora do Tauri (dev no navegador), pelo execCommand; colar lê o texto
 * da área de transferência e entrega a `paste` quando dado, ou digita no campo.
 */
export async function nativeEdit(command: EditCommand, paste?: (text: string) => void): Promise<void> {
  if (inTauri()) {
    const { invoke } = await import("@tauri-apps/api/core");
    try {
      await invoke("app_edit", { action: command });
      return;
    } catch {
      // segue para o caminho do navegador
    }
  }
  if (command !== "paste") {
    document.execCommand(command);
    return;
  }
  const text = await navigator.clipboard.readText().catch(() => "");
  if (!text) return;
  if (paste) paste(text);
  else document.execCommand("insertText", false, text);
}

// --- campos de texto ---------------------------------------------------------------------------

const TEXT_INPUTS = new Set(["text", "search", "url", "email", "tel", "password", "number", ""]);

/** O campo de texto (input, textarea, CodeMirror ou editável) onde caiu o clique, se for um. */
export function textFieldOf(target: EventTarget | null): HTMLElement | null {
  if (!(target instanceof Element)) return null;
  if (target.closest(".xterm, .monaco-editor")) return null; // terminal e Monaco têm o menu deles
  const cm = target.closest<HTMLElement>(".cm-editor");
  if (cm) return cm;
  const field = target.closest<HTMLElement>("input, textarea, [contenteditable]");
  if (!field) return null;
  if (field instanceof HTMLInputElement) return TEXT_INPUTS.has(field.type) ? field : null;
  if (field instanceof HTMLTextAreaElement) return field;
  return field.isContentEditable ? field : null;
}

/**
 * O CodeMirror (editor de notas) entra pelo lib/noteEditor.ts, que se registra aqui ao carregar
 * (v1.9.0): assim o menu não traz o editor para o pacote inicial. Se há um .cm-editor na tela, o
 * editor já carregou e se registrou.
 */
interface CodeMirrorApi {
  findFromDOM: (dom: HTMLElement) => EditorView | null;
  selectAll: (view: EditorView) => boolean;
}
let codeMirror: CodeMirrorApi | null = null;
export function registerCodeMirror(api: CodeMirrorApi) {
  codeMirror = api;
}

interface FieldState {
  hasSelection: boolean;
  hasText: boolean;
  readOnly: boolean;
  secret: boolean;
  /** Põe o foco e a seleção de volta no campo antes do comando. */
  focus: () => void;
  selectAll: () => void;
}

function fieldState(field: HTMLElement): FieldState {
  if (field.classList.contains("cm-editor") && codeMirror) {
    const cm = codeMirror;
    const view = cm.findFromDOM(field);
    if (view) {
      return {
        hasSelection: view.state.selection.ranges.some((r) => !r.empty),
        hasText: view.state.doc.length > 0,
        readOnly: view.state.readOnly,
        secret: false,
        focus: () => view.focus(),
        selectAll: () => {
          view.focus();
          cm.selectAll(view);
        },
      };
    }
  }
  if (field instanceof HTMLInputElement || field instanceof HTMLTextAreaElement) {
    let start: number | null = null;
    let end: number | null = null;
    try {
      start = field.selectionStart;
      end = field.selectionEnd;
    } catch {
      // email e number não têm seleção pelo DOM
    }
    const typed = window.getSelection()?.toString() ?? "";
    return {
      hasSelection: start !== null && end !== null ? end > start : !!typed && document.activeElement === field,
      hasText: field.value.length > 0,
      readOnly: field.readOnly || field.disabled,
      secret: field instanceof HTMLInputElement && field.type === "password",
      focus: () => {
        field.focus({ preventScroll: true });
        if (start !== null && end !== null) {
          try {
            field.setSelectionRange(start, end);
          } catch {
            // sem seleção pelo DOM
          }
        }
      },
      selectAll: () => {
        field.focus({ preventScroll: true });
        field.select();
      },
    };
  }
  // Editável comum: a seleção do documento, guardada agora para voltar depois.
  const selection = window.getSelection();
  const range = selection && selection.rangeCount && field.contains(selection.anchorNode) ? selection.getRangeAt(0).cloneRange() : null;
  return {
    hasSelection: !!range && !range.collapsed,
    hasText: !!field.textContent,
    readOnly: !field.isContentEditable,
    secret: false,
    focus: () => {
      field.focus({ preventScroll: true });
      if (range) {
        const now = window.getSelection();
        now?.removeAllRanges();
        now?.addRange(range);
      }
    },
    selectAll: () => {
      field.focus({ preventScroll: true });
      document.execCommand("selectAll");
    },
  };
}

/** Recortar, Copiar, Colar e Selecionar tudo de um campo de texto. */
export function fieldEntries(field: HTMLElement): MenuEntry[] {
  const state = fieldState(field);
  const run = (command: Exclude<EditCommand, "selectAll">) => () => {
    state.focus();
    void nativeEdit(command);
  };
  return [
    { label: "Recortar", hint: "⌘X", disabled: !state.hasSelection || state.readOnly || state.secret, run: run("cut") },
    { label: "Copiar", hint: "⌘C", disabled: !state.hasSelection || state.secret, run: run("copy") },
    { label: "Colar", hint: "⌘V", disabled: state.readOnly, run: run("paste") },
    "-",
    { label: "Selecionar tudo", hint: "⌘A", disabled: !state.hasText, run: state.selectAll },
  ];
}

/** Texto selecionado na tela (fora de campo), se houver. */
export function selectedText(): string {
  return window.getSelection()?.toString() ?? "";
}

/**
 * O menu geral (o host chama no contextmenu da janela, depois das áreas): campo de texto,
 * texto selecionado ou nada. Sempre segura o menu do WebKit, menos com ⌥.
 */
export function fallbackMenu(event: MouseEvent): void {
  if (event.defaultPrevented || event.altKey) return;
  const target = event.target instanceof Element ? event.target : null;
  // Monaco desenha o menu dele (e segura o do WebKit); o navegador embutido é outro WebView.
  if (target?.closest(".monaco-editor")) return;
  event.preventDefault();
  const field = textFieldOf(target);
  if (field) {
    show(event.clientX, event.clientY, tidy(fieldEntries(field)));
    return;
  }
  const text = selectedText();
  if (text) show(event.clientX, event.clientY, [{ label: "Copiar", hint: "⌘C", run: () => copyText(text) }]);
}

/**
 * Onde o menu fica: no ponto do clique, virando para a esquerda ou para cima quando não cabe,
 * e nunca a menos de `margin` da borda da janela.
 */
export function placeMenu(x: number, y: number, width: number, height: number, viewW: number, viewH: number, margin = 6) {
  let left = x + width + margin > viewW ? x - width : x;
  let top = y + height + margin > viewH ? y - height : y;
  left = Math.max(margin, Math.min(left, viewW - width - margin));
  top = Math.max(margin, Math.min(top, viewH - height - margin));
  return { left, top };
}
