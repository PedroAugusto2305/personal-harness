// Mede a abertura e a troca de telas da interface num Chrome sem janela (docs/INTERFACE.md).
// Uso: com o build servido (`npx vite preview --port 4310`), `npm run medir:telas`
// ou `node scripts/medir-telas.mjs [url] [rodadas]`.
//
// Cada rodada abre a página do zero (sem cache), espera a primeira tela e passa por cada tela
// da barra lateral (data-view), voltando aos Terminais entre uma e outra. Os números vêm da régua do app
// (src/lib/perf.ts, `window.metisPerf()`); o resultado é a mediana das rodadas.
//
// Sem o núcleo rodando, as telas abrem vazias (com o aviso de núcleo fora): mede o custo da
// própria interface, que é o que muda aqui, sem depender dos dados do Pedro.
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const url = process.argv[2] ?? "http://localhost:4310/";
const rounds = Number(process.argv[3] ?? 5);
const CHROME = process.env.CHROME ?? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const PORT = 9333;
// Chrome sem janela é mais rápido que o Mac de uso; 4× deixa a diferença mais visível e estável.
const CPU = Number(process.env.CPU_LENTO ?? 4);

const profile = fs.mkdtempSync(path.join(os.tmpdir(), "metis-medir-"));
const chrome = spawn(CHROME, [
  "--headless=new",
  `--remote-debugging-port=${PORT}`,
  `--user-data-dir=${profile}`,
  "--no-first-run",
  "--disable-extensions",
  "--window-size=1440,900",
  "about:blank",
], { stdio: "ignore" });

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const median = (xs) => { const s = [...xs].sort((a, b) => a - b); return s.length ? s[Math.floor(s.length / 2)] : null; };

async function target() {
  for (let i = 0; i < 50; i++) {
    try {
      const list = await (await fetch(`http://127.0.0.1:${PORT}/json/list`)).json();
      const page = list.find((t) => t.type === "page");
      if (page) return page.webSocketDebuggerUrl;
    } catch {
      // ainda subindo
    }
    await sleep(200);
  }
  throw new Error("o Chrome não abriu a porta de depuração");
}

let ws;
let seq = 0;
const waiting = new Map();
const events = [];
function send(method, params = {}) {
  const id = ++seq;
  ws.send(JSON.stringify({ id, method, params }));
  return new Promise((resolve, reject) => waiting.set(id, { resolve, reject }));
}
async function evaluate(expression) {
  const res = await send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true });
  if (res.exceptionDetails) throw new Error(res.exceptionDetails.text + " " + (res.exceptionDetails.exception?.description ?? ""));
  return res.result.value;
}
async function until(expression, ms = 15000) {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    if (await evaluate(expression)) return true;
    await sleep(50);
  }
  throw new Error(`esperou demais por: ${expression}`);
}

try {
  ws = new WebSocket(await target());
  await new Promise((r) => ws.addEventListener("open", r, { once: true }));
  ws.addEventListener("message", (msg) => {
    const data = JSON.parse(msg.data);
    if (data.id && waiting.has(data.id)) {
      const w = waiting.get(data.id);
      waiting.delete(data.id);
      data.error ? w.reject(new Error(data.error.message)) : w.resolve(data.result);
    } else if (data.method) events.push(data);
  });
  await send("Page.enable");
  await send("Runtime.enable");
  await send("Network.enable");
  await send("Network.setCacheDisabled", { cacheDisabled: true });
  await send("Emulation.setCPUThrottlingRate", { rate: CPU });

  const results = [];
  for (let round = 0; round < rounds; round++) {
    await send("Page.navigate", { url });
    await until("typeof window.metisPerf === 'function' && window.metisPerf().abertura != null");
    // v1.9.0: as telas estão na barra lateral (data-view); os Terminais, no título "Projetos".
    const labels = await evaluate(`[...document.querySelectorAll('.app-sidebar [data-view]')].map((b) => b.getAttribute('data-view'))`);
    // Dá um tempo para o carregamento antecipado das telas (quando houver) terminar, como no uso.
    await sleep(Number(process.env.ESPERA_MS ?? 1500));
    // O app abre no Início: parte dos Terminais para a troca para o Início também contar.
    await evaluate(`document.querySelector('.app-sidebar [data-view="term"]').click()`);
    await sleep(300);
    for (const label of labels) {
      await evaluate(`document.querySelector('.app-sidebar [data-view="${label}"]').click()`);
      await sleep(400);
      // Volta aos Terminais, para cada troca partir do mesmo lugar.
      if (label !== "term") {
        await evaluate(`document.querySelector('.app-sidebar [data-view="term"]').click()`);
        await sleep(300);
      }
    }
    const report = await evaluate("window.metisPerf()");
    const perView = {};
    for (const t of report.trocas) (perView[t.tela] ??= []).push(t.ms);
    results.push({ js: report.js, abertura: report.abertura, telas: Object.fromEntries(Object.entries(perView).map(([k, v]) => [k, Math.max(...v)])) });
    process.stderr.write(`rodada ${round + 1}/${rounds}: abertura ${report.abertura} ms\n`);
  }

  const views = [...new Set(results.flatMap((r) => Object.keys(r.telas)))].sort();
  const out = {
    url,
    cpu: `${CPU}x mais lento`,
    rodadas: rounds,
    // A primeira rodada é a abertura fria (nada compilado ainda); as outras dão a mediana.
    abertura_fria: results[0]?.abertura ?? null,
    js: median(results.slice(1).map((r) => r.js)),
    abertura: median(results.slice(1).map((r) => r.abertura)),
    telas: Object.fromEntries(views.map((v) => [v, median(results.slice(1).map((r) => r.telas[v]).filter((x) => x != null))])),
  };
  console.log(JSON.stringify(out, null, 2));
} finally {
  try { ws?.close(); } catch { /* fechado */ }
  chrome.kill();
  await sleep(300);
  fs.rmSync(profile, { recursive: true, force: true });
}
