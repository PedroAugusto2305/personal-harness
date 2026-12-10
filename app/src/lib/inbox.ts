// Avisos da MÊTIS (v0.9.2): o sino da barra de título guarda os últimos 50, o Dock mostra
// quantos faltam ler, e cada aviso novo toca o sino (janela em foco) ou vira notificação do
// macOS (janela aberta, mas sem foco): desde a v0.9.9 o aviso nativo, com o ícone da MÊTIS, e o
// do núcleo só quando o nativo não dá. Com a janela fechada, quem avisa é o próprio núcleo (pelo
// executável do app, `--aviso`); aqui só chega o que acontece com ela aberta.
import { useCallback, useEffect, useRef, useState } from "react";
import { nativeNotify, setDockBadge, type CoreClient } from "./core";
import { chime } from "./pomodoro";
import type { MacNoticeText, Prefs } from "../types";

/** As chaves batem com as de `Prefs["avisos"]`: cada tipo liga e desliga nos Ajustes. */
/** "versao" (v0.9.4): versão nova da MÊTIS instalada; não tem chave nos Ajustes, sempre avisa. */
export type NoticeKind = "terminou" | "espera" | "aprovacao" | "erro" | "versao";

export interface Notice {
  id: string;
  kind: NoticeKind;
  titulo: string;
  texto: string;
  /** Quando chegou (ms). */
  at: number;
  lido: boolean;
  /** Para onde o clique leva, quando dá: a sessão, a aprovação ou a automação. */
  sessao?: string;
  aprovacao?: string;
  automacao?: string;
  /** v1.17.0: um botão no aviso do sino. "publicar": o push da versão que o lançamento deixou pronta. */
  acao?: NoticeAction;
  /** v1.17.0: aviso com a mesma chave não entra de novo (o lançamento lido de novo ao religar). */
  chave?: string;
}

export interface NoticeAction {
  /** "publicar": o push da versão lançada (v1.17.0). "atualizar": aplicar agora a versão pronta (A4). */
  tipo: "publicar" | "atualizar";
  versao: string;
}

/** v1.16.0: o aviso do Mac no padrão de `avisos.py` do núcleo. O sino da janela segue com
 *  `titulo` e `texto`; a Central de Notificações usa este, quando vem. */
export type MacText = MacNoticeText;

export type NoticeInput = Omit<Notice, "id" | "at" | "lido"> & { mac?: MacText };

/** Para onde o clique no aviso do Mac leva (o App abre com `openNotice`). */
export function noticeTarget(notice: Pick<Notice, "kind" | "sessao" | "aprovacao" | "automacao">): string {
  if (notice.aprovacao) return `aprovacao:${notice.aprovacao}`;
  if (notice.sessao) return `sessao:${notice.sessao}`;
  if (notice.automacao) return `automacao:${notice.automacao}`;
  if (notice.kind === "versao") return "versao:";
  return "";
}

/** O aviso do Mac de um aviso da janela: o pronto do núcleo ou, sem ele, o título e o texto do sino. */
export function macText(notice: NoticeInput): MacText {
  return notice.mac ?? { titulo: notice.titulo, subtitulo: "", texto: notice.texto };
}

const KEY = "metis.avisos";
const MAX = 50;

/** Os mesmos padrões do núcleo, para antes de os Ajustes chegarem. */
export const DEFAULT_AVISOS: Prefs["avisos"] = {
  terminou: true,
  espera: true,
  aprovacao: true,
  erro: true,
  som: true,
  volume: 0.6,
  silencio: false,
};

function load(): Notice[] {
  try {
    const saved = JSON.parse(localStorage.getItem(KEY) ?? "[]");
    return Array.isArray(saved) ? (saved as Notice[]).slice(0, MAX) : [];
  } catch {
    return [];
  }
}

function save(items: Notice[]) {
  try {
    localStorage.setItem(KEY, JSON.stringify(items));
  } catch {
    // sem armazenamento: os avisos valem só nesta janela
  }
}

export function useInbox(client: CoreClient | null, prefs: Prefs | null) {
  const [items, setItems] = useState<Notice[]>(load);
  const live = useRef({ client, prefs, items });
  live.current = { client, prefs, items };

  useEffect(() => save(items), [items]);

  const unread = items.filter((n) => !n.lido).length;
  const silent = !!prefs?.avisos.silencio;
  // Em silêncio, nem o número no Dock: o sino da janela continua anotando.
  useEffect(() => {
    void setDockBadge(silent ? 0 : unread);
  }, [unread, silent]);

  const push = useCallback((notice: NoticeInput) => {
    const { client: core, prefs: current } = live.current;
    const avisos = current?.avisos ?? DEFAULT_AVISOS;
    if ((avisos as unknown as Record<string, unknown>)[notice.kind] === false) return; // desligado nos Ajustes
    if (notice.chave && live.current.items.some((n) => n.chave === notice.chave)) return; // já avisado
    const { mac: _mac, ...bell } = notice;
    const item: Notice = { ...bell, id: `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 7)}`, at: Date.now(), lido: false };
    live.current.items = [item, ...live.current.items]; // dois avisos com a mesma chave no mesmo instante
    setItems((all) => [item, ...all].slice(0, MAX));
    if (avisos.silencio) return;
    if (!document.hasFocus()) {
      // Janela sem foco: aviso nativo do macOS, com o ícone da MÊTIS e o clique levando à sessão
      // (v0.9.9). Fora do .app (desenvolvimento) ou sem permissão, o núcleo avisa pelo osascript,
      // com o mesmo texto, a mesma origem e o mesmo alvo (v1.16.0).
      const alvo = noticeTarget(notice);
      const grupo = notice.sessao ?? notice.kind;
      const mac = macText(notice);
      void nativeNotify({ ...mac, som: avisos.som, alvo, grupo }).then((failed) => {
        if (failed) void core?.notifyMac(mac.titulo.slice(0, 120), mac.texto.slice(0, 240), { subtitulo: mac.subtitulo.slice(0, 120), alvo, grupo }).catch(() => undefined);
      });
    } else if (avisos.som) {
      // Esperar você e aprovação pedem duas notas; terminou e erro, uma.
      chime(notice.kind === "espera" || notice.kind === "aprovacao" ? 2 : 1, avisos.volume);
    }
  }, []);

  const markRead = useCallback((id: string) => setItems((all) => (all.some((n) => n.id === id && !n.lido) ? all.map((n) => (n.id === id ? { ...n, lido: true } : n)) : all)), []);

  /** Abrir a sessão já é ler o que ela avisou. */
  const markSession = useCallback(
    (sessao: string) =>
      setItems((all) => (all.some((n) => n.sessao === sessao && !n.lido) ? all.map((n) => (n.sessao === sessao ? { ...n, lido: true } : n)) : all)),
    [],
  );

  /** v1.17.0: a ação do aviso foi feita (ou não vale mais): o botão some e o aviso fica lido. */
  const settle = useCallback(
    (chave: string) =>
      setItems((all) =>
        all.some((n) => n.chave === chave && (n.acao || !n.lido)) ? all.map((n) => (n.chave === chave ? { ...n, acao: undefined, lido: true } : n)) : all,
      ),
    [],
  );

  const markAllRead = useCallback(() => setItems((all) => (all.some((n) => !n.lido) ? all.map((n) => ({ ...n, lido: true })) : all)), []);

  const clear = useCallback(() => setItems([]), []);

  return { items, unread, push, markRead, markSession, markAllRead, clear, settle };
}

export type Inbox = ReturnType<typeof useInbox>;
