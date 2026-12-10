// Passa os bytes gravados pelo `metis-terminal-prova gravar` pelo xterm.js 6.0.0 sem janela
// (@xterm/headless, o mesmo motor do TerminalView.tsx) e despeja a tela no mesmo formato
// do SwiftTerm, para o comparar.py.
//
//   NODE_PATH=<pasta com @xterm/headless> node xterm-headless.mjs BASE.bin --cols 120 --rows 32 [--vezes N] [--ate N] [--saida tela.json]
import { createRequire } from "node:module";
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const require = createRequire(join(process.env.NODE_PATH ?? process.cwd(), "x.js"));
const { Terminal } = require("@xterm/headless");

const args = process.argv.slice(2);
const opt = (name, fallback) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : fallback;
};
const file = args.find((a) => !a.startsWith("--") && !/^\d+$/.test(a));
const cols = Number(opt("--cols", 120));
const rows = Number(opt("--rows", 32));
const times = Number(opt("--vezes", 1));
const all = readFileSync(file);
// --ate N: só os N primeiros bytes (a tela num momento do meio da gravação).
const cut = Number(opt("--ate", all.length));
const bytes = all.subarray(0, Math.min(cut, all.length));

const feedAll = (term) =>
  new Promise((resolve) => {
    // Em pedaços de 16 KB, como chegam do WebSocket; o write do xterm é assíncrono.
    let i = 0;
    const next = () => {
      if (i >= bytes.length) return term.write(new Uint8Array(0), resolve);
      const end = Math.min(i + 16384, bytes.length);
      term.write(bytes.subarray(i, end));
      i = end;
      next();
    };
    next();
  });

const color = (cell, fg) => {
  const isDefault = fg ? cell.isFgDefault() : cell.isBgDefault();
  if (isDefault) return "d";
  const value = fg ? cell.getFgColor() : cell.getBgColor();
  const isRGB = fg ? cell.isFgRGB() : cell.isBgRGB();
  return isRGB ? `#${value.toString(16).padStart(6, "0")}` : `p${value}`;
};
const styles = (cell) =>
  (cell.isBold() ? "b" : "") +
  (cell.isDim() ? "d" : "") +
  (cell.isItalic() ? "i" : "") +
  (cell.isUnderline() ? "u" : "") +
  (cell.isInverse() ? "r" : "") +
  (cell.isStrikethrough() ? "s" : "");

let term;
const start = performance.now();
for (let n = 0; n < times; n += 1) {
  term = new Terminal({ cols, rows, scrollback: 5000, allowProposedApi: true });
  await feedAll(term);
}
const seconds = (performance.now() - start) / 1000;
const mb = (bytes.length * times) / 1048576;
process.stderr.write(`xterm.js: ${mb.toFixed(2)} MB em ${seconds.toFixed(3)} s = ${(mb / seconds).toFixed(1)} MB/s\n`);

const buf = term.buffer.active;
const lines = [];
const runs = [];
const cell = buf.getNullCell();
for (let y = 0; y < rows; y += 1) {
  const line = buf.getLine(buf.viewportY + y);
  if (!line) {
    lines.push("");
    runs.push([]);
    continue;
  }
  lines.push(line.translateToString(true));
  const row = [];
  let last = "";
  for (let x = 0; x < cols; x += 1) {
    line.getCell(x, cell);
    if (cell.getWidth() === 0) continue;
    const key = `${color(cell, true)}|${color(cell, false)}|${styles(cell)}`;
    if (key !== last) {
      row.push([x, color(cell, true), color(cell, false), styles(cell)]);
      last = key;
    }
  }
  runs.push(row);
}
const modes = term.modes;
const out = {
  emulador: "xterm.js",
  cols,
  rows,
  alternada: buf.type === "alternate",
  cursor: { x: buf.cursorX, y: buf.cursorY },
  colagem_entre_marcas: modes.bracketedPasteMode,
  mouse: modes.mouseTrackingMode,
  cursor_de_aplicacao: modes.applicationCursorKeysMode,
  rolagem: buf.viewportY,
  linhas: lines,
  faixas: runs,
  vazao_mb_s: mb / seconds,
};
const dest = opt("--saida", null);
if (dest) writeFileSync(dest, JSON.stringify(out, null, 2));
else process.stdout.write(JSON.stringify(out, null, 2));
