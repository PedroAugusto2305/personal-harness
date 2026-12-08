/**
 * Visualizador de artefatos (v1.15.0): o que é um link de artefato do Claude, como a página
 * carregada é lida (abriu, pede login, não existe, sem permissão) e os artefatos recentes.
 *
 * O visualizador do Claude Code é a própria página do artefato no claude.ai (título, Share,
 * versões e o conteúdo rodando numa origem isolada em *.claudeusercontent.com). A MÊTIS mostra
 * essa mesma página numa aba própria, num WebKit nativo sem acesso ao app; aqui fica só o que
 * dá para testar sem a janela. Testes: `npm run test:artefatos`.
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

/** O que o script de leitura devolve da página (ver PROBE). */
export interface ArtifactProbe {
  href: string;
  title: string;
  /** Começo do texto visível (até 600 caracteres). */
  text: string;
  /** Quadros do conteúdo do artefato: iframes de *.claudeusercontent.com, a origem isolada onde ele roda
   *  (com sandbox "allow-scripts allow-same-origin allow-forms allow-pointer-lock allow-popups"). */
  frames: number;
  /** Elementos no corpo da página. */
  nodes: number;
}

export type ArtifactState =
  | { kind: "loading" }
  | { kind: "ready" }
  | { kind: "offline" }
  | { kind: "login" }
  | { kind: "not-found" }
  | { kind: "forbidden" }
  | { kind: "timeout" }
  | { kind: "blank" };

export type ArtifactProblem = Exclude<ArtifactState, { kind: "loading" } | { kind: "ready" }>["kind"];

/** Script rodado na página para ler o estado dela (devolve um texto JSON). */
export const PROBE = `JSON.stringify({
  href: String(location.href),
  title: String(document.title || ""),
  text: String((document.body && document.body.innerText) || "").replace(/\\s+/g, " ").trim().slice(0, 600),
  frames: Array.prototype.filter.call(document.querySelectorAll("iframe"), function (f) { return /claudeusercontent\\.com/i.test(f.src || ""); }).length,
  nodes: document.body ? document.body.getElementsByTagName("*").length : 0
})`;

/** O que o WebKit devolveu do PROBE (vem em JSON dentro de JSON). */
export function readProbe(raw: unknown): ArtifactProbe | null {
  let value: unknown = raw;
  for (let i = 0; i < 2 && typeof value === "string"; i++) {
    try {
      value = JSON.parse(value);
    } catch {
      return null;
    }
  }
  if (!value || typeof value !== "object") return null;
  const o = value as Record<string, unknown>;
  if (typeof o.href !== "string") return null;
  return {
    href: o.href,
    title: typeof o.title === "string" ? o.title : "",
    text: typeof o.text === "string" ? o.text : "",
    frames: typeof o.frames === "number" ? o.frames : 0,
    nodes: typeof o.nodes === "number" ? o.nodes : 0,
  };
}

// --- a barra da MÊTIS no lugar da do claude.ai -------------------------------------------------

/** Botões do claude.ai que a barra da MÊTIS aperta dentro da página (artifact.js). */
export type ArtifactButton = "opcoes" | "compartilhar" | "comentar" | "comentarios";

/** Script que aperta um botão do claude.ai; devolve "true" quando achou o botão. */
export const pressScript = (button: ArtifactButton): string =>
  `JSON.stringify(!!(window.__metisArtifact && window.__metisArtifact.acionar(${JSON.stringify(button)})))`;

/** Script que liga ou desliga o modo só o artefato e lê o que a barra espelha. */
export const syncScript = (only: boolean): string =>
  `JSON.stringify(window.__metisArtifact ? (window.__metisArtifact.so(${only ? "true" : "false"}), window.__metisArtifact.estado()) : null)`;

export interface ArtifactSync {
  /** aria-label do Compartilhar ("Compartilhar, compartilhado com qualquer pessoa que tenha o link"). */
  share: string;
  /** Modo de comentar ligado; null quando a página não tem o botão. */
  commenting: boolean | null;
  /** Título da página ("Checklist de ajustes dos slides | Claude"). */
  title: string;
}

export function readSync(raw: unknown): ArtifactSync | null {
  let value: unknown = raw;
  for (let i = 0; i < 2 && typeof value === "string"; i++) {
    try {
      value = JSON.parse(value);
    } catch {
      return null;
    }
  }
  if (!value || typeof value !== "object") return null;
  const o = value as Record<string, unknown>;
  return {
    share: typeof o.share === "string" ? o.share : "",
    commenting: typeof o.commenting === "boolean" ? o.commenting : null,
    title: typeof o.title === "string" ? o.title : "",
  };
}

/**
 * Com quem está compartilhado, curto, como no cartão do Claude ("Artefato · Qualquer pessoa com
 * o link"), a partir do rótulo do Compartilhar. Vazio quando o rótulo não diz.
 */
