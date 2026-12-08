// Visualizador de artefatos (v1.15.0): links, leitura da página e recentes.
// Roda com `npm run test:artefatos` (node --test, tipos tirados pelo próprio Node).
import assert from "node:assert/strict";
import { test } from "node:test";
import {
  artifactTitle,
  classifyArtifact,
  isArtifactUrl,
  parseArtifactUrl,
  parseRecent,
  pushRecent,
  renameRecent,
  readProbe,
  RECENT_MAX,
  type ArtifactProbe,
} from "../src/lib/artifacts.ts";

test("reconhece os links de artefato do Claude", () => {
  assert.deepEqual(parseArtifactUrl("https://claude.ai/artifact/RqWtdNFCsyUkZ9DNL2KCPP"), {
    id: "RqWtdNFCsyUkZ9DNL2KCPP",
    url: "https://claude.ai/artifact/RqWtdNFCsyUkZ9DNL2KCPP",
  });
  assert.equal(parseArtifactUrl("https://claude.ai/code/artifact/abc123-def")?.id, "abc123-def");
  assert.equal(parseArtifactUrl("https://claude.ai/public/artifacts/0f1e2d3c-aaaa-bbbb-cccc-1234567890ab")?.id, "0f1e2d3c-aaaa-bbbb-cccc-1234567890ab");
  assert.equal(parseArtifactUrl("https://claude.site/artifacts/0f1e2d3c-aaaa")?.id, "0f1e2d3c-aaaa");
  // Pontuação colada no fim (link no meio de uma frase) e o que vem depois de ? e # saem.
  assert.equal(parseArtifactUrl("https://claude.ai/artifact/RqWtdNFCsyUkZ9DNL2KCPP).")?.url, "https://claude.ai/artifact/RqWtdNFCsyUkZ9DNL2KCPP");
  assert.equal(parseArtifactUrl("https://claude.ai/artifact/RqWtdNFCsyUkZ9DNL2KCPP?v=3#x")?.url, "https://claude.ai/artifact/RqWtdNFCsyUkZ9DNL2KCPP");
});

test("não confunde outras páginas do claude.ai com artefato", () => {
  for (const url of [
    "https://claude.ai/code/artifacts",
    "https://claude.ai/artifacts",
    "https://claude.ai/chat/0f1e2d3c-aaaa",
    "https://claude.ai/artifact/",
    "https://evil.example/claude.ai/artifact/RqWtdNFCsyUkZ9DNL2KCPP",
    "https://claude.ai.evil.example/artifact/RqWtdNFCsyUkZ9DNL2KCPP",
    "https://claude.ai/artifact/RqWtdNFCsyUkZ9DNL2KCPP/../../chat",
    "",
    null,
  ]) {
    assert.equal(isArtifactUrl(url), false, String(url));
  }
});

test("título da aba vem da página, sem o nome do Claude", () => {
  assert.equal(artifactTitle("Protótipo da MÊTIS | Claude"), "Protótipo da MÊTIS");
  assert.equal(artifactTitle("Painel de vendas - Claude"), "Painel de vendas");
  assert.equal(artifactTitle("Claude"), "Artefato");
  assert.equal(artifactTitle(""), "Artefato");
  assert.equal(artifactTitle(null), "Artefato");
  assert.equal(artifactTitle("https://claude.ai/artifact/x"), "Artefato");
});

const probe = (p: Partial<ArtifactProbe>): ArtifactProbe => ({ href: "https://claude.ai/artifact/RqWtdNFCsyUkZ9DNL2KCPP", title: "", text: "", frames: 0, nodes: 0, ...p });

