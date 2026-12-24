// Gera mac/Recursos/marcas.json com as marcas dos Conectores, do simple-icons (CC0) do app React:
//   node mac/scripts/marcas.mjs <pasta do app com node_modules>
import { writeFileSync, readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const mac = join(dirname(fileURLToPath(import.meta.url)), "..");
const app = resolve(process.argv[2] ?? join(mac, "../app"));
const icones = createRequire(join(app, "package.json"))("simple-icons");
const fonte = readFileSync(join(mac, "Sources/MetisNucleo/Conectores.swift"), "utf8");
const regras = fonte.slice(fonte.indexOf("static let regras"), fonte.indexOf("public static func de("));
const nomes = new Set(["modelcontextprotocol", ...[...regras.matchAll(/\], "([a-z0-9]+)"\)/g)].map((m) => m[1])]);
nomes.delete("slack"); // saiu do pacote: é desenhado no app
const saida = {};
for (const nome of [...nomes].sort()) {
  const icone = Object.values(icones).find((i) => i.slug === nome);
  if (!icone) throw new Error(`sem a marca ${nome} no simple-icons`);
  saida[nome] = { titulo: icone.title, cor: icone.hex, desenho: icone.path };
}
writeFileSync(join(mac, "Recursos/marcas.json"), JSON.stringify(saida, null, 1) + "\n");
console.log(`${Object.keys(saida).length} marcas`);
