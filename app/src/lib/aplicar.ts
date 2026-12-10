// Aplicar a versão nova sozinha (A4, tarefa 1ca2397d): o que a tela que cobre a janela mostra.
// O ajudante do núcleo (`core/src/harness_core/aplicar.py`) troca o app, reinicia o núcleo e abre a
// janela nova; esta tela mostra o passo e "O que há de novo" (as entradas do CHANGELOG.md entre a
// versão em uso e a nova). Puro, sem React: testado por `npm run test:aplicar`.
import type { Aplicar, Novidade } from "../types";

/** Os passos que aparecem na tela, na ordem (o `voltando` só aparece quando a troca volta). */
export const STEPS: { id: string; label: string }[] = [
  { id: "trocando", label: "Trocando o app" },
  { id: "reiniciando", label: "Reiniciando o núcleo" },
  { id: "religando", label: "Religando os terminais" },
  { id: "abrindo", label: "Abrindo a MÊTIS nova" },
];

export type StepState = "feito" | "agora" | "falta";

/** Em que pé está cada passo. `preparando` ainda não começou nenhum; `pronta` terminou todos. */
export function stepStates(passo: string | undefined): StepState[] {
  if (passo === "pronta") return STEPS.map(() => "feito");
  const at = STEPS.findIndex((step) => step.id === passo);
  return STEPS.map((_, index) => (at < 0 ? "falta" : index < at ? "feito" : index === at ? "agora" : "falta"));
}

/** O que a tela mostra para o estado: nada, os passos (a troca andando) ou o fim (novidades ou o aviso). */
export type CoverMode = "nada" | "passos" | "fim";

export function coverMode(state: Aplicar | null | undefined): CoverMode {
  if (!state?.estado) return "nada";
  if (state.estado === "aplicando") return "passos";
  return state.visto ? "nada" : "fim";
}

/** O título grande da tela. */
export function coverTitle(state: Aplicar): string {
  const para = state.para ?? "a versão nova";
  if (state.estado === "aplicando") return state.voltar ? `Voltando para a ${para}` : `Atualizando para a ${para}`;
  if (state.estado === "aplicada") return state.voltar ? `A MÊTIS voltou para a ${para}` : `A MÊTIS ${para} está de pé`;
  if (state.estado === "voltou")
    return state.voltar ? `A MÊTIS não voltou para a ${para}` : `A ${para} não subiu: a MÊTIS voltou para a ${state.de ?? "anterior"}`;
  return `A troca para a ${para} parou no meio`;
}

/** A linha sob o título. */
export function coverText(state: Aplicar): string {
  if (state.estado === "aplicando") {
    if (state.passo === "voltando") return `O núcleo novo não respondeu. Voltando para a ${state.de ?? "versão anterior"}: ${state.erro || ""}`.trim();
    if (state.passo === "abrindo") return "A janela fecha e abre de novo sozinha, já na versão nova.";
    return "Os terminais e os agentes seguem vivos durante a troca. A janela fecha e abre de novo sozinha.";
  }
  if (state.estado === "aplicada")
    return state.voltar ? "Os terminais e os agentes seguiram vivos." : "Os terminais e os agentes seguiram vivos. Veja o que mudou:";
  if (state.estado === "voltou")
    return state.voltar
      ? `${state.erro || "O núcleo não respondeu."} Segue a ${state.de ?? "versão de antes"}.`
      : `${state.erro || "O núcleo novo não respondeu."} A ${state.para ?? "versão nova"} fica com erro e não entra de novo sozinha: Ajustes → Sobre → Tentar de novo.`;
  return state.erro || "Confira a versão em Ajustes → Sobre.";
}

/** De onde veio a troca, para a linha pequena da tela. */
export function triggerText(gatilho: Aplicar["gatilho"]): string {
  switch (gatilho) {
    case "ocioso":
      return "Ninguém estava trabalhando, então a versão pronta entrou sozinha.";
    case "abertura":
      return "A versão pronta entrou ao abrir a MÊTIS.";
    case "agora":
      return "Você pediu Atualizar agora.";
    case "voltar":
      return "Você pediu para voltar de versão.";
    default:
      return "";
  }
}

