// Lançamento da MÊTIS (v1.17.0, tarefa c43ec0ce): o fim de um `metis lancar` (ou do lançamento
// que o fim de um lote chama) vira aviso no sino. "Publicar vX" leva o botão que faz o push.
// Puro, sem React: testado por `npm run test:lancamento`.
import type { NoticeInput } from "./inbox";
import type { Lancamento } from "../types";

const RELEASE = "Lançamento da MÊTIS";

/** v1.17.0: o aviso do sino para o fim de um lançamento (`lancar.py`); null quando não há o que avisar.
 *  "publicar" leva o botão Publicar vX; a chave evita o mesmo aviso de novo ao religar a janela. */
export function releaseNotice(l: Lancamento): NoticeInput | null {
  const v = l.versao || "a versão nova";
  if (l.estado === "publicar") {
    const why = l.push_erro ? ` O push: ${l.push_erro.replace(/\s+/g, " ").trim().slice(0, 160)}` : "";
    return {
      kind: "versao",
      titulo: `Publicar ${v}`,
      texto: `A ${v} está pronta, com a tag no repositório; falta o push do main e da tag.${why}`,
      acao: { tipo: "publicar", versao: v },
      chave: `publicar:${v}`,
      mac: { titulo: `MÊTIS ${v} pronta para publicar`, subtitulo: RELEASE, texto: "A tag está no repositório e o push não foi. Aperte Publicar no sino da MÊTIS." },
    };
  }
  if (l.estado === "publicada")
    return {
      kind: "versao",
      titulo: `MÊTIS ${v} lançada`,
      texto: `O main e a tag estão no GitHub${l.titulo ? `: ${l.titulo}` : ""}.`,
      chave: `publicada:${v}`,
      mac: { titulo: `MÊTIS ${v} lançada`, subtitulo: RELEASE, texto: "O main e a tag estão no GitHub. A MÊTIS instalada já oferece a versão nova." },
    };
  if (l.estado === "erro")
    return {
      kind: "erro",
      titulo: `Lançamento ${l.versao ? `da ${l.versao} ` : "da MÊTIS "}parou`,
      texto: l.erro || "Veja o registro do lançamento.",
      chave: `erro:${l.versao || ""}:${l.erro || ""}`,
      mac: { titulo: "Lançamento da MÊTIS parou", subtitulo: RELEASE, texto: l.erro || "Veja o registro do lançamento." },
    };
  return null;
}
