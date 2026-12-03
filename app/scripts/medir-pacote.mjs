// Mede o pacote da interface depois do `npm run build` (docs/INTERFACE.md, seção Medição).
// Uso: `npm run medir` (ou `node scripts/medir-pacote.mjs [pasta-do-build]`).
//
// "Inicial" é o que a janela baixa e avalia antes da primeira tela: o script de entrada do
// index.html, os módulos que ele puxa de forma estática (modulepreload) e o CSS ligado ali.
// O resto (telas, Monaco, Mermaid) só carrega quando é usado.
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";

const dist = path.resolve(process.argv[2] ?? "dist");
const html = fs.readFileSync(path.join(dist, "index.html"), "utf8");
const refs = [...html.matchAll(/(?:src|href)="\/?(assets\/[^"]+)"/g)].map((m) => m[1]);

const size = (file) => {
  const buf = fs.readFileSync(path.join(dist, file));
  return { raw: buf.length, gzip: zlib.gzipSync(buf, { level: 9 }).length };
};
const kb = (n) => `${(n / 1024).toFixed(0)} KB`;

const sum = (files) => files.reduce((acc, f) => { const s = size(f); return { raw: acc.raw + s.raw, gzip: acc.gzip + s.gzip }; }, { raw: 0, gzip: 0 });
const initialJs = refs.filter((f) => f.endsWith(".js"));
const initialCss = refs.filter((f) => f.endsWith(".css"));
const all = fs.readdirSync(path.join(dist, "assets")).map((f) => `assets/${f}`);
const allJs = all.filter((f) => f.endsWith(".js"));

const js = sum(initialJs);
const css = sum(initialCss);
const total = sum(allJs);
console.log(`JS inicial:  ${kb(js.raw)} (${kb(js.gzip)} gzip) em ${initialJs.length} arquivo(s)`);
console.log(`CSS inicial: ${kb(css.raw)} (${kb(css.gzip)} gzip) em ${initialCss.length} arquivo(s)`);
console.log(`JS total:    ${kb(total.raw)} em ${allJs.length} arquivos (o resto carrega sob demanda)`);