export function shareSummary(label: string): string {
  const tail = label.split(",").slice(1).join(",").trim();
  if (!tail) return "";
  if (/qualquer pessoa|anyone/i.test(tail)) return "Qualquer pessoa com o link";
  if (/organiza|organization|workspace|equipe|team/i.test(tail)) return "Sua organização";
  if (/privad|private|só você|somente você|apenas você|only you/i.test(tail)) return "Só você";
  return tail.charAt(0).toLocaleUpperCase("pt-BR") + tail.slice(1);
}

const LOGIN_PATH = /^\/(login|logout|signup|sign-in|magic-link|auth)(\/|$|\?)/i;
const LOGIN_HOSTS = /(^|\.)(accounts\.google\.com|appleid\.apple\.com|login\.microsoftonline\.com)$/i;
// Sem sessão, o claude.ai não redireciona: mostra no próprio endereço do artefato "Faça login para
// ver esta página" (conferido em 2026-12-08 no WebKit da MÊTIS) ou o mesmo em inglês.
const LOGIN_TEXT = /(faça login|fazer login|entre para ver|inicie sess[aã]o|log ?in to (view|see|continue|access)|sign ?in to (view|see|continue|access)|please (log|sign) ?in|you need to (log|sign) ?in)/i;
const NOT_FOUND = /(page not found|not found|doesn['’]t exist|does not exist|no longer available|has been deleted|was deleted|não encontrad|não existe|foi excluíd|\b404\b)/i;
const FORBIDDEN = /(don['’]t have access|do not have access|no access|not authorized|unauthorized|permission|isn['’]t available|not available to you|sem permissão|não tem acesso|acesso negado|\b403\b)/i;

/**
 * Lê a página: "ready" quando o artefato apareceu, um problema quando a página diz qual é,
 * e null quando ainda não dá para dizer (a página do claude.ai monta o conteúdo depois de
 * carregar; quem chama tenta de novo e, no fim do prazo, mostra a página como está).
 */
export function classifyArtifact(probe: ArtifactProbe): ArtifactState | null {
  let url: URL | null = null;
  try {
    url = new URL(probe.href);
  } catch {
    url = null;
  }
  if (!url || url.protocol === "about:") return null;
  if (LOGIN_HOSTS.test(url.hostname)) return { kind: "login" };
  const claude = /(^|\.)claude\.(ai|site)$/i.test(url.hostname);
  if (claude && LOGIN_PATH.test(url.pathname)) return { kind: "login" };
  const said = `${probe.title} ${probe.text}`;
  // Página curta com a frase de login ou de erro. O texto do artefato roda num iframe de outra
  // origem e não entra aqui: na página que abriu, o texto é só a moldura do claude.ai.
  if (probe.text.length < 400) {
    if (LOGIN_TEXT.test(said)) return { kind: "login" };
    if (FORBIDDEN.test(said)) return { kind: "forbidden" };
    if (NOT_FOUND.test(said)) return { kind: "not-found" };
  }
  // O conteúdo do artefato roda num iframe: com ele na página, abriu.
  if (probe.frames > 0) return { kind: "ready" };
  if (claude && url.pathname === "/" && !parseArtifactUrl(probe.href)) {
    // Mandou para a página inicial: sem sessão, o claude.ai leva ao login; com sessão, o link não vale.
    return /log ?in|sign ?in|entrar|continue with/i.test(said) ? { kind: "login" } : { kind: "not-found" };
  }
  if (probe.nodes > 40 && probe.text.length > 0) return { kind: "ready" };
  return null;
}

/** Texto de cada problema: título, explicação e o que dá para fazer. */
export const PROBLEM_TEXT: Record<ArtifactProblem, { title: string; body: string }> = {
  offline: {
    title: "Sem conexão",
    body: "O artefato mora no claude.ai e o Mac está sem internet. Ele abre sozinho quando a conexão voltar.",
  },
  login: {
    title: "Entre na sua conta do Claude",
    body: "Os artefatos precisam do login do claude.ai, e o navegador da MÊTIS ainda não entrou nele. Entre aqui mesmo ou traga o login que já está no Chrome (Ajustes → Navegador → Importar cookies do Chrome); ele fica guardado no perfil do navegador e o artefato abre em seguida.",
  },
  "not-found": {
    title: "Artefato não encontrado",
    body: "O claude.ai não achou este artefato: ele foi excluído ou o link está incompleto.",
  },
  forbidden: {
    title: "Sem permissão para ver este artefato",
    body: "O artefato existe, mas não foi compartilhado com a conta do Claude que está entrada aqui. Peça acesso a quem publicou ou entre com outra conta.",
  },
  timeout: {
    title: "O artefato não carregou",
    body: "O claude.ai não respondeu a tempo. Pode ser a conexão ou o claude.ai fora do ar.",
  },
  blank: {
    title: "A página veio em branco",
    body: "O claude.ai respondeu, mas sem o artefato. Tente de novo; se continuar, abra no navegador do Mac para ver o que ele mostra.",
  },
};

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
