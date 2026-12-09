/**
 * Visualizador de artefatos (v1.15.0): o que é um link de artefato do Claude, a cópia local que o
 * núcleo guarda de cada artefato publicado pelos agentes, os recentes e o cartão da conversa.
 *
 * O visualizador não carrega o claude.ai: mostra a cópia que o núcleo guardou (ver
 * core/src/harness_core/artefatos.py) num iframe isolado dentro da própria tela da MÊTIS.
 * Testes: `npm run test:artefatos`.
 */

export interface ArtifactRef {
  /** Identificador do artefato no claude.ai. */
  id: string;
  /** Endereço que abre no visualizador (o do link, sem o que vem depois de # e de ?). */
  url: string;
}

// claude.ai/code/artifact/<id> (Claude Code), claude.ai/artifact/<id> (o que o MCP de artefatos
// devolve), claude.ai/public/artifacts/<id> e claude.site/artifacts/<id> (os publicados antigos).
const PATTERNS: RegExp[] = [
  /^https?:\/\/(?:www\.)?claude\.ai\/(?:code\/)?artifact\/([A-Za-z0-9][A-Za-z0-9_-]{5,})\/?(?:[?#].*)?$/i,
  /^https?:\/\/(?:www\.)?claude\.ai\/public\/artifacts\/([A-Za-z0-9][A-Za-z0-9_-]{5,})\/?(?:[?#].*)?$/i,
  /^https?:\/\/(?:www\.)?claude\.site\/artifacts\/([A-Za-z0-9][A-Za-z0-9_-]{5,})\/?(?:[?#].*)?$/i,
];

/** O artefato de um link, ou null quando o link não é de artefato. */
export function parseArtifactUrl(input: string | null | undefined): ArtifactRef | null {
  const text = (input ?? "").trim().replace(/[).,;:!?'"»>\]]+$/, "");
  for (const pattern of PATTERNS) {
    const match = pattern.exec(text);
    if (match) return { id: match[1], url: text.replace(/[?#].*$/, "").replace(/\/$/, "") };
  }
  return null;
}

export const isArtifactUrl = (input: string | null | undefined): boolean => parseArtifactUrl(input) !== null;

/** Título da aba: o da página sem o "| Claude" do fim; sem título, "Artefato". */
export function artifactTitle(pageTitle: string | null | undefined): string {
  const title = (pageTitle ?? "")
    .replace(/\s*[|·–—-]\s*Claude(?:\.ai)?\s*$/i, "")
    .replace(/^Claude\s*[|·–—-]\s*/i, "")
    .trim();
  if (!title || /^claude(\.ai)?$/i.test(title) || /^https?:\/\//i.test(title)) return "Artefato";
  return title;
}

// --- recentes (o /artifacts do Claude Code lista os seus; aqui, os abertos na MÊTIS) ------------

export interface RecentArtifact {
  id: string;
  url: string;
  title: string;
  /** Quando foi aberto pela última vez (ms). */
  at: number;
}

export const RECENT_KEY = "metis.artefatos.recentes";
export const RECENT_MAX = 20;

/** A lista com o artefato no topo (sem repetir) e no máximo RECENT_MAX. */
export function pushRecent(list: RecentArtifact[], item: RecentArtifact): RecentArtifact[] {
  const before = list.find((r) => r.id === item.id);
  const title = item.title && item.title !== "Artefato" ? item.title : (before?.title ?? item.title);
  return [{ ...item, title }, ...list.filter((r) => r.id !== item.id)].slice(0, RECENT_MAX);
}

/** O título que a página deu ao artefato; a mesma lista (a mesma referência) se nada mudou. */
export function renameRecent(list: RecentArtifact[], id: string, title: string): RecentArtifact[] {
  if (!title || title === "Artefato") return list;
  const at = list.findIndex((r) => r.id === id);
  if (at < 0 || list[at].title === title) return list;
  return list.map((r, i) => (i === at ? { ...r, title } : r));
}

/** Lista guardada, conferida (o que não é artefato sai). */
export function parseRecent(raw: string | null): RecentArtifact[] {
  if (!raw) return [];
  try {
    const value: unknown = JSON.parse(raw);
    if (!Array.isArray(value)) return [];
    return value
      .filter((r): r is RecentArtifact => !!r && typeof r === "object" && typeof r.id === "string" && typeof r.url === "string" && isArtifactUrl(r.url))
      .map((r) => ({ id: r.id, url: r.url, title: typeof r.title === "string" ? r.title : "Artefato", at: typeof r.at === "number" ? r.at : 0 }))
      .slice(0, RECENT_MAX);
  } catch {
    return [];
  }
}

export function loadRecent(): RecentArtifact[] {
  try {
    return parseRecent(localStorage.getItem(RECENT_KEY));
  } catch {
    return [];
  }
}

const recentListeners = new Set<() => void>();

export function saveRecent(list: RecentArtifact[]): void {
  try {
    localStorage.setItem(RECENT_KEY, JSON.stringify(list.slice(0, RECENT_MAX)));
  } catch {
    // armazenamento cheio ou desligado: a lista vale só nesta abertura
  }
  recentListeners.forEach((fn) => fn());
}

/** Avisa quando a lista de recentes muda (o cartão da conversa pega o título que a página deu). */
export function onRecentChange(fn: () => void): () => void {
  recentListeners.add(fn);
  return () => recentListeners.delete(fn);
}

// --- cartão do artefato na conversa ----------------------------------------------------------

export interface ArtifactMention {
  id: string;
  url: string;
  /** O nome que a conversa deu ([Título](link)) ou o título publicado; null quando não diz. */
  title: string | null;
}

const ANY_LINK = /https?:\/\/(?:www\.)?claude\.(?:ai|site)\/[^\s<>()"'`\]]+/gi;
const MD_LINK = /\[([^\]\n]{1,200})\]\((https?:\/\/[^)\s]+)\)/g;

/**
 * Links de artefato num texto da conversa, na ordem, sem repetir. O que está em bloco de código
 * fica de fora (é exemplo, não um artefato que o agente entregou).
 */
export function findArtifactLinks(text: string, title: string | null = null): ArtifactMention[] {
  const plain = text.replace(/```[\s\S]*?```/g, " ").replace(/`[^`\n]*`/g, " ");
  const named = new Map<string, string>();
  for (const match of plain.matchAll(MD_LINK)) {
    const ref = parseArtifactUrl(match[2]);
    const label = match[1].trim();
    if (ref && label && !/^https?:\/\//i.test(label) && !named.has(ref.id)) named.set(ref.id, label);
  }
  const out: ArtifactMention[] = [];
  const seen = new Set<string>();
  for (const match of plain.matchAll(ANY_LINK)) {
    const ref = parseArtifactUrl(match[0]);
    if (!ref || seen.has(ref.id)) continue;
    seen.add(ref.id);
    out.push({ id: ref.id, url: ref.url, title: named.get(ref.id) ?? title });
  }
  return out;
}

/** Título que a resposta de uma ferramenta de publicar traz ("title": "…"), ou null. */
export function publishedTitle(output: string): string | null {
  const match = /"title"\s*:\s*"((?:[^"\\]|\\.)*)"/.exec(output);
  if (!match) return null;
  try {
    const title = JSON.parse(`"${match[1]}"`) as string;
    return title.trim() || null;
  } catch {
    return null;
  }
}

/** Ferramenta que publica ou mexe num artefato (o servidor de artefatos do Claude). */
export const isArtifactTool = (name: string | undefined): boolean => !!name && /artifact/i.test(name) && /publish|edit_version|create_from_type|copy_file/i.test(name);

// --- cópia local (o núcleo guarda o que os agentes publicam) ---------------------------------

export interface StoredArtifact {
  /** Id do link (claude.ai/artifact/<id>) ou, sem link, o slug. */
  id: string;
  slug: string;
  url: string;
  titulo: string;
  /** Chave pública dos arquivos (/artefatos/ver/<chave>/…): a página não recebe o token. */
  chave: string;
  arquivos: string[];
  /** Arquivos que o agente publicou do disco e já não estavam lá quando a MÊTIS leu. */
  faltando: string[];
  /** Uma edição não casou com a cópia: a do claude.ai está mais nova. */
  desatualizado: boolean;
  cwd: string;
  origem: "publicado" | "lido" | "";
  versao: string;
  atualizado: string;
  entrada: string;
  pronto: boolean;
  /** Transcript da conversa que publicou por último (o terminal ao lado do qual ele abre). */
  transcript: string;
}

/** A cópia de um artefato pelo id do link ou pelo slug. */
export function findStored(list: StoredArtifact[], idOrUrl: string): StoredArtifact | null {
  const id = parseArtifactUrl(idOrUrl)?.id ?? idOrUrl;
  return list.find((a) => a.id === id || (!!a.slug && a.slug === id)) ?? null;
}

/** Título para mostrar: o da cópia; sem ele, o nome da página de entrada. */
export const storedTitle = (a: StoredArtifact): string => a.titulo.trim() || "Artefato sem título";

/** Pasta do projeto em que o agente publicou, só o nome (ou vazio). */
export const storedPlace = (a: StoredArtifact): string => a.cwd.replace(/\/+$/, "").split("/").pop() ?? "";

/** "hoje, 10:42", "ontem, 18:05" ou "08/12, 16:04". */
export function storedWhen(iso: string, now: Date = new Date()): string {
  const date = new Date(iso);
  if (!iso || Number.isNaN(date.getTime())) return "";
  const time = date.toLocaleTimeString("pt-BR", { hour: "2-digit", minute: "2-digit" });
  const day = (d: Date) => `${d.getFullYear()}-${d.getMonth()}-${d.getDate()}`;
  const yesterday = new Date(now);
  yesterday.setDate(now.getDate() - 1);
  if (day(date) === day(now)) return `hoje, ${time}`;
  if (day(date) === day(yesterday)) return `ontem, ${time}`;
  return `${String(date.getDate()).padStart(2, "0")}/${String(date.getMonth() + 1).padStart(2, "0")}, ${time}`;
}