// --- "O que há de novo": o Markdown do CHANGELOG.md, no pouco que ele usa -------------------------

export interface Inline {
  texto: string;
  negrito?: boolean;
  codigo?: boolean;
}

export interface Block {
  tipo: "titulo" | "item" | "paragrafo";
  /** 0 no primeiro nível de lista, 1 no seguinte (itens numerados dentro de um item). */
  nivel: number;
  partes: Inline[];
}

/** **negrito**, `código` e [texto](link) (fica só o texto: o link levaria a um arquivo do repositório). */
export function inline(text: string): Inline[] {
  const parts: Inline[] = [];
  const pattern = /(\*\*([^*]+)\*\*|`([^`]+)`|\[([^\]]+)\]\([^)]*\))/g;
  let last = 0;
  for (const match of text.matchAll(pattern)) {
    const at = match.index ?? 0;
    if (at > last) parts.push({ texto: text.slice(last, at) });
    if (match[2] !== undefined) parts.push({ texto: match[2], negrito: true });
    else if (match[3] !== undefined) parts.push({ texto: match[3], codigo: true });
    else parts.push(...inline(match[4] ?? ""));
    last = at + match[0].length;
  }
  if (last < text.length) parts.push({ texto: text.slice(last) });
  // [`x`](y) vira código dentro do link: o inline recursivo já cuidou.
  return parts.filter((part) => part.texto !== "");
}

/** Os blocos de uma entrada: `### títulos`, itens de lista (`-` e `1.`) e parágrafos. */
export function blocks(markdown: string): Block[] {
  const found: Block[] = [];
  let paragraph: string[] = [];
  const flush = () => {
    if (paragraph.length) found.push({ tipo: "paragrafo", nivel: 0, partes: inline(paragraph.join(" ")) });
    paragraph = [];
  };
  for (const raw of markdown.split("\n")) {
    const line = raw.trimEnd();
    if (!line.trim()) {
      flush();
      continue;
    }
    const heading = /^#{3,6}\s+(.*)$/.exec(line);
    const item = /^(\s*)(?:[-*]|\d+\.)\s+(.*)$/.exec(line);
    if (heading) {
      flush();
      found.push({ tipo: "titulo", nivel: 0, partes: inline(heading[1]) });
    } else if (item) {
      flush();
      found.push({ tipo: "item", nivel: item[1].length >= 2 ? 1 : 0, partes: inline(item[2]) });
    } else if (/^\s{2,}\S/.test(line) && found.length && found[found.length - 1].tipo === "item" && !paragraph.length) {
      // continuação do item na linha de baixo
      const last = found[found.length - 1];
      last.partes = [...last.partes, { texto: " " }, ...inline(line.trim())];
    } else {
      paragraph.push(line.trim());
    }
  }
  flush();
  return found;
}

/** O resumo de cada versão para a lista: título e quantas partes (### ) ela tem. */
export function summary(items: Novidade[] | undefined): { versao: string; titulo: string; partes: number }[] {
  return (items ?? []).map((item) => ({
    versao: item.versao,
    titulo: item.titulo,
    partes: blocks(item.texto).filter((block) => block.tipo === "titulo").length,
  }));
}

/** O que segura a aplicação sozinha, numa frase para Ajustes → Sobre e para o Atualizar agora. */
export function blockersText(motivos: string[] | undefined): string {
  const list = (motivos ?? []).filter(Boolean);
  if (!list.length) return "";
  if (list.length === 1) return list[0];
  return `${list.slice(0, -1).join(", ")} e ${list[list.length - 1]}`;
}

/** A4: só manda "atividade" ao núcleo de tanto em tanto (uma tecla não vira um pedido). */
export function throttle(interval: number, now: () => number = Date.now): () => boolean {
  let last = -Infinity;
  return () => {
    const at = now();
    if (at - last < interval) return false;
    last = at;
    return true;
  };
}
