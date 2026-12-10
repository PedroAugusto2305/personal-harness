// A4 (tarefa 1ca2397d): a tela que cobre a janela enquanto a versão nova entra.
// Roda com `npm run test:aplicar` (node --test, tipos tirados pelo próprio Node).
import assert from "node:assert/strict";
import { test } from "node:test";
import { blocks, blockersText, coverMode, coverText, coverTitle, inline, stepStates, summary, throttle } from "../src/lib/aplicar.ts";

test("os passos andam na ordem e o fim marca todos", () => {
  assert.deepEqual(stepStates("preparando"), ["falta", "falta", "falta", "falta"]);
  assert.deepEqual(stepStates("reiniciando"), ["feito", "agora", "falta", "falta"]);
  assert.deepEqual(stepStates("abrindo"), ["feito", "feito", "feito", "agora"]);
  assert.deepEqual(stepStates("pronta"), ["feito", "feito", "feito", "feito"]);
});

test("a tela aparece andando e no fim até ser vista", () => {
  assert.equal(coverMode(null), "nada");
  assert.equal(coverMode({}), "nada");
  assert.equal(coverMode({ estado: "aplicando", passo: "trocando" }), "passos");
  assert.equal(coverMode({ estado: "aplicada", visto: false }), "fim");
  assert.equal(coverMode({ estado: "aplicada", visto: true }), "nada");
  assert.equal(coverMode({ estado: "voltou" }), "fim");
});

test("títulos e textos dizem o que houve", () => {
  assert.equal(coverTitle({ estado: "aplicando", para: "v1.19.0" }), "Atualizando para a v1.19.0");
  assert.equal(coverTitle({ estado: "aplicada", para: "v1.19.0" }), "A MÊTIS v1.19.0 está de pé");
  assert.equal(coverTitle({ estado: "voltou", para: "v1.19.0", de: "v1.18.0" }), "A v1.19.0 não subiu: a MÊTIS voltou para a v1.18.0");
  assert.equal(coverTitle({ estado: "aplicando", para: "v1.18.0", voltar: true }), "Voltando para a v1.18.0");
  assert.match(coverText({ estado: "voltou", para: "v1.19.0", erro: "o núcleo da v1.19.0 não respondeu em 60 s" }), /não respondeu em 60 s.*Tentar de novo/);
  assert.match(coverText({ estado: "aplicando", passo: "abrindo" }), /fecha e abre de novo sozinha/);
});

test("o Markdown do CHANGELOG vira blocos simples", () => {
  assert.deepEqual(inline("**Gatilhos:** a `metis` e [o plano](docs/X.md)."), [
    { texto: "Gatilhos:", negrito: true },
    { texto: " a " },
    { texto: "metis", codigo: true },
    { texto: " e " },
    { texto: "o plano" },
    { texto: "." },
  ]);
  const list = blocks("Contexto da versão\nem duas linhas.\n\n### Aplicar (A4)\n\n- **Um:** item\n  continua aqui\n  1. dentro\n- dois");
  assert.deepEqual(
    list.map((b) => [b.tipo, b.nivel, b.partes.map((p) => p.texto).join("")]),
    [
      ["paragrafo", 0, "Contexto da versão em duas linhas."],
      ["titulo", 0, "Aplicar (A4)"],
      ["item", 0, "Um: item continua aqui"],
      ["item", 1, "dentro"],
      ["item", 0, "dois"],
    ],
  );
  assert.deepEqual(summary([{ versao: "v1.19.0", titulo: "aplicar sozinha", texto: "### A\n- x\n### B" }]), [{ versao: "v1.19.0", titulo: "aplicar sozinha", partes: 2 }]);
});

test("o que segura vira uma frase, e a atividade sai de tanto em tanto", () => {
  assert.equal(blockersText(["1 lote da coluna Auto rodando"]), "1 lote da coluna Auto rodando");
  assert.equal(blockersText(["a", "b", "c"]), "a, b e c");
  assert.equal(blockersText([]), "");
  let now = 0;
  const due = throttle(20_000, () => now);
  assert.equal(due(), true);
  now = 5_000;
  assert.equal(due(), false);
  now = 25_000;
  assert.equal(due(), true);
});
