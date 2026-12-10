// Lançamento da MÊTIS (v1.17.0): o fim do `metis lancar` no sino, com o botão Publicar vX.
// Roda com `npm run test:lancamento` (node --test, tipos tirados pelo próprio Node).
import assert from "node:assert/strict";
import { test } from "node:test";
import { releaseNotice } from "../src/lib/lancamento.ts";

test("pronta para publicar leva o botão e a chave da versão", () => {
  const notice = releaseNotice({ estado: "publicar", versao: "v1.17.0", push_erro: "remote: push bloqueado\n pela proteção" });
  assert.ok(notice);
  assert.equal(notice.kind, "versao");
  assert.equal(notice.titulo, "Publicar v1.17.0");
  assert.deepEqual(notice.acao, { tipo: "publicar", versao: "v1.17.0" });
  assert.equal(notice.chave, "publicar:v1.17.0");
  assert.match(notice.texto, /O push: remote: push bloqueado pela proteção$/);
  assert.equal(notice.mac?.subtitulo, "Lançamento da MÊTIS");
});

test("publicada e erro avisam sem botão; lançando e nada não avisam", () => {
  const done = releaseNotice({ estado: "publicada", versao: "v1.17.0", titulo: "lançar sem mão" });
  assert.equal(done?.titulo, "MÊTIS v1.17.0 lançada");
  assert.equal(done?.acao, undefined);
  assert.match(done?.texto ?? "", /lançar sem mão/);
  const failed = releaseNotice({ estado: "erro", versao: "v1.17.0", erro: "o main não está verde: pytest falhou" });
  assert.equal(failed?.kind, "erro");
  assert.equal(failed?.texto, "o main não está verde: pytest falhou");
  assert.equal(releaseNotice({ estado: "erro", erro: "divergiram" })?.titulo, "Lançamento da MÊTIS parou");
  assert.equal(releaseNotice({ estado: "lancando", versao: "v1.17.0" }), null);
  assert.equal(releaseNotice({ estado: "nada" }), null);
  assert.equal(releaseNotice({}), null);
});
