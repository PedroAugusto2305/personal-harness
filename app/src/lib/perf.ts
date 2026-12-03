/**
 * Régua de desempenho da interface (v1.9.0). Mede três coisas, sempre do mesmo jeito, para
 * comparar o antes e o depois de cada mudança na tela (docs/INTERFACE.md, seção Medição):
 *
 * - **js:** do início da navegação até o `main.tsx` rodar, com todo o JavaScript inicial baixado,
 *   lido e avaliado. É o que o tamanho do pacote inicial pesa na abertura.
 * - **abertura:** do início da navegação até a primeira tela do App pintada.
 * - **tela:** da troca de tela (o `view` mudou) até a tela nova pintada, com o código dela já
 *   carregado. Fica a última medida de cada tela e a lista das 50 últimas trocas.
 *
 * "Pintada" é depois de dois quadros (requestAnimationFrame duplo): o primeiro roda antes da
 * pintura do commit, o segundo já depois dela.
 *
 * Para ver: no Inspecionar elemento (⌥ + clique direito na janela), `metisPerf()` no console
 * mostra a tabela. Nada sai da máquina e nada fica salvo entre aberturas.
 */

interface Switch {
  tela: string;
  ms: number;
}

interface PerfState {
  js: number | null;
  abertura: number | null;
  telas: Record<string, number>;
  trocas: Switch[];
}

const state: PerfState = { js: null, abertura: null, telas: {}, trocas: [] };
let pending: { tela: string; start: number } | null = null;

const round = (ms: number) => Math.round(ms * 10) / 10;

function afterPaint(run: () => void) {
  requestAnimationFrame(() => requestAnimationFrame(run));
}

/** Chamado no topo do main.tsx: todo o JavaScript inicial já foi avaliado. */
export function markScriptReady() {
  state.js = round(performance.now());
}

/** Chamado quando o App monta: a primeira tela pinta no próximo quadro. */
export function markFirstScreen() {
  if (state.abertura != null) return;
  afterPaint(() => {
    if (state.abertura != null) return;
    state.abertura = round(performance.now());
  });
}

/** A tela mudou (chamado durante o render do App, uma vez por troca). */
export function markViewStart(tela: string) {
  if (pending?.tela === tela) return;
  pending = { tela, start: performance.now() };
}

/** A tela nova montou com o próprio código: mede até ela pintar. */
export function markViewReady(tela: string) {
  const open = pending;
  if (!open || open.tela !== tela) return;
  pending = null;
  afterPaint(() => {
    const ms = round(performance.now() - open.start);
    state.telas[tela] = ms;
    state.trocas.push({ tela, ms });
    if (state.trocas.length > 50) state.trocas.shift();
  });
}

/** O que foi medido até agora (também em `window.metisPerf()`). */
export function perfReport() {
  return { js: state.js, abertura: state.abertura, telas: { ...state.telas }, trocas: [...state.trocas] };
}

declare global {
  interface Window {
    metisPerf?: () => ReturnType<typeof perfReport>;
  }
}

if (typeof window !== "undefined") {
  window.metisPerf = () => {
    const report = perfReport();
    console.table({ js: report.js, abertura: report.abertura, ...report.telas });
    return report;
  };
}
