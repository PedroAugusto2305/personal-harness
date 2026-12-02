// Ponte entre a interface e os terminais montados: a barra de entrada, o ditado e o
// arrastar de arquivos escrevem no terminal em foco por aqui.

export interface TerminalHandle {
  /** Cola como colagem de verdade (bracketed paste quando a CLI pede). Não envia. */
  paste(text: string): void;
  /**
   * v1.8.0: a mensagem inteira, colada e com o Enter. Quem entrega é o núcleo: no Claude e no
   * Codex ele espera a CLI ficar pronta e o menu da tela fechar, manda uma mensagem por vez e só
   * dá o Enter depois de a colagem inteira chegar.
   */
  submit(text: string): void;
  /** Bytes crus para o processo, como teclas. */
  send(data: string): void;
  /** Foca o painel. Num terminal de agente (só para ler), quem recebe o foco é a barra dele. */
  focus(): void;
  /**
   * Foca o próprio terminal, sem passar pela barra (v1.1.1). É o que a barra usa quando o
   * painel não tem barra (agente encerrado): com o `focus` de cima, um mandava o foco para o
   * outro sem fim, e no WebKit (que faz tail call de verdade) a janela travava.
   */
  focusTerminal(): void;
  /**
   * v1.7.0: o agente mostra um menu agora (permissão, pergunta, aviso de atualização). A barra não
   * manda sozinha a mensagem que esperava: o Enter dela escolheria a opção marcada.
   */
  menuOpen?(): boolean;
  /**
   * v1.8.0: o menu na tela segura as mensagens (opção marcada com a dica do menu; não o "Type
   * something", que recebe a resposta). A barra espera ele fechar, e o núcleo também.
   */
  menuHolds?(): boolean;
}

export const terminals = new Map<string, TerminalHandle>();

/**
 * Manda a mensagem ao terminal: colagem e Enter, entregues pelo núcleo (v1.8.0). O terminal de um
 * agente que acabou de abrir pode ainda não estar montado: espera ele aparecer (antes, a mensagem
 * sumia sem aviso). Devolve false só se ele não aparecer.
 */
export async function submit(id: string, text: string, waitMs = 30000): Promise<boolean> {
  const started = Date.now();
  let handle = terminals.get(id);
  while (!handle && Date.now() - started < waitMs) {
    await new Promise((resolve) => window.setTimeout(resolve, 100));
    handle = terminals.get(id);
  }
  if (!handle) return false;
  handle.submit(text);
  handle.focus();
  return true;
}

/** Caminho pronto para colar no terminal: aspas simples só quando precisa. */
export function quotePath(path: string): string {
  return /^[\w@%+=:,./~-]+$/.test(path) ? path : `'${path.replace(/'/g, `'\\''`)}'`;
}

export function quotePaths(paths: string[]): string {
  return paths.map(quotePath).join(" ");
}

/**
 * Arquivos de uma colagem com ⌘V: um print copiado (⌘⌃⇧4), uma imagem copiada do navegador.
 * O WebKit entrega o print como "image.png", que ganha nome com a data e a hora.
 *
 * Vazio quando a colagem traz texto: um trecho copiado de planilha ou do Word leva junto uma
 * imagem dele, e aí o que vale é o texto.
 */
export function pastedFiles(data: DataTransfer | null, now = new Date()): File[] {
  if (!data || data.getData("text/plain")) return [];
  const files = data.files.length
    ? Array.from(data.files)
    : Array.from(data.items)
        .filter((item) => item.kind === "file")
        .map((item) => item.getAsFile())
        .filter((file): file is File => file !== null);
  const pad = (n: number) => String(n).padStart(2, "0");
  const stamp =
    `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}` +
    `-${pad(now.getHours())}${pad(now.getMinutes())}${pad(now.getSeconds())}`;
  return files.map((file, i) => {
    const generic = /^image\.(\w+)$/i.exec(file.name);
    if (!generic) return file;
    const name = `print-${stamp}${files.length > 1 ? `-${i + 1}` : ""}.${generic[1].toLowerCase()}`;
    return new File([file], name, { type: file.type, lastModified: file.lastModified });
  });
}
