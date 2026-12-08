// Visualizador de artefatos (v1.15.0): links, leitura da página e recentes.
// Roda com `npm run test:artefatos` (node --test, tipos tirados pelo próprio Node).
import assert from "node:assert/strict";
import { test } from "node:test";
import {
  artifactTitle,
  classifyArtifact,
  findArtifactLinks,
  isArtifactTool,
  pressScript,
  publishedTitle,
  readSync,
  shareSummary,
  syncScript,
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

test("cartão da conversa: acha os links de artefato na ordem, sem repetir e fora do código", () => {
  const text = [
    "Publiquei o [Checklist de ajustes](https://claude.ai/artifact/2ZzXNcg26UG37KNWDCAq92).",
    "O mesmo link de novo: https://claude.ai/artifact/2ZzXNcg26UG37KNWDCAq92",
    "E o protótipo: https://claude.ai/code/artifact/RqWtdNFCsyUkZ9DNL2KCPP.",
    "Exemplo em código: `https://claude.ai/artifact/codigo123456`",
    "```",
    "https://claude.ai/artifact/bloco1234567",
    "```",
    "Outro link do claude.ai: https://claude.ai/new",
  ].join("\n");
  assert.deepEqual(findArtifactLinks(text), [
    { id: "2ZzXNcg26UG37KNWDCAq92", url: "https://claude.ai/artifact/2ZzXNcg26UG37KNWDCAq92", title: "Checklist de ajustes" },
    { id: "RqWtdNFCsyUkZ9DNL2KCPP", url: "https://claude.ai/code/artifact/RqWtdNFCsyUkZ9DNL2KCPP", title: null },
  ]);
  // [link](link) não vira título
  assert.equal(findArtifactLinks("[https://claude.ai/artifact/abcdef123](https://claude.ai/artifact/abcdef123)")[0].title, null);
});

test("cartão da conversa: título da ferramenta de publicar e quais ferramentas contam", () => {
  const out = '{"slug":"x","version":"v2","title":"Painel \\"novo\\" de vendas","url":"https://claude.ai/artifact/abcdef123"}';
  assert.equal(publishedTitle(out), 'Painel "novo" de vendas');
  assert.equal(publishedTitle("sem título"), null);
  assert.deepEqual(findArtifactLinks(out, publishedTitle(out)), [{ id: "abcdef123", url: "https://claude.ai/artifact/abcdef123", title: 'Painel "novo" de vendas' }]);
  assert.equal(isArtifactTool("mcp__claude-artifacts__publish_version"), true);
  assert.equal(isArtifactTool("mcp__claude-artifacts__publish_files"), true);
  assert.equal(isArtifactTool("mcp__claude-artifacts__edit_version"), true);
  assert.equal(isArtifactTool("mcp__claude-artifacts__read_artifact"), false);
  assert.equal(isArtifactTool("Bash"), false);
  assert.equal(isArtifactTool(undefined), false);
});

test("barra: com quem está compartilhado, pelo rótulo do Compartilhar do claude.ai", () => {
  assert.equal(shareSummary("Compartilhar, compartilhado com qualquer pessoa que tenha o link"), "Qualquer pessoa com o link");
  assert.equal(shareSummary("Share, shared with anyone with the link"), "Qualquer pessoa com o link");
  assert.equal(shareSummary("Compartilhar, privado"), "Só você");
  assert.equal(shareSummary("Compartilhar, compartilhado com a sua organização"), "Sua organização");
  assert.equal(shareSummary("Compartilhar, compartilhado com 2 pessoas"), "Compartilhado com 2 pessoas");
  assert.equal(shareSummary("Compartilhar"), "");
  assert.equal(shareSummary(""), "");
});

test("barra: scripts da página e a leitura do estado", () => {
  assert.match(pressScript("compartilhar"), /acionar\("compartilhar"\)/);
  assert.match(syncScript(true), /\.so\(true\)/);
  assert.match(syncScript(false), /\.so\(false\)/);
  assert.deepEqual(readSync(JSON.stringify(JSON.stringify({ share: "Compartilhar, privado", commenting: true, title: "Painel | Claude", only: true }))), {
    share: "Compartilhar, privado",
    commenting: true,
    title: "Painel | Claude",
  });
  assert.deepEqual(readSync('{"share":1}'), { share: "", commenting: null, title: "" });
  assert.equal(readSync("null"), null);
  assert.equal(readSync("{"), null);
});
