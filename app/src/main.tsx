import React from "react";
import { markScriptReady } from "./lib/perf";
import ReactDOM from "react-dom/client";
// v1.9.0: Geist na interface, Geist Mono no código e Bricolage Grotesque nos títulos (o protótipo
// aprovado). Inter e Fira Code continuam como escolha em Ajustes → Aparência. Só latim e latim
// estendido: o resto dos alfabetos não aparece na MÊTIS.
import "@fontsource/geist/latin-400.css";
import "@fontsource/geist/latin-ext-400.css";
import "@fontsource/geist/latin-500.css";
import "@fontsource/geist/latin-ext-500.css";
import "@fontsource/geist/latin-600.css";
import "@fontsource/geist/latin-ext-600.css";
import "@fontsource/geist/latin-700.css";
import "@fontsource/geist/latin-ext-700.css";
import "@fontsource/geist-mono/latin-400.css";
import "@fontsource/geist-mono/latin-ext-400.css";
import "@fontsource/geist-mono/latin-500.css";
import "@fontsource/geist-mono/latin-ext-500.css";
import "@fontsource/bricolage-grotesque/latin-500.css";
import "@fontsource/bricolage-grotesque/latin-ext-500.css";
import "@fontsource/bricolage-grotesque/latin-600.css";
import "@fontsource/bricolage-grotesque/latin-ext-600.css";
import "@fontsource/bricolage-grotesque/latin-700.css";
import "@fontsource/bricolage-grotesque/latin-ext-700.css";
import "@fontsource/inter/400.css";
import "@fontsource/inter/500.css";
import "@fontsource/inter/600.css";
import "@fontsource/inter/700.css";
import "@fontsource/fira-code/400.css";
import "@fontsource/fira-code/500.css";
import "@fontsource/pixelify-sans/400.css";
import "@xterm/xterm/css/xterm.css";
import "./ui/tokens.css";
import "./styles.css";
import "./ui/ui.css";
import App from "./App";
import { CaptureApp } from "./components/CaptureApp";

markScriptReady();

// A mesma tela serve à janela principal e à caixinha da captura rápida (⌥Espaço, ?captura=1).
const capture = new URLSearchParams(window.location.search).has("captura");
if (capture) document.body.classList.add("capture-body");

ReactDOM.createRoot(document.getElementById("root") as HTMLElement).render(
  <React.StrictMode>{capture ? <CaptureApp /> : <App />}</React.StrictMode>,
);
