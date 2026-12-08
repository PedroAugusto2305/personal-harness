import type { DiffMode } from "../types";
import { artifactTitle } from "./artifacts";
import { baseName } from "./tree";

/** Aba que não é terminal: o diff de um arquivo ou um arquivo aberto. */
export interface DocTab {
  key: string;
  /** "artifact" (v1.15.0): o visualizador de artefatos do Claude; o path é o link do artefato. */
  type: "diff" | "file" | "web" | "conflict" | "note" | "artifact";
  root: string;
  /** Caminho do arquivo; numa aba de navegador, o endereço inicial. */
  path: string;
  untracked?: boolean;
  /** v0.9.6: modo do diff ao abrir e a ref, quando é comparar com um branch, tag ou commit. */
  mode?: DiffMode;
  ref?: string;
  /** Sobe quando a aba é pedida de novo com outro modo (o diff troca para ele). */
  seq?: number;
  /** Só nas abas de navegador e de artefato: o rótulo da página nativa. */
  label?: string;
  incognito?: boolean;
  /** v0.9.8: perfil do navegador (id; ausente = Padrão). */
  profile?: string;
}

export function docTitle(doc: DocTab, webTitle?: string | null): string {
  if (doc.type === "artifact") return artifactTitle(webTitle);
  if (doc.type === "web") {
    if (webTitle) return webTitle;
    const host = doc.path.replace(/^https?:\/\//, "").split("/")[0];
    return host && doc.path !== "about:blank" ? host : "Nova aba";
  }
  if (doc.type === "conflict") return `Conflito · ${baseName(doc.path)}`;
  if (doc.type === "note") return baseName(doc.path).replace(/\.md$/, "");
  return doc.type === "diff" ? `Δ ${baseName(doc.path)}${doc.mode === "ref" && doc.ref ? ` · ${doc.ref}` : ""}` : baseName(doc.path);
}
