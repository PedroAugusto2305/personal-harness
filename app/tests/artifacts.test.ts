// Visualizador de artefatos (v1.15.0): links, cópia local, recentes e cartão da conversa.
// Roda com `npm run test:artefatos` (node --test, tipos tirados pelo próprio Node).
import assert from "node:assert/strict";
import { test } from "node:test";
import {
  artifactTitle,
  findArtifactLinks,
  findStored,
  isArtifactTool,
  publishedTitle,
  isArtifactUrl,
  parseArtifactUrl,
  parseRecent,
  pushRecent,
  renameRecent,
  RECENT_MAX,
  storedPlace,
  storedTitle,
  storedWhen,
  type StoredArtifact,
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

const stored = (extra: Partial<StoredArtifact> = {}): StoredArtifact => ({
  id: "RqWtdNFCsyUkZ9DNL2KCPP",
  slug: "c9217301-77d4-453c-a6b6-78039cf4819e",
  url: "https://claude.ai/artifact/RqWtdNFCsyUkZ9DNL2KCPP",
  titulo: "Painel",
  chave: "k",
  arquivos: ["index.html"],
  faltando: [],
  desatualizado: false,
  cwd: "/Users/p/metis/worktrees/personal-harness/main/",
  origem: "publicado",
  versao: "v1",
  atualizado: "2026-12-09T10:00:00Z",
  entrada: "index.html",
  pronto: true,
  transcript: "",
  ...extra,
});

test("cópia local: acha pelo link, pelo id ou pelo slug", () => {
  const list = [stored(), stored({ id: "Outro123456", slug: "", url: "" })];
  assert.equal(findStored(list, "https://claude.ai/artifact/RqWtdNFCsyUkZ9DNL2KCPP#page-1")?.titulo, "Painel");
  assert.equal(findStored(list, "c9217301-77d4-453c-a6b6-78039cf4819e")?.id, "RqWtdNFCsyUkZ9DNL2KCPP");
  assert.equal(findStored(list, "Outro123456")?.id, "Outro123456");
  assert.equal(findStored(list, "https://claude.ai/artifact/NaoTem123456"), null);
  assert.equal(storedTitle(stored({ titulo: "  " })), "Artefato sem título");
  assert.equal(storedPlace(stored()), "main");
});

test("cópia local: quando foi publicada, em palavras", () => {
  const now = new Date(2026, 11, 9, 15, 0);
  assert.match(storedWhen(new Date(2026, 11, 9, 10, 5).toISOString(), now), /^hoje, 10:05$/);
  assert.match(storedWhen(new Date(2026, 11, 8, 18, 30).toISOString(), now), /^ontem, 18:30$/);
  assert.match(storedWhen(new Date(2026, 10, 2, 9, 0).toISOString(), now), /^02\/11, 09:00$/);
  assert.equal(storedWhen("", now), "");
  assert.equal(storedWhen("lixo", now), "");
});
