import React from "react";
import { markScriptReady } from "./lib/perf";
import ReactDOM from "react-dom/client";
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