test("lê o estado da página carregada", () => {
  assert.deepEqual(classifyArtifact(probe({ frames: 1, nodes: 80, text: "Protótipo Share" })), { kind: "ready" });
  assert.deepEqual(classifyArtifact(probe({ href: "https://claude.ai/login?returnTo=%2Fartifact%2Fx" })), { kind: "login" });
  assert.deepEqual(classifyArtifact(probe({ href: "https://accounts.google.com/o/oauth2/auth" })), { kind: "login" });
  assert.deepEqual(classifyArtifact(probe({ text: "Page not found", nodes: 12 })), { kind: "not-found" });
  assert.deepEqual(classifyArtifact(probe({ text: "You don't have access to this artifact", nodes: 12 })), { kind: "forbidden" });
  assert.deepEqual(classifyArtifact(probe({ href: "https://claude.ai/", text: "Log in Continue with Google", nodes: 30 })), { kind: "login" });
  assert.deepEqual(classifyArtifact(probe({ href: "https://claude.ai/", text: "Good afternoon", nodes: 30 })), { kind: "not-found" });
  // O que o claude.ai mostra sem sessão, no próprio endereço do artefato (WebKit, 2026-12-08).
  assert.deepEqual(classifyArtifact(probe({ text: "Claude Faça login para ver esta página Entrar", nodes: 14 })), { kind: "login" });
  assert.deepEqual(classifyArtifact(probe({ text: "Claude Log in to view this page Log in", nodes: 14, frames: 1 })), { kind: "login" });
  // Lidos no claude.ai de verdade (Chrome com login, 2026-12-08): o artefato aberto e um id que não existe.
  assert.deepEqual(
    classifyArtifact(probe({ href: "https://claude.ai/artifact/RqWtdNFCsyUkZ9DNL2KCPP#page-910d9128c06e", title: "MÊTIS: interface nova", text: "MÊTIS: interface nova Conversar Interface nova P Traduzir Compartilhar Conversar", frames: 1, nodes: 160 })),
    { kind: "ready" },
  );
  assert.deepEqual(
    classifyArtifact(probe({ href: "https://claude.ai/artifact/ZzZzNaoExiste12345abc", title: "Página não encontrada – Claude", text: "Página não encontrada O Claude ajuda em muitas coisas, mas encontrar essa página não é uma delas. Voltar para a página inicial", nodes: 26 })),
    { kind: "not-found" },
  );
  // Ainda montando: quem chama espera e tenta de novo.
  assert.equal(classifyArtifact(probe({ nodes: 3 })), null);
  assert.equal(classifyArtifact(probe({ href: "about:blank" })), null);
  // Página longa com a palavra "permission" no meio do artefato não é erro.
  assert.deepEqual(classifyArtifact(probe({ text: `${"texto do artefato ".repeat(40)} permission`, nodes: 200 })), { kind: "ready" });
});

test("desembrulha a resposta do WebKit", () => {
  const inner = JSON.stringify({ href: "https://claude.ai/artifact/x1y2z3", title: "T", text: "a", frames: 2, nodes: 50 });
  assert.equal(readProbe(JSON.stringify(inner))?.frames, 2);
  assert.equal(readProbe(inner)?.title, "T");
  assert.equal(readProbe("lixo"), null);
  assert.equal(readProbe(null), null);
  assert.equal(readProbe(JSON.stringify({ title: "sem href" })), null);
});

test("recentes: o último aberto no topo, sem repetir e com teto", () => {
  const a = { id: "aaaaaa", url: "https://claude.ai/artifact/aaaaaa", title: "A", at: 1 };
  const b = { id: "bbbbbb", url: "https://claude.ai/artifact/bbbbbb", title: "B", at: 2 };
  let list = pushRecent([], a);
  list = pushRecent(list, b);
  list = pushRecent(list, { ...a, title: "Artefato", at: 3 });
  assert.deepEqual(
    list.map((r) => [r.id, r.title]),
    [
      ["aaaaaa", "A"],
      ["bbbbbb", "B"],
    ],
  );
  for (let i = 0; i < 30; i++) list = pushRecent(list, { id: `id${i}xxxx`, url: `https://claude.ai/artifact/id${i}xxxx`, title: `${i}`, at: i });
  assert.equal(list.length, RECENT_MAX);
});

test("recentes guardados: o que não é artefato sai", () => {
  const raw = JSON.stringify([
    { id: "aaaaaa", url: "https://claude.ai/artifact/aaaaaa", title: "A", at: 1 },
    { id: "x", url: "https://exemplo.com", title: "X", at: 2 },
    "lixo",
  ]);
  assert.deepEqual(
    parseRecent(raw).map((r) => r.id),
    ["aaaaaa"],
  );
  assert.deepEqual(parseRecent("{"), []);
  assert.deepEqual(parseRecent(null), []);
});

test("recentes: o título da página entra sem mexer na ordem", () => {
  const list = [
    { id: "aaaaaa", url: "https://claude.ai/artifact/aaaaaa", title: "Artefato", at: 2 },
    { id: "bbbbbb", url: "https://claude.ai/artifact/bbbbbb", title: "B", at: 1 },
  ];
  const renamed = renameRecent(list, "bbbbbb", "Painel");
  assert.deepEqual(renamed.map((r) => r.title), ["Artefato", "Painel"]);
  assert.equal(renameRecent(list, "bbbbbb", "B"), list);
  assert.equal(renameRecent(list, "zzzzzz", "X"), list);
  assert.equal(renameRecent(list, "aaaaaa", "Artefato"), list);
});
